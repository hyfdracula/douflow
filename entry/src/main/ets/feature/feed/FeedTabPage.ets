import { EmptyStateView, GlassSymbolButton } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DouVideoItem, MixRouteParam, SearchRouteParam, UserProfileRouteParam } from '../../common/Types';
import { DouFeedApi, VideoFeedPage } from '../../core/api/DouFeedApi';
import { VideoFeedDataSource } from '../../core/player/ShortVideoPlayer';
import { CommentSheetContent } from './CommentSheet';
import { FeedVideoSlide } from './FeedVideoSlide';

const FEED_CHANNELS: SegmentOption[] = [
  { id: 'rec', label: '推荐' },
  { id: 'curated', label: '精选' },
  { id: 'follow', label: '关注' }
];

/**
 * 沉浸式竖屏刷抖音主页面：
 * - 顶部通透悬浮频道胶囊（无顶部发雾遮罩），支持右 -> 左错峰横扫入场；
 * - 搜索圆钮外层承载横扫位移，内层独立挂载 geometryTransition，杜绝切页坐标卡死；
 * - 独立 0x0 锚点绑定评论 bindSheet，隔离多个浮层互不冲突；
 * - 上下垂直 Swiper + LazyForEach + cachedCount(1) 丝滑连刷并自动续载。
 */
@Component
export struct FeedTabPage {
  @Consume('stack') stack: NavPathStack;
  @Prop isActive: boolean = true;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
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
    } else if (this.channel === 'curated') {
      page = await DouFeedApi.fetchCuratedModuleFeed('3003101', this.refreshSeq);
      this.refreshSeq += 1;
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
          Toast.info('已为你纯净过滤 ' + page.filteredCount + ' 条广告或干扰内容');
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
          LoadingProgress().width(38).height(38).color(Tokens.accent)
          Text('正在接入抖音推荐流...').fontSize(Tokens.fsFoot).fontColor('#B3FFFFFF')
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
              bottomSafeReserve: this.bottomInset + 84,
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

      // 2. 通透悬浮顶栏（零发雾渐变遮罩，右 -> 左错峰横扫）
      Row({ space: 10 }) {
        // 左侧刷新 / 口令直达圆钮（最晚横扫：-210vp, 118ms）
        Row() {
          GlassSymbolButton({
            symbol: $r('sys.symbol.link'),
            label: '口令直达',
            btnSize: 38,
            iconSize: 18,
            darkOverlay: true,
            onTap: () => {
              this.stack.pushPathByName('link_parser', new Object());
            }
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)

        Blank()

        // 中间液态玻璃频道胶囊（中拍横扫：-240vp, 52ms）
        Row() {
          SlidingSegment({
            options: FEED_CHANNELS,
            selected: this.channel,
            compact: true,
            darkOverlay: true,
            onSelect: (id: string) => {
              this.switchChannel(id);
            }
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_INNER_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)

        Blank()

        // 最右侧搜索圆钮（首拍率先横扫：-280vp, 10ms；geometryTransition 严格隔离在内层节点）
        Row() {
          Row() {
            GlassSymbolButton({
              symbol: $r('sys.symbol.magnifyingglass'),
              label: '搜索',
              btnSize: 38,
              iconSize: 18,
              darkOverlay: true,
              onTap: () => {
                const param: SearchRouteParam = { initialKeyword: '' };
                this.stack.pushPathByName('search', param);
              }
            })
          }
          .geometryTransition(Motion.geoId('feed_search_orb'), { follow: false })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_OUTER_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
      }
      .width('100%')
      .padding({ left: 14, right: 14, top: this.topInset + 8, bottom: 6 })
      .alignItems(VerticalAlign.Center)
      .hitTestBehavior(HitTestMode.Transparent)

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
