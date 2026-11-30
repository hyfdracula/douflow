import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DouVideoItem, MixRouteParam, UserProfileRouteParam } from '../../common/Types';
import { DouInteractApi } from '../../core/api/DouInteractApi';
import { DouMediaSaver, DownloadResult } from '../../core/api/DouMediaSaver';
import { DouHttp } from '../../core/net/DouHttp';
import { BgmAudioPlayer } from '../../core/player/BgmAudioPlayer';
import { computeShortVideoBox, ShortVideoPlayer, VideoRenderBox } from '../../core/player/ShortVideoPlayer';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';

const QUICK_SPEEDS: SegmentOption[] = [
  { id: '0.75', label: '0.75x' },
  { id: '1', label: '1.0x' },
  { id: '1.25', label: '1.25x' },
  { id: '1.5', label: '1.5x' },
  { id: '2', label: '2.0x' }
];

/**
 * 极简贴边、零模糊过绘、120Hz 高帧率短视频 / 图文舞台组件：
 * - 视频层之上零 .backgroundEffect 实时模糊 pass，彻底消除 GPU 回读掉帧，画面直观通透；
 * - 控件极度精简并紧贴屏幕右下边缘（右侧仅单列 5 项纯净图标，更多能力收拢进液态玻璃抽屉）；
 * - 离屏距离 > 1 自动 hibernate 硬释放硬件解码器，仅预缓冲下一条（activeIndex + 1），久刷不卡顿。
 */
@Component
export struct FeedVideoSlide {
  @Prop item: DouVideoItem;
  @Prop index: number = 0;
  @Prop @Watch('onActiveChanged') activeIndex: number = 0;
  @Prop @Watch('onActiveChanged') pageActive: boolean = true;
  @Prop bottomSafeReserve: number = 66;

  onOpenComments: (item: DouVideoItem) => void = () => {};
  onOpenUser: (param: UserProfileRouteParam) => void = () => {};
  onOpenMix: (param: MixRouteParam) => void = () => {};
  onAutoNext: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('videoCleanMode') videoCleanMode: boolean = false;
  @StorageLink('appBackgroundTick') @Watch('onAppBgTick') appBackgroundTick: number = 0;

  @State private stageW: number = 390;
  @State private stageH: number = 844;
  @State private videoW: number = 720;
  @State private videoH: number = 1280;
  @State private isPlaying: boolean = false;
  @State private hasFirstFrame: boolean = false;
  @State private isBuffering: boolean = false;
  @State private errorMsg: string = '';
  @State private currentMs: number = 0;
  @State private durationMs: number = 0;
  @State private draggingSeek: boolean = false;
  @State private dragMs: number = 0;
  @State private speedBoost: boolean = false;
  @State private currentSpeed: string = '1';
  @State private descExpanded: boolean = false;
  @State private moreSheetOpen: boolean = false;

  @State private isDigged: boolean = false;
  @State private diggCount: number = 0;
  @State private isCollected: boolean = false;
  @State private collectCount: number = 0;
  @State private isFollowed: boolean = false;
  @State private commentCount: number = 0;
  @State private savingMedia: boolean = false;
  @State private photoIndex: number = 0;

  // 双击弹性红心状态
  @State private burstVisible: boolean = false;
  @State private burstX: number = 180;
  @State private burstY: number = 360;
  @State private burstScale: number = 0.2;
  @State private burstOpacity: number = 0;

  private player: ShortVideoPlayer | null = null;
  private bgmPlayer: BgmAudioPlayer | null = null;
  private xCtrl: XComponentController = new XComponentController();
  private surfaceId: string = '';
  private loadedId: string = '';
  private lastTapMs: number = 0;
  private singleTapTimer: number = -1;
  private burstTimer: number = -1;

