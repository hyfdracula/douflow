import { media } from '@kit.MediaKit';
import { avSession } from '@kit.AVSessionKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppCtx } from '../../common/AppCtx';
import { DouVideoItem } from '../../common/Types';
import { DouHttp } from '../net/DouHttp';

const TAG: string = 'ShortVideoPlayer';

export interface VideoRenderBox {
  w: number;
  h: number;
}

/**
 * 零拉伸等比画面尺寸计算：
 * - 竖屏视频（h >= w）在竖屏舞台默认使用温和自适应（若宽高比接近舞台则铺满，极端长屏则完整显示不裁切关键字幕）；
 * - 横屏视频（w > h）严格按原始宽高比居中等比适配，绝不拉伸变形。
 */
export function computeShortVideoBox(
  stageW: number,
  stageH: number,
  videoW: number,
  videoH: number,
  fillPortrait: boolean = true
): VideoRenderBox {
  const sw: number = stageW > 1 ? stageW : 390;
  const sh: number = stageH > 1 ? stageH : 844;
  if (videoW <= 0 || videoH <= 0) {
    return { w: sw, h: sh };
  }
  const vRatio: number = videoW / videoH;
  const sRatio: number = sw / sh;
  // 横屏视频或用户关闭竖屏铺满：严格等比完整显示
  if (vRatio > 0.95 || !fillPortrait) {
    if (vRatio > sRatio) {
      return { w: sw, h: Math.max(1, Math.round(sw / vRatio)) };
    }
    return { w: Math.max(1, Math.round(sh * vRatio)), h: sh };
  }
  // 竖屏视频：当比例与屏幕接近（差异 <= 28%）时优雅铺满全屏，视野最直观清晰
  const diffRatio: number = Math.abs(vRatio - sRatio) / sRatio;
  if (diffRatio <= 0.28) {
    if (vRatio > sRatio) {
      return { w: Math.ceil(sh * vRatio), h: sh };
    }
    return { w: sw, h: Math.ceil(sw / vRatio) };
  }
  if (vRatio > sRatio) {
    return { w: sw, h: Math.max(1, Math.round(sw / vRatio)) };
  }
  return { w: Math.max(1, Math.round(sh * vRatio)), h: sh };
}

export interface ShortPlayerCallbacks {
  onStateChange: (state: string) => void;
  onTimeUpdate: (timeMs: number) => void;
  onDuration: (durationMs: number) => void;
  onBuffering: (isBuffering: boolean) => void;
  onVideoSize: (w: number, h: number) => void;
  onCompleted: () => void;
  onError: (msg: string) => void;
}

/**
 * 鸿蒙原生短视频 AVPlayer 控制器：
 * - 通过 MediaSource 注入抖音合法 Referer / User-Agent / Cookie；
 * - 启用 showFirstFrameOnPrepare 首帧秒出策略；
 * - 内置多候选中继地址自动容错降级（www.douyin.com/aweme/v1/play/ 优先，失败自动切下一条直链）；
 * - 支持倍速（含长按 2.0x）、拖拽进度、循环模式与系统播控中心 AVSession 联动。
 */
export class ShortVideoPlayer {
  private static sharedSession: avSession.AVSession | null = null;
  private static sessionInitPending: boolean = false;
  private static activeController: ShortVideoPlayer | null = null;

  private player: media.AVPlayer | null = null;
  private cb: ShortPlayerCallbacks;
  private surfaceId: string = '';
  private state: string = 'idle';
  private urls: string[] = [];
  private urlIdx: number = 0;
  private autoPlay: boolean = true;
  private loopPlay: boolean = false;
  private speed: number = 1.0;
  private muted: boolean = false;
  private sessionSeq: number = 0;
  private destroyed: boolean = false;
  private lastTimeEmitMs: number = 0;
  private metaTitle: string = '';
  private metaAuthor: string = '';
  private metaCover: string = '';

  constructor(callbacks: ShortPlayerCallbacks) {
    this.cb = callbacks;
  }

  setSurfaceId(id: string): void {
    this.surfaceId = id;
    if (this.player !== null && this.state === 'initialized' && id !== '') {
      try {
        this.player.surfaceId = id;
      } catch (_e) {
      }
    }
  }

  setLoop(loop: boolean): void {
    this.loopPlay = loop;
    if (this.player !== null) {
      try {
        this.player.loop = loop;
      } catch (_e) {
      }
    }
  }

