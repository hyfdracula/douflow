import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DouVideoItem, MixRouteParam, UserProfileRouteParam } from '../../common/Types';
import { DouInteractApi } from '../../core/api/DouInteractApi';
import { DouMediaSaver, DownloadResult } from '../../core/api/DouMediaSaver';
import { DouHttp } from '../../core/net/DouHttp';
import { BgmAudioPlayer } from '../../core/player/BgmAudioPlayer';
import { computeShortVideoBox, ShortVideoPlayer, VideoRenderBox } from '../../core/player/ShortVideoPlayer';
import { PrefsStore } from '../../core/storage/PrefsStore';

/**
 * 单条沉浸式短视频 / 图文笔记舞台组件：
 * - 视频使用原生 AVPlayer + XComponent 零拉伸硬解，自动回退候选直链；
 * - 图文笔记（awemeType === 68）自动切换横向画廊 Swiper + BgmAudioPlayer 原声循环；
 * - 支持单击暂停、双击弹性红心点赞、长按 2 倍速液态玻璃胶囊、清屏纯净模式、一键无水印保存与可拖拽进度条。
 */
@Component
export struct FeedVideoSlide {
  @Prop item: DouVideoItem;
  @Prop index: number = 0;
  @Prop @Watch('onActiveChanged') activeIndex: number = 0;
  @Prop @Watch('onActiveChanged') pageActive: boolean = true;
  @Prop bottomSafeReserve: number = 96;

  onOpenComments: (item: DouVideoItem) => void = () => {};
  onOpenUser: (param: UserProfileRouteParam) => void = () => {};
  onOpenMix: (param: MixRouteParam) => void = () => {};
  onAutoNext: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('accentRev') accentRev: number = 0;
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
  @State private cleanMode: boolean = false;
  @State private descExpanded: boolean = false;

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