  aboutToAppear(): void {
    this.syncLocalFields();
    this.currentSpeed = String(PrefsStore.settings().defaultSpeed);
    if (!this.item.isPhotoSlide) {
      this.player = new ShortVideoPlayer({
        onStateChange: (st: string) => {
          this.isPlaying = st === 'playing';
          if (st === 'playing' || st === 'prepared') {
            this.hasFirstFrame = true;
            this.errorMsg = '';
          }
        },
        onTimeUpdate: (ms: number) => {
          if (!this.draggingSeek) {
            this.currentMs = ms;
          }
        },
        onDuration: (dur: number) => {
          if (dur > 0) {
            this.durationMs = dur;
          }
        },
        onBuffering: (buf: boolean) => {
          this.isBuffering = buf;
        },
        onVideoSize: (w: number, h: number) => {
          this.videoW = w;
          this.videoH = h;
        },
        onCompleted: () => {
          if (PrefsStore.settings().autoPlayNext && !PrefsStore.settings().loopSingle) {
            this.onAutoNext();
          } else if (this.player !== null) {
            this.player.seek(0);
            this.player.play();
          }
        },
        onError: (msg: string) => {
          this.errorMsg = msg;
        }
      });
      this.player.setLoop(PrefsStore.settings().loopSingle);
      this.player.setSpeed(PrefsStore.settings().defaultSpeed);
    } else {
      this.bgmPlayer = new BgmAudioPlayer();
      if (this.isCurrentlyActive()) {
        this.startPhotoSlideAudio();
      }
    }
  }

  aboutToDisappear(): void {
    if (this.singleTapTimer >= 0) {
      clearTimeout(this.singleTapTimer);
      this.singleTapTimer = -1;
    }
    if (this.burstTimer >= 0) {
      clearTimeout(this.burstTimer);
      this.burstTimer = -1;
    }
    if (this.player !== null) {
      void this.player.release();
      this.player = null;
    }
    if (this.bgmPlayer !== null) {
      void this.bgmPlayer.release();
      this.bgmPlayer = null;
    }
  }

  private syncLocalFields(): void {
    this.videoW = this.item.width > 0 ? this.item.width : 720;
    this.videoH = this.item.height > 0 ? this.item.height : 1280;
    this.durationMs = this.item.durationMs > 0 ? this.item.durationMs : 0;
    this.isDigged = this.item.isDigged;
    this.diggCount = this.item.diggCount;
    this.isCollected = this.item.isCollected;
    this.collectCount = this.item.collectCount;
    this.isFollowed = this.item.author.isFollowed;
    this.commentCount = this.item.commentCount;
  }

  private isCurrentlyActive(): boolean {
    return this.pageActive && this.index === this.activeIndex;
  }

  private isNextAhead(): boolean {
    return this.pageActive && this.index === this.activeIndex + 1;
  }

  private onAppBgTick(): void {
    if (this.player !== null) {
      this.player.pause();
    }
    if (this.bgmPlayer !== null) {
      this.bgmPlayer.pause();
    }
  }

  private onActiveChanged(): void {
    if (this.item.isPhotoSlide) {
      if (this.isCurrentlyActive()) {
        this.startPhotoSlideAudio();
        PrefsStore.pushHistory(this.item);
      } else if (this.bgmPlayer !== null) {
        this.bgmPlayer.pause();
      }
      return;
    }
    if (this.player === null) {
      return;
    }
    if (this.isCurrentlyActive()) {
      PrefsStore.pushHistory(this.item);
      if (this.loadedId !== this.item.awemeId) {
        this.kickLoad(true);
      } else {
        this.player.play();
      }
    } else if (this.isNextAhead()) {
      this.player.pause();
      // 仅预热紧邻的下一条（activeIndex + 1），兼顾秒开与低带宽低功耗
      if (this.loadedId !== this.item.awemeId && this.surfaceId !== '') {
        this.kickLoad(false);
      }
    } else if (Math.abs(this.index - this.activeIndex) === 1) {
      this.player.pause();
    } else {
      // 距离超过 1 条：硬释放底层解码器，确保连刷百条丝毫不卡
      this.loadedId = '';
      this.hasFirstFrame = false;
      this.isPlaying = false;
      void this.player.hibernate();
    }
  }