  setAutoPlay(on: boolean): void {
    this.autoPlay = on;
  }

  getState(): string {
    return this.state;
  }

  private async ensurePlayer(): Promise<media.AVPlayer | null> {
    if (this.destroyed) {
      return null;
    }
    if (this.player !== null) {
      return this.player;
    }
    try {
      const p: media.AVPlayer = await media.createAVPlayer();
      if (this.destroyed) {
        void p.release();
        return null;
      }
      this.player = p;
      this.bindListeners(p);
      return p;
    } catch (e) {
      hilog.error(0x0000, TAG, 'createAVPlayer failed: %{public}s', String(e));
      this.cb.onError('播放器创建失败');
      return null;
    }
  }

  private bindListeners(p: media.AVPlayer): void {
    p.on('stateChange', (st: string) => {
      this.state = st;
      this.cb.onStateChange(st);
      if (st === 'initialized') {
        if (this.surfaceId !== '') {
          try {
            p.surfaceId = this.surfaceId;
          } catch (_e) {
          }
        }
        p.prepare().catch((err: BusinessError) => {
          hilog.warn(0x0000, TAG, 'prepare failed: %{public}s', JSON.stringify(err));
          this.tryNextCandidate();
        });
      } else if (st === 'prepared') {
        this.cb.onBuffering(false);
        try {
          p.videoScaleType = media.VideoScaleType.VIDEO_SCALE_TYPE_FIT;
          p.loop = this.loopPlay;
          p.setVolume(this.muted ? 0 : 1.0);
          if (p.duration > 0) {
            this.cb.onDuration(p.duration);
          }
          if (p.width > 0 && p.height > 0) {
            this.cb.onVideoSize(p.width, p.height);
          }
          this.applySpeedInternal(p, this.speed);
        } catch (_e) {
        }
        if (this.autoPlay) {
          p.play().catch((_e: BusinessError) => {
          });
        }
      } else if (st === 'playing') {
        this.cb.onBuffering(false);
        this.syncAvSession(true);
      } else if (st === 'paused') {
        this.syncAvSession(false);
      } else if (st === 'completed') {
        if (!this.loopPlay) {
          this.cb.onCompleted();
        }
      }
    });

    p.on('timeUpdate', (ms: number) => {
      const now: number = Date.now();
      if (now - this.lastTimeEmitMs >= 260) {
        this.lastTimeEmitMs = now;
        this.cb.onTimeUpdate(ms);
      }
    });

    p.on('durationUpdate', (durMs: number) => {
      if (durMs > 0) {
        this.cb.onDuration(durMs);
      }
    });

    p.on('videoSizeChange', (w: number, h: number) => {
      if (w > 0 && h > 0) {
        this.cb.onVideoSize(w, h);
      }
    });

    p.on('bufferingUpdate', (infoType: media.BufferingInfoType, _val: number) => {
      if (infoType === media.BufferingInfoType.BUFFERING_START) {
        this.cb.onBuffering(true);
      } else if (infoType === media.BufferingInfoType.BUFFERING_END) {
        this.cb.onBuffering(false);
      }
    });

    p.on('error', (err: BusinessError) => {
      hilog.warn(0x0000, TAG, 'AVPlayer error code=%{public}d msg=%{public}s', err.code, err.message);
      if (err.code === 5400102) {
        return;
      }
      this.tryNextCandidate();
    });
  }

  private tryNextCandidate(): void {
    if (this.destroyed) {
      return;
    }
    if (this.urlIdx + 1 < this.urls.length) {
      this.urlIdx += 1;
      const nextUrl: string = this.urls[this.urlIdx];
      hilog.info(0x0000, TAG, 'fallback to candidate #%{public}d', this.urlIdx);
      void this.loadSingleUrl(nextUrl, this.sessionSeq);
      return;
    }
    this.cb.onBuffering(false);
    this.cb.onError('视频流加载失败，可下滑或点击重试');
  }

  async loadCandidates(
    urls: string[],
    autoPlay: boolean = true,
    title: string = '',
    author: string = '',
    cover: string = ''
  ): Promise<void> {
    this.sessionSeq += 1;
    const seq: number = this.sessionSeq;
    this.urls = urls;
    this.urlIdx = 0;
    this.autoPlay = autoPlay;
    this.metaTitle = title;
    this.metaAuthor = author;
    this.metaCover = cover;

    if (urls.length === 0) {
      this.cb.onBuffering(false);
      this.cb.onError('暂无可播放视频源');
      return;
    }
    await this.loadSingleUrl(urls[0], seq);
  }

