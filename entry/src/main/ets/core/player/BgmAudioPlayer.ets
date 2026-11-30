import { media } from '@kit.MediaKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DouHttp } from '../net/DouHttp';

/**
 * 图文笔记专用原声 BGM 轻量循环播放器（零 Surface 占用）。
 */
export class BgmAudioPlayer {
  private player: media.AVPlayer | null = null;
  private state: string = 'idle';
  private destroyed: boolean = false;
  private wantPlay: boolean = false;

  async playUrl(url: string): Promise<void> {
    if (url === '' || this.destroyed) {
      return;
    }
    this.wantPlay = true;
    try {
      if (this.player === null) {
        const p: media.AVPlayer = await media.createAVPlayer();
        if (this.destroyed) {
          void p.release();
          return;
        }
        this.player = p;
        p.on('stateChange', (st: string) => {
          this.state = st;
          if (st === 'initialized') {
            p.prepare().catch((_e: BusinessError) => {
            });
          } else if (st === 'prepared') {
            try {
              p.loop = true;
            } catch (_e) {
            }
            if (this.wantPlay) {
              p.play().catch((_e: BusinessError) => {
              });
            }
          }
        });
      }
      if (this.state !== 'idle') {
        await this.player.reset();
        this.state = 'idle';
      }
      const source: media.MediaSource = media.createMediaSourceWithUrl(url, DouHttp.mediaHeaders());
      await this.player.setMediaSource(source);
    } catch (_e) {
      try {
        if (this.player !== null) {
          this.player.url = url;
        }
      } catch (_e2) {
      }
    }
  }

  pause(): void {
    this.wantPlay = false;
    if (this.player !== null && this.state === 'playing') {
      this.player.pause().catch((_e: BusinessError) => {
      });
    }
  }

  resume(): void {
    this.wantPlay = true;
    if (this.player !== null && (this.state === 'paused' || this.state === 'prepared')) {
      this.player.play().catch((_e: BusinessError) => {
      });
    }
  }

  async release(): Promise<void> {
    this.destroyed = true;
    this.wantPlay = false;
    if (this.player !== null) {
      const p: media.AVPlayer = this.player;
      this.player = null;
      this.state = 'released';
      try {
        await p.release();
      } catch (_e) {
      }
    }
  }
}