  private startPhotoSlideAudio(): void {
    if (this.bgmPlayer !== null && this.item.music.playUrl !== '') {
      void this.bgmPlayer.playUrl(this.item.music.playUrl);
      this.isPlaying = true;
    }
  }

  private kickLoad(autoPlay: boolean): void {
    if (this.player === null || this.surfaceId === '') {
      return;
    }
    this.loadedId = this.item.awemeId;
    this.errorMsg = '';
    this.player.setSurfaceId(this.surfaceId);
    void this.player.loadCandidates(
      this.item.playUrls,
      autoPlay,
      this.item.desc,
      this.item.author.nickname,
      this.item.cover
    );
  }

  private handleStageTap(tapX: number, tapY: number): void {
    const now: number = Date.now();
    if (now - this.lastTapMs < 260) {
      if (this.singleTapTimer >= 0) {
        clearTimeout(this.singleTapTimer);
        this.singleTapTimer = -1;
      }
      this.lastTapMs = 0;
      this.triggerHeartBurst(tapX, tapY);
      if (!this.isDigged) {
        this.toggleLike();
      }
      return;
    }
    this.lastTapMs = now;
    this.singleTapTimer = setTimeout(() => {
      this.singleTapTimer = -1;
      if (this.item.isPhotoSlide) {
        if (this.bgmPlayer !== null) {
          if (this.isPlaying) {
            this.bgmPlayer.pause();
            this.isPlaying = false;
          } else {
            this.bgmPlayer.resume();
            this.isPlaying = true;
          }
          Haptics.tap();
        }
        return;
      }
      if (this.player !== null) {
        Haptics.tap();
        this.player.togglePlay();
      }
    }, 240);
  }

  private triggerHeartBurst(x: number, y: number): void {
    Haptics.confirm();
    this.burstX = x;
    this.burstY = y;
    this.burstScale = 0.25;
    this.burstOpacity = 1;
    this.burstVisible = true;
    this.getUIContext().animateTo(Motion.flagshipSnappy(), () => {
      this.burstScale = 1.25;
    });
    if (this.burstTimer >= 0) {
      clearTimeout(this.burstTimer);
    }
    this.burstTimer = setTimeout(() => {
      this.burstTimer = -1;
      this.getUIContext().animateTo(Motion.fadeOpts(220), () => {
        this.burstScale = 1.6;
        this.burstOpacity = 0;
      });
      setTimeout(() => {
        this.burstVisible = false;
      }, 240);
    }, 340);
  }

  private toggleLike(): void {
    const next: boolean = !this.isDigged;
    this.isDigged = next;
    this.diggCount = Math.max(0, this.diggCount + (next ? 1 : -1));
    this.item.isDigged = next;
    this.item.diggCount = this.diggCount;
    PrefsStore.toggleLikedId(this.item.awemeId);
    if (next) {
      Haptics.confirm();
    } else {
      Haptics.soft();
    }
    if (DouHttp.isLoggedIn()) {
      void DouInteractApi.diggAweme(this.item.awemeId, next);
    }
  }

  private toggleCollect(): void {
    const next: boolean = PrefsStore.toggleLocalFav(this.item);
    this.isCollected = next;
    this.collectCount = Math.max(0, this.collectCount + (next ? 1 : -1));
    this.item.isCollected = next;
    this.item.collectCount = this.collectCount;
    if (next) {
      Haptics.success();
      Toast.ok('已加入收藏');
    } else {
      Haptics.soft();
      Toast.info('已取消收藏');
    }
    if (DouHttp.isLoggedIn()) {
      void DouInteractApi.collectAweme(this.item.awemeId, next);
    }
  }