  private async loadSingleUrl(url: string, seq: number): Promise<void> {
    const p: media.AVPlayer | null = await this.ensurePlayer();
    if (p === null || this.destroyed || seq !== this.sessionSeq) {
      return;
    }
    this.cb.onBuffering(true);
    try {
      if (this.state !== 'idle') {
        await p.reset();
        this.state = 'idle';
      }
    } catch (_e) {
    }
    if (this.destroyed || seq !== this.sessionSeq) {
      return;
    }

    try {
      const headers: Record<string, string> = DouHttp.mediaHeaders();
      const source: media.MediaSource = media.createMediaSourceWithUrl(url, headers);
      const strategy: media.PlaybackStrategy = {
        preferredBufferDuration: 12,
        preferredBufferDurationForPlaying: 1,
        showFirstFrameOnPrepare: true
      };
      await p.setMediaSource(source, strategy);
    } catch (_e) {
      try {
        p.url = url;
      } catch (err) {
        hilog.error(0x0000, TAG, 'set url failed: %{public}s', String(err));
        this.tryNextCandidate();
      }
    }
  }

  play(): void {
    this.autoPlay = true;
    if (this.player === null) {
      return;
    }
    if (this.state === 'prepared' || this.state === 'paused' || this.state === 'completed') {
      this.player.play().catch((_e: BusinessError) => {
      });
    }
  }

  pause(): void {
    this.autoPlay = false;
    if (this.player === null) {
      return;
    }
    if (this.state === 'playing') {
      this.player.pause().catch((_e: BusinessError) => {
      });
    }
  }

  togglePlay(): boolean {
    if (this.state === 'playing') {
      this.pause();
      return false;
    }
    this.play();
    return true;
  }

  seek(ms: number): void {
    if (this.player === null) {
      return;
    }
    if (this.state === 'prepared' || this.state === 'playing' || this.state === 'paused' || this.state === 'completed') {
      const target: number = ms < 0 ? 0 : Math.floor(ms);
      try {
        this.player.seek(target, media.SeekMode.SEEK_CLOSEST);
      } catch (_e) {
      }
    }
  }

  setSpeed(rate: number): void {
    this.speed = rate;
    if (this.player !== null && (this.state === 'prepared' || this.state === 'playing' || this.state === 'paused')) {
      this.applySpeedInternal(this.player, rate);
    }
  }

  private applySpeedInternal(p: media.AVPlayer, rate: number): void {
    let mode: media.PlaybackSpeed = media.PlaybackSpeed.SPEED_FORWARD_1_00_X;
    if (rate <= 0.75) {
      mode = media.PlaybackSpeed.SPEED_FORWARD_0_75_X;
    } else if (rate >= 1.9) {
      mode = media.PlaybackSpeed.SPEED_FORWARD_2_00_X;
    } else if (rate >= 1.45) {
      mode = media.PlaybackSpeed.SPEED_FORWARD_1_50_X;
    } else if (rate >= 1.2) {
      mode = media.PlaybackSpeed.SPEED_FORWARD_1_25_X;
    }
    try {
      p.setSpeed(mode);
    } catch (_e) {
    }
  }

  setMuted(muted: boolean): void {
    this.muted = muted;
    if (this.player !== null) {
      try {
        this.player.setVolume(muted ? 0 : 1.0);
      } catch (_e) {
      }
    }
  }

