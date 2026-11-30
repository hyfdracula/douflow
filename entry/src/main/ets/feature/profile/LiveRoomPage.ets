import { HdsNavDestination } from '@kit.UIDesignKit';
import { EmptyStateView, GlassSymbolButton } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SafeArea } from '../../common/SafeArea';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DouLiveRoom, LiveRoomRouteParam, UserProfileRouteParam } from '../../common/Types';
import { DouFeedApi } from '../../core/api/DouFeedApi';
import { computeShortVideoBox, ShortVideoPlayer, VideoRenderBox } from '../../core/player/ShortVideoPlayer';

/**
 * 抖音原生直播间播放器（HLS / FLV 多路自适应硬件解码）。
 */
@Component
export struct LiveRoomPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: LiveRoomRouteParam = { webRid: '' };

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private room: DouLiveRoom | null = null;
  @State private loading: boolean = true;
  @State private errorMsg: string = '';
  @State private stageW: number = 390;
  @State private stageH: number = 844;
  @State private videoW: number = 720;
  @State private videoH: number = 1280;
  @State private muted: boolean = false;

  private player: ShortVideoPlayer | null = null;
  private xCtrl: XComponentController = new XComponentController();
  private surfaceId: string = '';

  aboutToAppear(): void {
    SafeArea.syncSystemBar(true, '#050608');
    void SafeArea.setKeepScreenOn(true);
    this.player = new ShortVideoPlayer({
      onStateChange: (_st: string) => {},
      onTimeUpdate: (_ms: number) => {},
      onDuration: (_d: number) => {},
      onBuffering: (buf: boolean) => {
        this.loading = buf;
      },
      onVideoSize: (w: number, h: number) => {
        this.videoW = w;
        this.videoH = h;
      },
      onCompleted: () => {},
      onError: (msg: string) => {
        this.errorMsg = msg;
      }
    });
    void this.loadRoom();
  }

  aboutToDisappear(): void {
    void SafeArea.setKeepScreenOn(false);
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    if (this.player !== null) {
      void this.player.release();
      this.player = null;
    }
  }

  private async loadRoom(): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    const r: DouLiveRoom | null = await DouFeedApi.fetchLiveRoom(this.param.webRid);
    if (r === null) {
      this.loading = false;
      this.errorMsg = '未能获取直播间信息，请确认房间号是否正确';
      return;
    }
    this.room = r;
    if (r.status !== 2) {
      this.loading = false;
      this.errorMsg = '主播当前未开播';
      return;
    }
    const candidates: string[] = [];
    for (let i: number = 0; i < r.hlsUrls.length; i++) {
      candidates.push(r.hlsUrls[i]);
    }
    for (let i: number = 0; i < r.flvUrls.length; i++) {
      candidates.push(r.flvUrls[i]);
    }
    if (candidates.length === 0) {
      this.loading = false;
      this.errorMsg = '未提取到可用直播流地址';
      return;
    }
    if (this.player !== null && this.surfaceId !== '') {
      this.player.setSurfaceId(this.surfaceId);
      void this.player.loadCandidates(candidates, true, r.title, r.ownerName, r.cover);
    }
  }

  private renderBox(): VideoRenderBox {
    return computeShortVideoBox(this.stageW, this.stageH, this.videoW, this.videoH, true);
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Center }) {
        XComponent({
          id: 'df_live_' + this.param.webRid,
          type: XComponentType.SURFACE,
          controller: this.xCtrl
        })
          .width(this.renderBox().w)
          .height(this.renderBox().h)
          .onLoad(() => {
            this.surfaceId = this.xCtrl.getXComponentSurfaceId();
            if (this.player !== null && this.room !== null && this.room.status === 2) {
              this.player.setSurfaceId(this.surfaceId);
              const list: string[] = this.room.hlsUrls.length > 0 ? this.room.hlsUrls : this.room.flvUrls;
              void this.player.loadCandidates(list, true, this.room.title, this.room.ownerName, this.room.cover);
            }
          })

        if (this.loading && this.errorMsg === '') {
          LoadingProgress().width(36).height(36).color(Tokens.accent)
        }

        if (this.errorMsg !== '') {
          EmptyStateView({
            symbol: $r('sys.symbol.video_fill'),
            title: this.room !== null ? this.room.title : '直播间',
            desc: this.errorMsg,
            actionLabel: '重新拉流',
            onAction: () => {
              void this.loadRoom();
            }
          })
        }

        // 顶部主播信息胶囊与控制钮
        Column() {
          Row({ space: 10 }) {
            GlassSymbolButton({
              symbol: $r('sys.symbol.chevron_left'),
              label: '返回',
              btnSize: 38,
              iconSize: 20,
              darkOverlay: true,
              onTap: () => {
                this.stack.pop();
              }
            })

            if (this.room !== null) {
              Row({ space: 8 }) {
                Image(this.room.ownerAvatar)
                  .width(32)
                  .height(32)
                  .borderRadius(16)
                  .objectFit(ImageFit.Cover)
                Column({ space: 1 }) {
                  Text(this.room.ownerName)
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                    .maxLines(1)
                  Text(Format.count(this.room.viewerCount) + ' 在线')
                    .fontSize(10.5)
                    .fontColor('#CCFFFFFF')
                }
                .alignItems(HorizontalAlign.Start)
              }
              .padding({ left: 6, right: 12, top: 4, bottom: 4 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.hdsOn ? Color.Transparent : '#8010131C')
              .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, true))
              .border(Mat.videoRimBorder(this.hdsOn))
              .onClick(() => {
                if (this.room !== null && this.room.ownerSecUid !== '') {
                  Haptics.tap();
                  const up: UserProfileRouteParam = {
                    secUid: this.room.ownerSecUid,
                    nickname: this.room.ownerName,
                    avatar: this.room.ownerAvatar
                  };
                  this.stack.pushPathByName('user_profile', up);
                }
              })
            }

            Blank()

            GlassSymbolButton({
              symbol: this.muted ? $r('sys.symbol.speaker_slash') : $r('sys.symbol.speaker_wave_2'),
              label: '静音切换',
              btnSize: 38,
              iconSize: 18,
              darkOverlay: true,
              onTap: () => {
                this.muted = !this.muted;
                if (this.player !== null) {
                  this.player.setMuted(this.muted);
                }
                Toast.info(this.muted ? '已静音' : '已开启声音');
              }
            })
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: this.topInset + 8 })

          Blank()
        }
        .width('100%')
        .height('100%')
        .hitTestBehavior(HitTestMode.Transparent)
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#050608')
      .onAreaChange((_o: Area, n: Area) => {
        const w: number = Number(n.width);
        const h: number = Number(n.height);
        if (w > 10 && h > 10) {
          this.stageW = w;
          this.stageH = h;
        }
      })
    }
    .hideTitleBar(true)
  }
}
