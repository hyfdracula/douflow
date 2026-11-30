import { EmptyStateView } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DouVideoItem, MixRouteParam, SearchRouteParam, UserProfileRouteParam } from '../../common/Types';
import { DouFeedApi, VideoFeedPage } from '../../core/api/DouFeedApi';
import { VideoFeedDataSource } from '../../core/player/ShortVideoPlayer';
import { CommentSheetContent } from './CommentSheet';
import { FeedVideoSlide } from './FeedVideoSlide';

interface TopChannelItem {
  id: string;
  label: string;
}

const FEED_CHANNELS: TopChannelItem[] = [
  { id: 'rec', label: '推荐' },
  { id: 'follow', label: '关注' }
];

/**
 * 极简沉浸式竖屏刷视频主页：
 * - 顶栏紧贴屏幕最上缘，零气泡零实时模糊过绘，仅保留清爽无遮挡「推荐 | 关注」文字切换与左右贴边小图标；
 * - 搜索图标外层承载右 -> 左横扫位移，内层独立挂载 geometryTransition；
 * - 独立 0x0 锚点绑定评论 bindSheet；
 * - 进入清屏模式自动隐藏顶栏，实现 100% 无遮挡观影。
 */
@Component
export struct FeedTabPage {
  @Consume('stack') stack: NavPathStack;
  @Prop isActive: boolean = true;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('videoCleanMode') videoCleanMode: boolean = false;
  @StorageLink('tabReselectTick') @Watch('onTabReselect') tabReselectTick: string = '';

  @State private channel: string = 'rec';
  @State private currentIndex: number = 0;
  @State private itemCount: number = 0;
  @State private loading: boolean = false;
  @State private loadingMore: boolean = false;
  @State private errorMsg: string = '';
  @State private hdrEntered: boolean = true;

  @State private commentSheetOpen: boolean = false;
  @State private commentTargetId: string = '';
  @State private commentTargetCount: number = 0;