  private syncAvSession(playing: boolean): void {
    try {
      const ctx = AppCtx.abilityOrNull();
      if (ctx === null) {
        return;
      }
      if (playing) {
        ShortVideoPlayer.activeController = this;
      }
      if (ShortVideoPlayer.sharedSession === null) {
        if (ShortVideoPlayer.sessionInitPending) {
          return;
        }
        ShortVideoPlayer.sessionInitPending = true;
        avSession.createAVSession(ctx, 'DouFlowVideo', 'video').then((s: avSession.AVSession) => {
          ShortVideoPlayer.sessionInitPending = false;
          ShortVideoPlayer.sharedSession = s;
          s.on('play', () => {
            if (ShortVideoPlayer.activeController !== null) {
              ShortVideoPlayer.activeController.play();
            }
          });
          s.on('pause', () => {
            if (ShortVideoPlayer.activeController !== null) {
              ShortVideoPlayer.activeController.pause();
            }
          });
          void s.activate();
          if (ShortVideoPlayer.activeController !== null) {
            ShortVideoPlayer.activeController.pushSessionMeta(s, true);
          }
        }).catch(() => {
          ShortVideoPlayer.sessionInitPending = false;
        });
      } else if (ShortVideoPlayer.activeController === this) {
        this.pushSessionMeta(ShortVideoPlayer.sharedSession, playing);
      }
    } catch (_e) {
    }
  }

  private pushSessionMeta(s: avSession.AVSession, playing: boolean): void {
    try {
      const meta: avSession.AVMetadata = {
        assetId: 'douflow_cur',
        title: this.metaTitle !== '' ? this.metaTitle : '抖音山寨版 短视频',
        artist: this.metaAuthor !== '' ? this.metaAuthor : '抖音山寨版',
        mediaImage: this.metaCover
      };
      void s.setAVMetadata(meta);
      const st: avSession.AVPlaybackState = {
        state: playing ? avSession.PlaybackState.PLAYBACK_STATE_PLAY : avSession.PlaybackState.PLAYBACK_STATE_PAUSE
      };
      void s.setAVPlaybackState(st);
    } catch (_e) {
    }
  }

  /** 离屏休眠：硬释放底层硬件解码器但保持壳对象可复用，防止连续滑刷 100+ 视频时解码池饱和 */
  async hibernate(): Promise<void> {
    this.autoPlay = false;
    this.sessionSeq += 1;
    if (ShortVideoPlayer.activeController === this) {
      ShortVideoPlayer.activeController = null;
    }
    if (this.player !== null) {
      const p: media.AVPlayer = this.player;
      this.player = null;
      this.state = 'idle';
      try {
        await p.release();
      } catch (_e) {
      }
    }
  }

  async release(): Promise<void> {
    this.destroyed = true;
    await this.hibernate();
  }
}

/**
 * LazyForEach 专用增量差分视频数据源（支持 onDataAdd / onDataDelete / onDataMove，禁止整表硬刷跳变）。
 */
export class VideoFeedDataSource implements IDataSource {
  private items: DouVideoItem[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): DouVideoItem {
    return this.items[index];
  }

  allItems(): DouVideoItem[] {
    return this.items;
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx: number = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }

  appendBatch(batch: DouVideoItem[]): number {
    let added: number = 0;
    const existing: Set<string> = new Set<string>();
    for (let i: number = 0; i < this.items.length; i++) {
      existing.add(this.items[i].awemeId);
    }
    for (let i: number = 0; i < batch.length; i++) {
      if (!existing.has(batch[i].awemeId)) {
        existing.add(batch[i].awemeId);
        const pos: number = this.items.length;
        this.items.push(batch[i]);
        added += 1;
        for (let k: number = 0; k < this.listeners.length; k++) {
          this.listeners[k].onDataAdd(pos);
        }
      }
    }
    return added;
  }

  replaceAllWithDiff(next: DouVideoItem[]): void {
    const oldLen: number = this.items.length;
    if (oldLen === 0) {
      this.appendBatch(next);
      return;
    }
    // 先删多余项，再原地变更与追加，保持逐项平滑转场
    for (let i: number = oldLen - 1; i >= next.length; i--) {
      this.items.pop();
      for (let k: number = 0; k < this.listeners.length; k++) {
        this.listeners[k].onDataDelete(i);
      }
    }
    for (let i: number = 0; i < next.length; i++) {
      if (i < this.items.length) {
        this.items[i] = next[i];
        for (let k: number = 0; k < this.listeners.length; k++) {
          this.listeners[k].onDataChange(i);
        }
      } else {
        this.items.push(next[i]);
        for (let k: number = 0; k < this.listeners.length; k++) {
          this.listeners[k].onDataAdd(i);
        }
      }
    }
  }

  updateItem(index: number, item: DouVideoItem): void {
    if (index < 0 || index >= this.items.length) {
      return;
    }
    this.items[index] = item;
    for (let k: number = 0; k < this.listeners.length; k++) {
      this.listeners[k].onDataChange(index);
    }
  }
}
