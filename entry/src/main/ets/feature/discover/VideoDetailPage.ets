import { HdsNavDestination } from '@kit.UIDesignKit';
import { EmptyStateView, GlassSymbolButton } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { SafeArea } from '../../common/SafeArea';
import { Tokens } from '../../common/Tokens';
import {
  DouVideoItem,
  MixRouteParam,
  UserProfileRouteParam,
  VideoDetailRouteParam
} from '../../common/Types';
import { DouFeedApi } from '../../core/api/DouFeedApi';
import { VideoFeedDataSource } from '../../core/player/ShortVideoPlayer';
import { CommentSheetContent } from '../feed/CommentSheet';
import { FeedVideoSlide } from '../feed/FeedVideoSlide';

/**
 * 独立竖屏连刷详情页：
 * 支持承接发现瀑布流、搜索结果、作者主页、合集列表、收藏、历史与单条作品 ID 直达播放，
 * 播到末尾自动续载相关推荐视频。
 */
@Component
export struct VideoDetailPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: VideoDetailRouteParam = { items: [], startIndex: 0 };

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private currentIndex: number = 0;
  @State private itemCount: number = 0;
  @State private loading: boolean = false;
  @State private errorMsg: string = '';
  @State private pageVisible: boolean = true;

  @State private commentOpen: boolean = false;
  @State private commentAwemeId: string = '';
  @State private commentCount: number = 0;

  private ds: VideoFeedDataSource = new VideoFeedDataSource();
  private swiperCtrl: SwiperController = new SwiperController();
  private relatedLoadedFor: Set<string> = new Set<string>();

  aboutToAppear(): void {
    SafeArea.syncSystemBar(true, '#050608');
    void SafeArea.setKeepScreenOn(true);
    if (this.param.items !== undefined && this.param.items.length > 0) {
      this.ds.replaceAllWithDiff(this.param.items);
      this.itemCount = this.ds.totalCount();
      const idx: number = Math.max(0, Math.min(this.param.startIndex, this.itemCount - 1));
      this.currentIndex = idx;
    } else if (this.param.awemeId !== undefined && this.param.awemeId !== '') {
      void this.loadSingleById(this.param.awemeId);
    } else {
      this.errorMsg = '未提供有效视频数据';
    }
  }

  aboutToDisappear(): void {
    this.pageVisible = false;
    void SafeArea.setKeepScreenOn(false);
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
  }

  private async loadSingleById(awemeId: string): Promise<void> {
    this.loading = true;
    this.errorMsg = '';
    const detail: DouVideoItem | null = await DouFeedApi.fetchAwemeDetail(awemeId);
    this.loading = false;
    if (detail === null) {
      this.errorMsg = '作品解析失败，可能为私密作品或需登录账号后重试';
      return;
    }
    this.ds.replaceAllWithDiff([detail]);
    this.itemCount = this.ds.totalCount();
    this.currentIndex = 0;
    void this.appendRelated(detail.awemeId);
  }

  private async appendRelated(awemeId: string): Promise<void> {
    if (this.relatedLoadedFor.has(awemeId)) {
      return;
    }
    this.relatedLoadedFor.add(awemeId);
    const more: DouVideoItem[] = await DouFeedApi.fetchRelatedVideos(awemeId);
    if (more.length > 0) {
      this.ds.appendBatch(more);
      this.itemCount = this.ds.totalCount();
    }
  }

  @Builder
  private commentSheetBuilder() {
    CommentSheetContent({
      awemeId: this.commentAwemeId,
      commentCountHint: this.commentCount,
      onClose: () => {
        this.commentOpen = false;
      },
      onOpenUser: (p: UserProfileRouteParam) => {
        this.commentOpen = false;
        this.stack.pushPathByName('user_profile', p);
      },
      onOpenLogin: () => {
        this.commentOpen = false;
        this.stack.pushPathByName('login', new Object());
      },
      onCountUpdated: (c: number) => {
        this.commentCount = c;
      }
    })
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        if (this.loading && this.itemCount === 0) {
          Column({ space: 12 }) {
            LoadingProgress().width(36).height(36).color(Tokens.accent)
            Text('正在解析无水印视频...').fontSize(Tokens.fsFoot).fontColor('#CCFFFFFF')
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#050608')
          .justifyContent(FlexAlign.Center)
        } else if (this.itemCount === 0) {
          Column() {
            EmptyStateView({
              symbol: $r('sys.symbol.play_video'),
              title: '作品无法播放',
              desc: this.errorMsg,
              actionLabel: '返回上一页',
              onAction: () => {
                this.stack.pop();
              }
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#050608')
          .justifyContent(FlexAlign.Center)
        } else {
          Swiper(this.swiperCtrl) {
            LazyForEach(this.ds, (item: DouVideoItem, idx: number) => {
              FeedVideoSlide({
                item: item,
                index: idx,
                activeIndex: this.currentIndex,
                pageActive: this.pageVisible && !this.commentOpen,
                bottomSafeReserve: this.bottomInset + 18,
                onOpenComments: (v: DouVideoItem) => {
                  this.commentAwemeId = v.awemeId;
                  this.commentCount = v.commentCount;
                  this.commentOpen = true;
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
          .index(this.currentIndex)
          .cachedCount(1)
          .loop(false)
          .indicator(false)
          .curve(Motion.springPhysics)
          .onChange((idx: number) => {
            this.currentIndex = idx;
            Haptics.tick();
            if (idx >= this.itemCount - 2 && this.itemCount > 0) {
              const tail: DouVideoItem = this.ds.getData(this.itemCount - 1);
              void this.appendRelated(tail.awemeId);
            }
          })
        }

        // 顶部返回浮层（完全通透无渐变遮罩）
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
          if (this.param.title !== undefined && this.param.title !== '') {
            Text(this.param.title)
              .fontSize(Tokens.fsSub)
              .fontWeight(FontWeight.Medium)
              .fontColor('#E6FFFFFF')
              .padding({ left: 12, right: 12, top: 6, bottom: 6 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(this.hdsOn ? Color.Transparent : '#6610131C')
              .backgroundEffect(Mat.videoGlassEffect(this.hdsOn, false))
              .border(Mat.videoRimBorder(this.hdsOn))
          }
          Blank()
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: this.topInset + 8 })
        .hitTestBehavior(HitTestMode.Transparent)

        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.commentOpen, this.commentSheetBuilder(),
            Mat.sheetOpts(this.hdsOn, '72%', () => {
              this.commentOpen = false;
            }, false, true))
      }
      .width('100%')
      .height('100%')
      .backgroundColor('#050608')
    }
    .hideTitleBar(true)
    .onShown(() => {
      this.pageVisible = true;
      SafeArea.syncSystemBar(true, '#050608');
    })
    .onHidden(() => {
      this.pageVisible = false;
    })
  }
}