  private dataSource: VideoFeedDataSource = new VideoFeedDataSource();
  private swiperCtrl: SwiperController = new SwiperController();
  private refreshSeq: number = 1;
  private followCursor: string = '0';
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    }
    void this.loadFeed(true);
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private onTabReselect(): void {
    if (this.tabReselectTick.startsWith('0|')) {
      void this.loadFeed(true);
    }
  }

  private async loadFeed(reset: boolean): Promise<void> {
    if (reset) {
      if (this.loading) {
        return;
      }
      this.loading = true;
      this.errorMsg = '';
    } else {
      if (this.loadingMore || this.loading) {
        return;
      }
      this.loadingMore = true;
    }

    let page: VideoFeedPage;
    if (this.channel === 'follow') {
      page = await DouFeedApi.fetchFollowFeed(reset ? '0' : this.followCursor);
      if (page.cursor !== '') {
        this.followCursor = page.cursor;
      }
    } else {
      page = await DouFeedApi.fetchRecommendFeed(this.refreshSeq, '');
      this.refreshSeq += 1;
    }

    this.loading = false;
    this.loadingMore = false;

    if (reset) {
      if (page.items.length > 0) {
        this.dataSource.replaceAllWithDiff(page.items);
        this.itemCount = this.dataSource.totalCount();
        this.currentIndex = 0;
        this.swiperCtrl.changeIndex(0, false);
        if (page.filteredCount > 0) {
          Toast.info('已自动过滤 ' + page.filteredCount + ' 条广告或直播插卡');
        }
      } else {
        this.dataSource.replaceAllWithDiff([]);
        this.itemCount = 0;
        this.errorMsg = page.errorMsg !== '' ? page.errorMsg : '暂时没有获取到内容';
      }
    } else if (page.items.length > 0) {
      this.dataSource.appendBatch(page.items);
      this.itemCount = this.dataSource.totalCount();
    }
  }

  private switchChannel(next: string): void {
    if (this.channel === next) {
      return;
    }
    Haptics.tap();
    this.channel = next;
    this.followCursor = '0';
    this.refreshSeq = 1;
    void this.loadFeed(true);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  @Builder
  private commentSheetBuilder() {
    CommentSheetContent({
      awemeId: this.commentTargetId,
      commentCountHint: this.commentTargetCount,
      onClose: () => {
        this.commentSheetOpen = false;
      },
      onOpenUser: (p: UserProfileRouteParam) => {
        this.commentSheetOpen = false;
        this.stack.pushPathByName('user_profile', p);
      },
      onOpenLogin: () => {
        this.commentSheetOpen = false;
        this.stack.pushPathByName('login', new Object());
      },
      onCountUpdated: (cnt: number) => {
        this.commentTargetCount = cnt;
      }
    })
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      // 1. 全屏竖滑短视频主体
      if (this.loading && this.itemCount === 0) {
        Column({ space: 12 }) {
          LoadingProgress().width(34).height(34).color(Tokens.accent)
          Text('正在接入推荐流...').fontSize(Tokens.fsFoot).fontColor('#B3FFFFFF')
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#050608')
        .justifyContent(FlexAlign.Center)
      } else if (this.itemCount === 0) {
        Column() {
          EmptyStateView({
            symbol: this.channel === 'follow' ? $r('sys.symbol.person_2') : $r('sys.symbol.play_video'),
            title: this.channel === 'follow' ? '登录后同步关注列表' : '推荐流暂未就绪',
            desc: this.errorMsg !== '' ? this.errorMsg : '点击下方按钮重试加载',
            actionLabel: this.channel === 'follow' ? '立即登录' : '重新加载',
            onAction: () => {
              if (this.channel === 'follow') {
                this.stack.pushPathByName('login', new Object());
              } else {
                void this.loadFeed(true);
              }
            }
          })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#050608')
        .justifyContent(FlexAlign.Center)
      } else {
        Swiper(this.swiperCtrl) {
          LazyForEach(this.dataSource, (item: DouVideoItem, idx: number) => {
            FeedVideoSlide({
              item: item,
              index: idx,
              activeIndex: this.currentIndex,
              pageActive: this.isActive && !this.commentSheetOpen,
              bottomSafeReserve: this.bottomInset + 46,
              onOpenComments: (v: DouVideoItem) => {
                this.commentTargetId = v.awemeId;
                this.commentTargetCount = v.commentCount;
                this.commentSheetOpen = true;
              },
              onOpenUser: (p: UserProfileRouteParam) => {
                this.stack.pushPathByName('user_profile', p);
              },
              onOpenMix: (p: MixRouteParam) => {
                this.stack.pushPathByName('mix_detail', p);
              },
              onAutoNext: () => {
                if (this.currentIndex + 1 < this.itemCount) {
                  this.swiperCtrl.showNext();
                }
              }
            })
          }, (item: DouVideoItem) => item.awemeId)
        }
        .width('100%')
        .height('100%')
        .vertical(true)
        .cachedCount(1)
        .loop(false)
        .indicator(false)
        .curve(Motion.springPhysics)
        .onChange((idx: number) => {
          this.currentIndex = idx;
          Haptics.tick();
          if (idx >= this.itemCount - 3 && !this.loadingMore) {
            void this.loadFeed(false);
          }
        })
      }

      // 2. 极简贴顶透明顶栏（零气泡、零发雾遮罩、零实时视频模糊；清屏观看时隐藏）
      if (!this.videoCleanMode) {
        Row() {
          // 左上角贴边：口令直达
          Stack({ alignContent: Alignment.Center }) {
            SymbolGlyph($r('sys.symbol.link'))
              .fontSize(20)
              .fontColor(['#F2FFFFFF'])
              .shadow({ radius: 6, color: '#99000000', offsetY: 1 })
          }
          .width(38)
          .height(38)
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
          .accessibilityText('口令直达')
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)
          .onClick(() => {
            Haptics.tap();
            this.stack.pushPathByName('link_parser', new Object());
          })

          Blank()

          // 中间清爽无框文字频道：推荐 | 关注
          Row({ space: 22 }) {
            ForEach(FEED_CHANNELS, (ch: TopChannelItem) => {
              Column({ space: 3 }) {
                Text(ch.label)
                  .fontSize(this.channel === ch.id ? 16.5 : 15.5)
                  .fontWeight(this.channel === ch.id ? FontWeight.Bold : FontWeight.Medium)
                  .fontColor(this.channel === ch.id ? '#FFFFFF' : '#A6FFFFFF')
                  .textShadow({ radius: 6, color: '#99000000', offsetY: 1 })
                  .animation(Motion.fadeOpts(140))

                Row()
                  .width(this.channel === ch.id ? 18 : 0)
                  .height(2.5)
                  .borderRadius(2)
                  .backgroundColor('#FFFFFF')
                  .animation(Motion.flagshipSnappy())
              }
              .alignItems(HorizontalAlign.Center)
              .padding({ left: 4, right: 4, top: 4, bottom: 2 })
              .onClick(() => {
                this.switchChannel(ch.id);
              })
            }, (ch: TopChannelItem) => ch.id)
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_INNER_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)

          Blank()

          // 右上角贴边：搜索（geometryTransition 独立隔离在内层节点）
          Row() {
            Stack({ alignContent: Alignment.Center }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(21)
                .fontColor(['#F2FFFFFF'])
                .shadow({ radius: 6, color: '#99000000', offsetY: 1 })
            }
            .width(38)
            .height(38)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
            .accessibilityText('搜索')
            .geometryTransition(Motion.geoId('feed_search_orb'), { follow: false })
            .onClick(() => {
              Haptics.tap();
              const param: SearchRouteParam = { initialKeyword: '' };
              this.stack.pushPathByName('search', param);
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_OUTER_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
        }
        .width('100%')
        .padding({ left: 10, right: 10, top: this.topInset + 2, bottom: 4 })
        .alignItems(VerticalAlign.Center)
        .hitTestBehavior(HitTestMode.Transparent)
        .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(140)))
      }

      // 3. 独立 0x0 锚点绑定评论抽屉 bindSheet
      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.commentSheetOpen, this.commentSheetBuilder(),
          Mat.sheetOpts(this.hdsOn, '72%', () => {
            this.commentSheetOpen = false;
          }, false, true))
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#050608')
  }
}