  private toggleFollow(): void {
    if (this.item.author.secUid === '') {
      return;
    }
    const next: boolean = PrefsStore.toggleFollowedSecUid(this.item.author.secUid);
    this.isFollowed = next;
    this.item.author.isFollowed = next;
    if (next) {
      Haptics.success();
      Toast.ok('已关注 ' + this.item.author.nickname);
    } else {
      Haptics.soft();
    }
    if (DouHttp.isLoggedIn()) {
      void DouInteractApi.followAuthor(this.item.author.secUid, next);
    }
  }

  private async saveNoWatermark(writeToAlbum: boolean): Promise<void> {
    if (this.savingMedia) {
      return;
    }
    this.savingMedia = true;
    this.moreSheetOpen = false;
    Haptics.tap();
    Toast.info('正在提取无水印原片...');
    const res: DownloadResult = await DouMediaSaver.saveWork(this.item, writeToAlbum);
    this.savingMedia = false;
    if (res.ok) {
      Haptics.success();
      Toast.ok(res.message);
    } else {
      Toast.err(res.message);
    }
  }

  private blockCurrentAuthor(): void {
    const name: string = this.item.author.nickname.trim();
    if (name === '') {
      return;
    }
    const cfg: AppSettings = PrefsStore.settings();
    if (cfg.blockedAuthors.indexOf(name) < 0) {
      cfg.blockedAuthors.push(name);
      PrefsStore.saveSettings(cfg);
    }
    this.moreSheetOpen = false;
    Haptics.warn();
    Toast.ok('已屏蔽作者：' + name);
    this.onAutoNext();
  }

  private renderBox(): VideoRenderBox {
    return computeShortVideoBox(this.stageW, this.stageH, this.videoW, this.videoH, true);
  }

  @Builder
  private moreSheetBuilder() {
    Column({ space: 14 }) {
      // 快捷操作行：无水印存相册 / 清屏观看 / 复制链接 / 屏蔽作者
      Row({ space: 10 }) {
        // 原生 SaveButton 授权保存无水印视频到相册
        Column({ space: 6 }) {
          SaveButton({
            icon: SaveIconStyle.FULL_FILLED,
            buttonType: ButtonType.Circle
          })
            .width(46)
            .height(46)
            .iconSize(20)
            .iconColor(Tokens.accentInk)
            .backgroundColor(Tokens.accent)
            .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
              void this.saveNoWatermark(result === SaveButtonOnClickResult.SUCCESS);
            })
          Text(this.savingMedia ? '保存中' : '无水印保存')
            .fontSize(11.5)
            .fontColor(Tokens.fg)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Center)

        this.SheetActionItem($r('sys.symbol.eye_slash'), '清屏观看', () => {
          this.moreSheetOpen = false;
          Haptics.soft();
          AppStorage.setOrCreate('videoCleanMode', true);
        })

        this.SheetActionItem($r('sys.symbol.link'), '复制链接', () => {
          this.moreSheetOpen = false;
          Haptics.success();
          Format.copyText(this.item.shareUrl);
          Toast.ok('已复制作品链接');
        })

        this.SheetActionItem($r('sys.symbol.nosign'), '屏蔽作者', () => {
          this.blockCurrentAuthor();
        })
      }
      .width('100%')
      .padding({ top: 4 })