  private isNearActive(): boolean {
    return this.pageActive && Math.abs(this.index - this.activeIndex) <= 1;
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
    } else if (this.isNearActive()) {
      this.player.pause();
      // 下一页提前静默 prepare（showFirstFrameOnPrepare 首帧就绪）
      if (this.loadedId !== this.item.awemeId && this.surfaceId !== '') {
        this.kickLoad(false);
      }
    } else {
      this.player.pause();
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
    if (now - this.lastTapMs < 270) {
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
    }, 250);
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
      this.getUIContext().animateTo(Motion.fadeOpts(240), () => {
        this.burstScale = 1.65;
        this.burstOpacity = 0;
      });
      setTimeout(() => {
        this.burstVisible = false;
      }, 260);
    }, 360);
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

  private renderBox(): VideoRenderBox {
    return computeShortVideoBox(this.stageW, this.stageH, this.videoW, this.videoH, true);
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

          // 图文页码胶囊
          if (this.item.imageUrls.length > 1) {
            Text((this.photoIndex + 1) + ' / ' + this.item.imageUrls.length)
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 10, right: 10, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.hdsOn ? Color.Transparent : '#8010131C')
              .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, false))
              .border(Mat.videoRimBorder(this.hdsOn))
              .margin({ bottom: this.bottomSafeReserve + 116 })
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
                } else if (this.isNearActive()) {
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
              .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(180)))
          }
        }
        .width('100%')
        .height('100%')
        .clip(true)
        .onClick((e: ClickEvent) => {
          this.handleStageTap(e.x, e.y);
        })
        .gesture(
          LongPressGesture({ repeat: false, duration: 320 })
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
                  this.player.setSpeed(PrefsStore.settings().defaultSpeed);
                }
              }
            })
            .onActionCancel(() => {
              if (this.speedBoost) {
                this.speedBoost = false;
                if (this.player !== null) {
                  this.player.setSpeed(PrefsStore.settings().defaultSpeed);
                }
              }
            })
        )
      }

      // 2. 暂停态中央液态玻璃播放指示器
      if (!this.isPlaying && !this.isBuffering && this.errorMsg === '' && !this.item.isPhotoSlide && this.hasFirstFrame) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.play_fill'))
            .fontSize(30)
            .fontColor(['#FFFFFF'])
            .offset({ x: 2 })
        }
        .width(68)
        .height(68)
        .borderRadius(34)
        .backgroundColor(this.hdsOn ? Color.Transparent : '#8010131C')
        .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, true))
        .border(Mat.videoRimBorder(this.hdsOn))
        .hitTestBehavior(HitTestMode.None)
        .transition(Motion.fabTransition(this.motionMode))
      }

      // 3. 缓冲加载指示器
      if (this.isBuffering && !this.item.isPhotoSlide) {
        LoadingProgress()
          .width(34)
          .height(34)
          .color('#E6FFFFFF')
          .hitTestBehavior(HitTestMode.None)
      }

      // 4. 播放失败轻提示与重试按钮
      if (this.errorMsg !== '' && !this.item.isPhotoSlide) {
        Column({ space: 10 }) {
          SymbolGlyph($r('sys.symbol.wifi_slash'))
            .fontSize(28)
            .fontColor(['#CCFFFFFF'])
          Text(this.errorMsg)
            .fontSize(Tokens.fsFoot)
            .fontColor('#E6FFFFFF')
          Text('重新加载')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor('#FFFFFF')
            .padding({ left: 16, right: 16, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .onClick(() => {
              Haptics.tap();
              this.loadedId = '';
              this.kickLoad(true);
            })
        }
        .padding(18)
        .borderRadius(Tokens.rLg)
        .backgroundColor(this.hdsOn ? Color.Transparent : '#B310131C')
        .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, true))
        .border(Mat.videoRimBorder(this.hdsOn))
      }

      // 5. 长按 2.0x 倍速液态玻璃提示胶囊
      if (this.speedBoost) {
        Column() {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.bolt_fill'))
              .fontSize(14)
              .fontColor([Tokens.accent])
            Text('2.0x 倍速播放中')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
          }
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.hdsOn ? Color.Transparent : '#9910131C')
          .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, true))
          .border(Mat.videoRimBorder(this.hdsOn))
          .margin({ top: 108 })
          .transition(Motion.pillFloatTransition())

          Blank()
        }
        .width('100%')
        .height('100%')
        .alignItems(HorizontalAlign.Center)
        .hitTestBehavior(HitTestMode.None)
      }

      // 6. 双击弹性红心绽放动效
      if (this.burstVisible) {
        SymbolGlyph($r('sys.symbol.heart_fill'))
          .fontSize(84)
          .fontColor([Tokens.accent])
          .scale({ x: this.burstScale, y: this.burstScale })
          .opacity(this.burstOpacity)
          .position({ x: this.burstX - 42, y: this.burstY - 42 })
          .hitTestBehavior(HitTestMode.None)
      }

      // 7. 右侧液态玻璃互动控制栏 + 底部文案与进度条（支持清屏纯净模式一键收起）
      if (!this.cleanMode) {
        Column() {
          Blank()

          Row({ space: 10 }) {
            // 左侧底部：作者、合集胶囊、展开文案、音乐条
            Column({ space: 7 }) {
              if (this.item.mix.mixId !== '' && this.item.mix.mixName !== '') {
                Row({ space: 5 }) {
                  SymbolGlyph($r('sys.symbol.rectangle_stack'))
                    .fontSize(12)
                    .fontColor([Tokens.accent])
                  Text('合集 · ' + this.item.mix.mixName +
                    (this.item.mix.currentEpisode > 0 ? ' · 第' + this.item.mix.currentEpisode + '集' : ''))
                    .fontSize(11.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#F2FFFFFF')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 210 })
                }
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(this.hdsOn ? Color.Transparent : '#8010131C')
                .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, false))
                .border(Mat.videoRimBorder(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onClick(() => {
                  Haptics.tap();
                  this.onOpenMix({
                    mixId: this.item.mix.mixId,
                    mixName: this.item.mix.mixName,
                    authorName: this.item.author.nickname
                  });
                })
              }

              Row({ space: 8 }) {
                Text('@' + this.item.author.nickname)
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 200 })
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
                    .fontSize(10.5)
                    .fontWeight(FontWeight.Medium)
                    .fontColor('#FFFFFF')
                    .padding({ left: 7, right: 7, top: 2, bottom: 2 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor('#6625F4EE')
                }
              }
              .alignItems(VerticalAlign.Center)

              if (this.item.desc !== '') {
                Text(this.item.desc)
                  .fontSize(Tokens.fsBody)
                  .fontColor('#EBFFFFFF')
                  .lineHeight(20)
                  .maxLines(this.descExpanded ? 8 : 2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .animation(Motion.readingOpts())
                  .onClick(() => {
                    Haptics.tap();
                    this.getUIContext().animateTo(Motion.readingOpts(), () => {
                      this.descExpanded = !this.descExpanded;
                    });
                  })
              }

              if (this.item.music.title !== '') {
                Row({ space: 6 }) {
                  SymbolGlyph($r('sys.symbol.music'))
                    .fontSize(13)
                    .fontColor(['#CCFFFFFF'])
                  Text(this.item.music.title)
                    .fontSize(Tokens.fsCaption)
                    .fontColor('#CCFFFFFF')
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 215 })
                }
                .alignItems(VerticalAlign.Center)
              }
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            // 右侧纵列：头像关注 + 点赞 + 评论 + 收藏 + 无水印保存 + 分享 + 清屏
            Column({ space: 14 }) {
              // 作者头像 + 关注徽标
              Stack({ alignContent: Alignment.Bottom }) {
                Image(this.item.author.avatar)
                  .width(46)
                  .height(46)
                  .borderRadius(23)
                  .objectFit(ImageFit.Cover)
                  .border({ width: 1.5, color: '#E6FFFFFF' })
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
                    SymbolGlyph($r('sys.symbol.plus'))
                      .fontSize(11)
                      .fontColor(['#FFFFFF'])
                  }
                  .width(20)
                  .height(20)
                  .borderRadius(10)
                  .backgroundColor(Tokens.accent)
                  .offset({ y: 8 })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                  .onClick(() => {
                    this.toggleFollow();
                  })
                }
              }
              .width(48)
              .height(54)

              // 点赞
              Column({ space: 3 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(this.isDigged ? $r('sys.symbol.heart_fill') : $r('sys.symbol.heart'))
                    .fontSize(24)
                    .fontColor([this.isDigged ? Tokens.accent : '#FFFFFF'])
                    .symbolEffect(Motion.replaceEffect(), this.isDigged ? 1 : 0)
                }
                .width(42)
                .height(42)
                .borderRadius(21)
                .backgroundColor(this.hdsOn ? Color.Transparent : '#6610131C')
                .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, false))
                .border(Mat.videoRimBorder(this.hdsOn))
                Text(Format.countOrLabel(this.diggCount, '赞'))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#F2FFFFFF')
                  .contentTransition(Motion.numTransitionIfPos(this.diggCount))
              }
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                this.toggleLike();
              })

              // 评论
              Column({ space: 3 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.message_fill'))
                    .fontSize(22)
                    .fontColor(['#FFFFFF'])
                }
                .width(42)
                .height(42)
                .borderRadius(21)
                .backgroundColor(this.hdsOn ? Color.Transparent : '#6610131C')
                .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, false))
                .border(Mat.videoRimBorder(this.hdsOn))
                Text(Format.countOrLabel(this.commentCount, '评论'))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#F2FFFFFF')
                  .contentTransition(Motion.numTransitionIfPos(this.commentCount))
              }
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                Haptics.tap();
                this.onOpenComments(this.item);
              })

              // 收藏
              Column({ space: 3 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph(this.isCollected ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
                    .fontSize(22)
                    .fontColor([this.isCollected ? Tokens.gold : '#FFFFFF'])
                    .symbolEffect(Motion.replaceEffect(), this.isCollected ? 1 : 0)
                }
                .width(42)
                .height(42)
                .borderRadius(21)
                .backgroundColor(this.hdsOn ? Color.Transparent : '#6610131C')
                .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, false))
                .border(Mat.videoRimBorder(this.hdsOn))
                Text(Format.countOrLabel(this.collectCount, '收藏'))
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#F2FFFFFF')
                  .contentTransition(Motion.numTransitionIfPos(this.collectCount))
              }
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
              .onClick(() => {
                this.toggleCollect();
              })

              // 一键无水印保存（原生 SaveButton 安全控件授权入相册）
              Column({ space: 3 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SaveButton({
                    icon: SaveIconStyle.FULL_FILLED,
                    buttonType: ButtonType.Circle
                  })
                    .width(42)
                    .height(42)
                    .iconSize(19)
                    .iconColor('#FFFFFF')
                    .backgroundColor(this.hdsOn ? '#5910131C' : '#7310131C')
                    .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
                      const allowAlbum: boolean = result === SaveButtonOnClickResult.SUCCESS;
                      void this.saveNoWatermark(allowAlbum);
                    })
                }
                .width(42)
                .height(42)
                .borderRadius(21)
                .border(Mat.videoRimBorder(this.hdsOn))
                Text(this.savingMedia ? '保存中' : '无水印')
                  .fontSize(11)
                  .fontWeight(FontWeight.Medium)
                  .fontColor('#F2FFFFFF')
              }

              // 分享链接 + 清屏纯净按钮
              Row({ space: 6 }) {
                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.arrowshape_turn_up_right'))
                    .fontSize(16)
                    .fontColor(['#FFFFFF'])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor(this.hdsOn ? Color.Transparent : '#6610131C')
                .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, false))
                .border(Mat.videoRimBorder(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  Haptics.success();
                  Format.copyText(this.item.shareUrl);
                  Toast.ok('已复制作品链接');
                })

                Stack({ alignContent: Alignment.Center }) {
                  SymbolGlyph($r('sys.symbol.eye_slash'))
                    .fontSize(15)
                    .fontColor(['#FFFFFF'])
                }
                .width(34)
                .height(34)
                .borderRadius(17)
                .backgroundColor(this.hdsOn ? Color.Transparent : '#6610131C')
                .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, false))
                .border(Mat.videoRimBorder(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
                .onClick(() => {
                  Haptics.soft();
                  this.getUIContext().animateTo(Motion.fadeOpts(), () => {
                    this.cleanMode = true;
                  });
                })
              }
            }
            .alignItems(HorizontalAlign.Center)
          }
          .width('100%')
          .padding({ left: 14, right: 12, bottom: 10 })
          .alignItems(VerticalAlign.Bottom)

          // 底部交互式细进度条（仅视频显示）
          if (!this.item.isPhotoSlide && this.durationMs > 0) {
            Column({ space: 4 }) {
              if (this.draggingSeek) {
                Text(Format.durationMs(this.dragMs) + ' / ' + Format.durationMs(this.durationMs))
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Bold)
                  .fontColor('#FFFFFF')
                  .padding({ left: 10, right: 10, top: 3, bottom: 3 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#9910131C')
              }
              Slider({
                value: this.draggingSeek ? this.dragMs : this.currentMs,
                min: 0,
                max: Math.max(1000, this.durationMs),
                style: SliderStyle.OutSet
              })
                .width('100%')
                .trackThickness(this.draggingSeek ? 5 : 2.5)
                .blockSize({
                  width: this.draggingSeek ? 14 : 7,
                  height: this.draggingSeek ? 14 : 7
                })
                .blockColor('#FFFFFF')
                .trackColor('#40FFFFFF')
                .selectedColor(Tokens.accent)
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
            .padding({ left: 12, right: 12 })
          }

          Row().width('100%').height(this.bottomSafeReserve)
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
        .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(160)))
      } else {
        // 清屏模式右下角退出胶囊
        Column() {
          Blank()
          Row() {
            Blank()
            Row({ space: 5 }) {
              SymbolGlyph($r('sys.symbol.eye'))
                .fontSize(15)
                .fontColor(['#FFFFFF'])
              Text('恢复界面')
                .fontSize(Tokens.fsCaption)
                .fontColor('#FFFFFF')
            }
            .padding({ left: 12, right: 12, top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.hdsOn ? Color.Transparent : '#8010131C')
            .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, true))
            .border(Mat.videoRimBorder(this.hdsOn))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.soft();
              this.getUIContext().animateTo(Motion.fadeOpts(), () => {
                this.cleanMode = false;
              });
            })
          }
          .width('100%')
          .padding({ right: 14, bottom: this.bottomSafeReserve + 14 })
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }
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