      if (this.item.mix.mixId !== '' && this.item.mix.mixName !== '') {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.rectangle_stack')).fontSize(16).fontColor([Tokens.accent])
          Text('查看合集 · ' + this.item.mix.mixName)
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.fg)
            .layoutWeight(1)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(13).fontColor([Tokens.dim2])
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 11, bottom: 11 })
        .borderRadius(Tokens.rCard)
        .backgroundColor(Mat.cardBg(this.hdsOn))
        .border(Mat.cardBorder(this.hdsOn))
        .onClick(() => {
          this.moreSheetOpen = false;
          Haptics.tap();
          this.onOpenMix({
            mixId: this.item.mix.mixId,
            mixName: this.item.mix.mixName,
            authorName: this.item.author.nickname
          });
        })
      }

      if (!this.item.isPhotoSlide) {
        Column({ space: 8 }) {
          Text('当前视频倍速')
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .width('100%')
          SlidingSegment({
            options: QUICK_SPEEDS,
            selected: this.currentSpeed,
            compact: true,
            onSelect: (id: string) => {
              this.currentSpeed = id;
              const rate: number = Number(id);
              if (this.player !== null) {
                this.player.setSpeed(rate);
              }
              Toast.info('倍速已切换为 ' + id + 'x');
            }
          })
        }
        .width('100%')
      }

      Row().width('100%').height(this.bottomInset + 6)
    }
    .width('100%')
    .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8 })
    .backgroundColor(Tokens.isDark ? '#CC12151E' : '#F2F4F6F9')
  }

  @Builder
  private SheetActionItem(symbol: Resource, label: string, onTap: () => void) {
    Column({ space: 6 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(symbol).fontSize(20).fontColor([Tokens.fg])
      }
      .width(46)
      .height(46)
      .borderRadius(23)
      .backgroundColor(Tokens.surface2)
      Text(label).fontSize(11.5).fontColor(Tokens.fg)
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .onClick(() => {
      onTap();
    })
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 1. 视频 / 图文核心舞台
      if (this.item.isPhotoSlide && this.item.imageUrls.length > 0) {
        Stack({ alignContent: Alignment.Bottom }) {
          Swiper() {
            ForEach(this.item.imageUrls, (img: string) => {
              Image(img)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Contain)
                .backgroundColor('#050608')
            }, (img: string) => img)
          }
          .width('100%')
          .height('100%')
          .indicator(false)
          .loop(true)
          .onChange((idx: number) => {
            this.photoIndex = idx;
            Haptics.tick();
          })

          if (this.item.imageUrls.length > 1 && !this.videoCleanMode) {
            Text((this.photoIndex + 1) + ' / ' + this.item.imageUrls.length)
              .fontSize(11.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 9, right: 9, top: 3, bottom: 3 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#73000000')
              .margin({ bottom: this.bottomSafeReserve + 86 })
          }
        }
        .width('100%')
        .height('100%')
        .onClick((e: ClickEvent) => {
          this.handleStageTap(e.x, e.y);
        })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          XComponent({
            id: 'df_xc_' + this.item.awemeId,
            type: XComponentType.SURFACE,
            controller: this.xCtrl
          })
            .width(this.renderBox().w)
            .height(this.renderBox().h)
            .onLoad(() => {
              this.surfaceId = this.xCtrl.getXComponentSurfaceId();
              if (this.player !== null) {
                this.player.setSurfaceId(this.surfaceId);
                if (this.isCurrentlyActive()) {
                  this.kickLoad(true);
                } else if (this.isNextAhead()) {
                  this.kickLoad(false);
                }
              }
            })

          // 首帧就绪前展示高清封面，杜绝黑屏闪烁
          if (!this.hasFirstFrame && this.item.cover !== '') {
            Image(this.item.cover)
              .width(this.renderBox().w)
              .height(this.renderBox().h)
              .objectFit(ImageFit.Cover)
          }
        }
        .width('100%')
        .height('100%')
        .clip(true)
        .onClick((e: ClickEvent) => {
          this.handleStageTap(e.x, e.y);
        })
        .gesture(
          LongPressGesture({ repeat: false, duration: 300 })
            .onAction(() => {
              if (this.player !== null && this.isPlaying) {
                Haptics.long();
                this.speedBoost = true;
                this.player.setSpeed(2.0);
              }
            })
            .onActionEnd(() => {
              if (this.speedBoost) {
                this.speedBoost = false;
                if (this.player !== null) {
                  this.player.setSpeed(Number(this.currentSpeed));
                }
              }
            })
            .onActionCancel(() => {
              if (this.speedBoost) {
                this.speedBoost = false;
                if (this.player !== null) {
                  this.player.setSpeed(Number(this.currentSpeed));
                }
              }
            })
        )
      }

      // 2. 极简暂停播放图标（无重度模糊遮罩）
      if (!this.isPlaying && !this.isBuffering && this.errorMsg === '' && !this.item.isPhotoSlide && this.hasFirstFrame) {
        SymbolGlyph($r('sys.symbol.play_fill'))
          .fontSize(52)
          .fontColor(['#B8FFFFFF'])
          .shadow({ radius: 14, color: '#66000000', offsetY: 2 })
          .hitTestBehavior(HitTestMode.None)
      }

      // 3. 缓冲加载指示器
      if (this.isBuffering && !this.item.isPhotoSlide) {
        LoadingProgress()
          .width(32)
          .height(32)
          .color('#E6FFFFFF')
          .hitTestBehavior(HitTestMode.None)
      }

      // 4. 播放失败轻提示
      if (this.errorMsg !== '' && !this.item.isPhotoSlide) {
        Column({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.wifi_slash')).fontSize(26).fontColor(['#CCFFFFFF'])
          Text(this.errorMsg).fontSize(Tokens.fsFoot).fontColor('#E6FFFFFF')
          Text('重试')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .padding({ left: 18, right: 18, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => {
              Haptics.tap();
              this.loadedId = '';
              this.kickLoad(true);
            })
        }
        .padding(16)
        .borderRadius(Tokens.rLg)
        .backgroundColor('#B310131C')
      }

      // 5. 长按 2.0x 倍速轻提示
      if (this.speedBoost) {
        Column() {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.bolt_fill')).fontSize(13).fontColor([Tokens.accent])
            Text('2.0x 倍速中').fontSize(12).fontWeight(FontWeight.Medium).fontColor('#FFFFFF')
          }
          .padding({ left: 12, right: 12, top: 5, bottom: 5 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#8C0A0C12')
          .margin({ top: 96 })
          Blank()
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.Center)
        .hitTestBehavior(HitTestMode.None)
      }

      // 6. 双击弹性红心
      if (this.burstVisible) {
        SymbolGlyph($r('sys.symbol.heart_fill'))
          .fontSize(82)
          .fontColor([Tokens.accent])
          .scale({ x: this.burstScale, y: this.burstScale })
          .opacity(this.burstOpacity)
          .position({ x: this.burstX - 41, y: this.burstY - 41 })
          .hitTestBehavior(HitTestMode.None)
      }

      // 7. 极简贴边交互覆层（零气泡、紧贴屏幕最右与最底缘，中心 90%+ 画面 100% 无遮挡）
      if (!this.videoCleanMode) {
        Column() {
          Blank()

          Row({ space: 6 }) {
            // 左下角贴边：作者 + 2 行精简文案 + 极细原声条
            Column({ space: 4 }) {
              Row({ space: 6 }) {
                Text('@' + this.item.author.nickname)
                  .fontSize(15.5)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .textShadow({ radius: 6, color: '#99000000', offsetY: 1 })
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 210 })
                  .onClick(() => {
                    if (this.item.author.secUid !== '') {
                      Haptics.tap();
                      this.onOpenUser({
                        secUid: this.item.author.secUid,
                        nickname: this.item.author.nickname,
                        avatar: this.item.author.avatar
                      });
                    }
                  })

                if (this.item.isPhotoSlide) {
                  Text('图文')
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 6, right: 6, top: 1.5, bottom: 1.5 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#7325F4EE')
                }
              }
              .alignItems(VerticalAlign.Center)

              if (this.item.desc !== '') {
                Text(this.item.desc)
                  .fontSize(13.5)
                  .fontColor('#F2FFFFFF')
                  .textShadow({ radius: 5, color: '#8C000000', offsetY: 1 })
                  .lineHeight(18.5)
                  .maxLines(this.descExpanded ? 8 : 2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .onClick(() => {
                    Haptics.tap();
                    this.getUIContext().animateTo(Motion.readingOpts(), () => {
                      this.descExpanded = !this.descExpanded;
                    });
                  })
              }

              if (this.item.music.title !== '') {
                Row({ space: 4 }) {
                  SymbolGlyph($r('sys.symbol.music'))
                    .fontSize(11.5)
                    .fontColor(['#CCFFFFFF'])
                  Text(this.item.music.title)
                    .fontSize(11.5)
                    .fontColor('#CCFFFFFF')
                    .textShadow({ radius: 4, color: '#80000000', offsetY: 1 })
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 210 })
                }
                .alignItems(VerticalAlign.Center)
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            // 右下角紧贴右边距的单列极简互动条（头像 + 赞 + 评 + 藏 + 更多，零圆形气泡）
            Column({ space: 12 }) {
              // 作者头像 + 关注徽标
              Stack({ alignContent: Alignment.Bottom }) {
                Image(this.item.author.avatar)
                  .width(42)
                  .height(42)
                  .borderRadius(21)
                  .objectFit(ImageFit.Cover)
                  .border({ width: 1.5, color: '#F2FFFFFF' })
                  .backgroundColor('#222633')
                  .onClick(() => {
                    if (this.item.author.secUid !== '') {
                      Haptics.tap();
                      this.onOpenUser({
                        secUid: this.item.author.secUid,
                        nickname: this.item.author.nickname,
                        avatar: this.item.author.avatar
                      });
                    }
                  })

                if (!this.isFollowed) {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.plus')).fontSize(10).fontColor(['#FFFFFF'])
                  }
                  .width(18)
                  .height(18)
                  .borderRadius(9)
                  .backgroundColor(Tokens.accent)
                  .offset({ y: 7 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
                  .onClick(() => {
                    this.toggleFollow();
                  })
                }
              }
              .width(44)
              .height(48)

              // 点赞
              Column({ space: 2 }) {
                SymbolGlyph(this.isDigged ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                  .fontSize(27)
                  .fontColor([this.isDigged ? Tokens.accent : '#FFFFFF'])
                  .shadow({ radius: 7, color: '#80000000', offsetY: 1 })
                  .symbolEffect(Motion.replaceEffect(), this.isDigged ? 1 : 0)
                Text(Format.countOrLabel(this.diggCount, '赞'))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#F5FFFFFF')
                  .textShadow({ radius: 4, color: '#8C000000', offsetY: 1 })
                  .contentTransition(Motion.numTransitionIfPos(this.diggCount))
              }
              .width(46)
              .alignItems(HorizontalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
              .onClick(() => {
                this.toggleLike();
              })

              // 评论
              Column({ space: 2 }) {
                SymbolGlyph($r('sys.symbol.message_fill'))
                  .fontSize(25)
                  .fontColor(['#FFFFFF'])
                  .shadow({ radius: 7, color: '#80000000', offsetY: 1 })
                Text(Format.countOrLabel(this.commentCount, '评论'))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#F5FFFFFF')
                  .textShadow({ radius: 4, color: '#8C000000', offsetY: 1 })
                  .contentTransition(Motion.numTransitionIfPos(this.commentCount))
              }
              .width(46)
              .alignItems(HorizontalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
              .onClick(() => {
                Haptics.tap();
                this.onOpenComments(this.item);
              })

              // 收藏
              Column({ space: 2 }) {
                SymbolGlyph(this.isCollected ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
                  .fontSize(26)
                  .fontColor([this.isCollected ? Tokens.gold : '#FFFFFF'])
                  .shadow({ radius: 7, color: '#80000000', offsetY: 1 })
                  .symbolEffect(Motion.replaceEffect(), this.isCollected ? 1 : 0)
                Text(Format.countOrLabel(this.collectCount, '收藏'))
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#F5FFFFFF')
                  .textShadow({ radius: 4, color: '#8C000000', offsetY: 1 })
                  .contentTransition(Motion.numTransitionIfPos(this.collectCount))
              }
              .width(46)
              .alignItems(HorizontalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
              .onClick(() => {
                this.toggleCollect();
              })

              // 更多（无水印保存 / 清屏 / 倍速 / 复制链接 / 屏蔽作者）
              Column({ space: 2 }) {
                SymbolGlyph($r('sys.symbol.dot_grid_1x2'))
                  .fontSize(22)
                  .fontColor(['#F2FFFFFF'])
                  .shadow({ radius: 7, color: '#80000000', offsetY: 1 })
                Text('更多')
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#E6FFFFFF')
                  .textShadow({ radius: 4, color: '#8C000000', offsetY: 1 })
              }
              .width(46)
              .alignItems(HorizontalAlign.Center)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
              .onClick(() => {
                Haptics.tap();
                this.moreSheetOpen = true;
              })
            }
            .width(48)
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .padding({ left: 10, right: 6, bottom: 2 })
          .alignItems(VerticalAlign.Bottom)

          // 贴底极细进度条（紧挨超薄底栏，仅在拖拽时放大显示时间）
          if (!this.item.isPhotoSlide && this.durationMs > 0) {
            Column({ space: 2 }) {
              if (this.draggingSeek) {
                Text(Format.durationMs(this.dragMs) + ' / ' + Format.durationMs(this.durationMs))
                  .fontSize(12)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 10, right: 10, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#99050608')
              }
              Slider({
                value: this.draggingSeek ? this.dragMs : this.currentMs,
                min: 0,
                max: Math.max(1000, this.durationMs),
                style: SliderStyle.OutSet
              })
                .width('100%')
                .height(16)
                .trackThickness(this.draggingSeek ? 4.5 : 2)
                .blockSize({
                  width: this.draggingSeek ? 13 : 6,
                  height: this.draggingSeek ? 13 : 6
                })
                .blockColor('#E6FFFFFF')
                .trackColor('#33FFFFFF')
                .selectedColor('#D9FFFFFF')
                .onChange((val: number, mode: SliderChangeMode) => {
                  if (mode === SliderChangeMode.Begin || mode === SliderChangeMode.Moving) {
                    this.draggingSeek = true;
                    this.dragMs = val;
                  } else {
                    this.draggingSeek = false;
                    this.currentMs = val;
                    Haptics.tick();
                    if (this.player !== null) {
                      this.player.seek(val);
                    }
                  }
                })
            }
            .width('100%')
            .padding({ left: 6, right: 6 })
          }

          Row().width('100%').height(this.bottomSafeReserve)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(140)))
      } else {
        // 清屏模式右下角极小退出按钮
        Column() {
          Blank()
          Row() {
            Blank()
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.eye')).fontSize(14).fontColor(['#E6FFFFFF'])
              Text('恢复').fontSize(11.5).fontColor('#E6FFFFFF')
            }
            .padding({ left: 10, right: 10, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor('#73050608')
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.soft();
              AppStorage.setOrCreate('videoCleanMode', false);
            })
          }
          .width('100%')
          .padding({ right: 10, bottom: this.bottomInset + 14 })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }

      // 8. 独立 0x0 锚点绑定「更多操作」液态玻璃抽屉
      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.moreSheetOpen, this.moreSheetBuilder(),
          Mat.sheetOpts(this.hdsOn, SheetSize.FIT_CONTENT, () => {
            this.moreSheetOpen = false;
          }, false, true))
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#050608')
    .onAreaChange((_oldVal: Area, newVal: Area) => {
      const w: number = Number(newVal.width);
      const h: number = Number(newVal.height);
      if (w > 10 && h > 10) {
        this.stageW = w;
        this.stageH = h;
      }
    })
  }
}
