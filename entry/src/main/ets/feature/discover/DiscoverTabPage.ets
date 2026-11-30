import { resolveGridColumns } from '../../common/Adaptive';
import { EmptyStateView, GlassSymbolButton } from '../../common/Chrome';
import { Format, ParsedDouyinLink } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  DouHotWordItem,
  DouVideoItem,
  LiveRoomRouteParam,
  SearchRouteParam,
  UserProfileRouteParam,
  VideoDetailRouteParam
} from '../../common/Types';
import { DouFeedApi, VideoFeedPage } from '../../core/api/DouFeedApi';
import { DouInteractApi } from '../../core/api/DouInteractApi';
import { DouHttp } from '../../core/net/DouHttp';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';

const TOP_MODES: SegmentOption[] = [
  { id: 'curated', label: '精选' },
  { id: 'hot', label: '热榜' }
];

const CURATED_CATS: SegmentOption[] = [
  { id: '3003101', label: '综合精选' },
  { id: '300205', label: '知识科普' },
  { id: '300209', label: '科技数码' },
  { id: '300204', label: '美食旅行' },
  { id: '300206', label: '影视音乐' }
];

const HOT_BOARDS: SegmentOption[] = [
  { id: 'hot', label: '综合热榜' },
  { id: 'entertainment', label: '娱乐榜' },
  { id: 'society', label: '社会榜' },
  { id: 'challenge', label: '挑战榜' }
];

/**
 * 发现与精选瀑布流页：
 * - 接入 BloomWaveTracker 真实空间距离瀑布绽放（中心轴等比缩放 0.04->1.0，零纵向 translateY，前 18 项封顶）；
 * - 顶栏右 -> 左错峰横扫 + 1/2/3 列切换按钮 180° 欠阻尼弹簧旋正；
 * - 剪贴板抖音口令/短链浮卡支持 PanGesture 跟手右滑清除（springFollow 回弹/滑出）。
 */
@Component
export struct DiscoverTabPage {
  @Consume('stack') stack: NavPathStack;
  @Prop isActive: boolean = false;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('gridCols') gridCols: number = 2;
  @StorageLink('appForegroundTick') @Watch('checkClipboard') appForegroundTick: number = 0;
  @StorageLink('tabReselectTick') @Watch('onTabReselect') tabReselectTick: string = '';

  @State private mode: string = 'curated';
  @State private catId: string = '3003101';
  @State private hotBoard: string = 'hot';
  @State private videos: DouVideoItem[] = [];
  @State private hotList: DouHotWordItem[] = [];
  @State private loading: boolean = false;
  @State private scrolled: boolean = false;
  @State private hdrEntered: boolean = true;
  @State private cardsEntered: boolean = true;
  @State private colSpinAngle: number = 0;

  // 剪贴板口令跟手右滑浮卡
  @State private clipLink: ParsedDouyinLink = { kind: 'none', value: '', rawUrl: '' };
  @State private clipCardX: number = 0;
  @State private clipDismissedRaw: string = '';

  private bloom: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private refreshSeq: number = 1;
  private sweepTimer: number = -1;
  private bloomTimer: number = -1;

  aboutToAppear(): void {
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    }
    this.checkClipboard();
    void this.loadCurated(true);
    void this.loadHotBoard();
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
    if (this.bloomTimer >= 0) {
      clearTimeout(this.bloomTimer);
      this.bloomTimer = -1;
    }
  }

  private onTabReselect(): void {
    if (this.tabReselectTick.startsWith('1|')) {
      this.scroller.scrollTo({ xOffset: 0, yOffset: 0, animation: { curve: Motion.unifiedElasticScroll } });
      if (this.mode === 'curated') {
        void this.loadCurated(true);
      } else {
        void this.loadHotBoard();
      }
    }
  }

  private checkClipboard(): void {
    if (!PrefsStore.settings().clipboardAutoDetect) {
      return;
    }
    const text: string = Format.readClipboardText();
    const parsed: ParsedDouyinLink = Format.parseDouyinInput(text);
    if (parsed.kind !== 'none' && parsed.rawUrl !== this.clipDismissedRaw) {
      this.clipLink = parsed;
      this.clipCardX = 0;
    }
  }

  private async openClipLink(): Promise<void> {
    const target: ParsedDouyinLink = this.clipLink;
    if (target.kind === 'none') {
      return;
    }
    Haptics.confirm();
    this.clipDismissedRaw = target.rawUrl;
    this.clipLink = { kind: 'none', value: '', rawUrl: '' };
    if (target.kind === 'live') {
      const lp: LiveRoomRouteParam = { webRid: target.value };
      this.stack.pushPathByName('live_room', lp);
      return;
    }
    if (target.kind === 'user') {
      const up: UserProfileRouteParam = { secUid: target.value };
      this.stack.pushPathByName('user_profile', up);
      return;
    }
    let awemeId: string = target.kind === 'aweme' ? target.value : '';
    if (target.kind === 'short') {
      Toast.info('正在解析抖音短链...');
      const resolved: string = await DouHttp.resolveShortUrl(target.value);
      const again: ParsedDouyinLink = Format.parseDouyinInput(resolved);
      if (again.kind === 'live') {
        const lp: LiveRoomRouteParam = { webRid: again.value };
        this.stack.pushPathByName('live_room', lp);
        return;
      }
      if (again.kind === 'aweme') {
        awemeId = again.value;
      }
    }
    if (awemeId !== '') {
      const param: VideoDetailRouteParam = { items: [], startIndex: 0, awemeId: awemeId, title: '链接直达' };
      this.stack.pushPathByName('video_detail', param);
    } else {
      Toast.err('未能提取作品编号，可在搜索页手动粘贴重试');
    }
  }

  private triggerBloom(): void {
    if (!Motion.isFlagship(this.motionMode) || Motion.isEnterSuppressed()) {
      this.cardsEntered = true;
      return;
    }
    this.bloom.reset();
    this.cardsEntered = false;
    if (this.bloomTimer >= 0) {
      clearTimeout(this.bloomTimer);
    }
    this.bloomTimer = setTimeout(() => {
      this.bloomTimer = -1;
      this.cardsEntered = true;
    }, 38);
  }

  private async loadCurated(reset: boolean): Promise<void> {
    if (this.loading) {
      return;
    }
    this.loading = true;
    let page: VideoFeedPage;
    if (this.catId === '3003101') {
      page = await DouFeedApi.fetchCuratedModuleFeed('3003101', this.refreshSeq);
    } else {
      page = await DouFeedApi.fetchRecommendFeed(this.refreshSeq, this.catId);
    }
    this.refreshSeq += 1;
    this.loading = false;
    if (reset) {
      this.videos = page.items;
      this.triggerBloom();
    } else if (page.items.length > 0) {
      const seen: Set<string> = new Set<string>();
      const merged: DouVideoItem[] = [];
      for (let i: number = 0; i < this.videos.length; i++) {
        seen.add(this.videos[i].awemeId);
        merged.push(this.videos[i]);
      }
      for (let i: number = 0; i < page.items.length; i++) {
        if (!seen.has(page.items[i].awemeId)) {
          merged.push(page.items[i]);
        }
      }
      this.videos = merged;
    }
  }

  private async loadHotBoard(): Promise<void> {
    this.loading = true;
    const list: DouHotWordItem[] = await DouInteractApi.fetchHotBoard(this.hotBoard);
    this.loading = false;
    this.hotList = list;
    if (this.mode === 'hot') {
      this.triggerBloom();
    }
  }

  private cycleColumns(): void {
    const nextCols: number = this.gridCols === 2 ? 3 : (this.gridCols === 3 ? 1 : 2);
    this.colSpinAngle += 180;
    const cfg: AppSettings = PrefsStore.settings();
    cfg.gridCols = nextCols;
    PrefsStore.saveSettings(cfg);
    Toast.info('已切换为 ' + nextCols + ' 列卡片布局');
  }

  private actualColumns(): number {
    return resolveGridColumns(this.winWidthVp, this.gridCols);
  }

  private colTemplate(): string {
    const c: number = this.actualColumns();
    const parts: string[] = [];
    for (let i: number = 0; i < c; i++) {
      parts.push('1fr');
    }
    return parts.join(' ');
  }

  private cardDist(key: string, idx: number): number {
    if (idx >= Motion.BLOOM_MAX_ITEMS) {
      return -1;
    }
    return this.bloom.distanceOf(key, idx * 82);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  @Builder
  private VideoGridCard(item: DouVideoItem, idx: number) {
    Column() {
      Stack({ alignContent: Alignment.BottomStart }) {
        Image(item.cover)
          .width('100%')
          .aspectRatio(this.actualColumns() === 1 ? 1.55 : 0.78)
          .objectFit(ImageFit.Cover)
          .backgroundColor(Tokens.surface2)

        Row({ space: 6 }) {
          if (item.isPhotoSlide) {
            Text('图文')
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#9906B6D4')
          } else if (item.durationMs > 0) {
            Text(Format.durationMs(item.durationMs))
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .borderRadius(Tokens.rPill)
              .backgroundColor('#80000000')
          }

          Blank()

          Row({ space: 3 }) {
            SymbolGlyph($r('sys.symbol.heart_fill'))
              .fontSize(11)
              .fontColor(['#FFFFFF'])
            Text(Format.count(item.diggCount))
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor('#FFFFFF')
          }
          .padding({ left: 6, right: 7, top: 2, bottom: 2 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#73000000')
        }
        .width('100%')
        .padding({ left: 8, right: 8, bottom: 8 })
      }
      .width('100%')
      .clip(true)

      Column({ space: 6 }) {
        Text(item.desc !== '' ? item.desc : (item.author.nickname + '的作品'))
          .fontSize(this.actualColumns() === 3 ? Tokens.fsCaption : Tokens.fsFoot)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
          .maxLines(2)
          .lineHeight(18)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row({ space: 6 }) {
          Image(item.author.avatar)
            .width(18)
            .height(18)
            .borderRadius(9)
            .objectFit(ImageFit.Cover)
            .backgroundColor(Tokens.surface2)
          Text(item.author.nickname)
            .fontSize(11)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 10, right: 10, top: 9, bottom: 10 })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .borderRadius(Tokens.rCard)
    .clip(true)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
    .shadow(Mat.cardShadow(this.hdsOn))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onAreaChange((_o: Area, n: Area) => {
      if (idx < Motion.BLOOM_MAX_ITEMS) {
        this.bloom.record('v_' + item.awemeId, n);
      }
    })
    .opacity(this.cardDist('v_' + item.awemeId, idx) >= 0 && Motion.isFlagship(this.motionMode)
      ? (this.cardsEntered ? 1 : 0) : 1)
    .animation(this.cardsEntered
      ? Motion.bloomOpacityAnimByDist(this.cardDist('v_' + item.awemeId, idx), this.motionMode, Motion.BASE_DELAY_PRIMARY)
      : null)
    .scale({
      x: this.cardDist('v_' + item.awemeId, idx) >= 0 && Motion.isFlagship(this.motionMode) && !this.cardsEntered
        ? Motion.CARD_AXIS_SCALE_START : 1,
      y: this.cardDist('v_' + item.awemeId, idx) >= 0 && Motion.isFlagship(this.motionMode) && !this.cardsEntered
        ? Motion.CARD_AXIS_SCALE_START : 1
    })
    .animation(this.cardsEntered
      ? Motion.bloomTransformAnimByDist(this.cardDist('v_' + item.awemeId, idx), this.motionMode, Motion.BASE_DELAY_PRIMARY)
      : null)
    .onClick(() => {
      Haptics.tap();
      const param: VideoDetailRouteParam = {
        items: this.videos,
        startIndex: idx,
        title: '精选视频'
      };
      this.stack.pushPathByName('video_detail', param);
    })
  }

  @Builder
  private HotWordRow(item: DouHotWordItem, idx: number) {
    Row({ space: 12 }) {
      if (item.hotValue <= 0 && idx === 0) {
        Text('置顶')
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.accent)
          .padding({ left: 6, right: 6, top: 3, bottom: 3 })
          .borderRadius(6)
          .backgroundColor(Tokens.accentSoft)
      } else {
        Text(String(item.position > 0 ? item.position : idx + 1))
          .fontSize(idx < 4 ? 16 : 14)
          .fontWeight(FontWeight.Bold)
          .fontColor(item.position === 1 ? '#FE2C55' : (item.position === 2 ? '#F59E0B' : (item.position === 3 ? '#FB7185' : Tokens.dim2)))
          .width(26)
          .textAlign(TextAlign.Center)
      }

      Column({ space: 3 }) {
        Text(item.word)
          .fontSize(Tokens.fsBody)
          .fontWeight(idx < 4 ? FontWeight.Bold : FontWeight.Medium)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(item.hotValue > 0
          ? ('热度 ' + Format.count(item.hotValue) + (item.videoCount > 0 ? ' · ' + item.videoCount + ' 个视频' : ''))
          : '官方置顶热点 · 点击查看相关视频')
          .fontSize(11.5)
          .fontColor(Tokens.dim2)
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      if (item.label === 3) {
        Text('热')
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
          .backgroundColor('#FE2C55')
      } else if (item.label === 1) {
        Text('新')
          .fontSize(10.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
          .borderRadius(6)
          .backgroundColor('#06B6D4')
      }

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(13)
        .fontColor([Tokens.dim2])
    }
    .width('100%')
    .padding({ left: 12, right: 12, top: 11, bottom: 11 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
    .shadow(Mat.cardShadow(this.hdsOn))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onAreaChange((_o: Area, n: Area) => {
      if (idx < Motion.BLOOM_MAX_ITEMS) {
        this.bloom.record('h_' + item.word, n);
      }
    })
    .opacity(this.cardDist('h_' + item.word, idx) >= 0 && Motion.isFlagship(this.motionMode)
      ? (this.cardsEntered ? 1 : 0) : 1)
    .animation(this.cardsEntered
      ? Motion.bloomOpacityAnimByDist(this.cardDist('h_' + item.word, idx), this.motionMode, Motion.BASE_DELAY_PRIMARY)
      : null)
    .scale({
      x: this.cardDist('h_' + item.word, idx) >= 0 && Motion.isFlagship(this.motionMode) && !this.cardsEntered
        ? Motion.CARD_AXIS_SCALE_START : 1,
      y: this.cardDist('h_' + item.word, idx) >= 0 && Motion.isFlagship(this.motionMode) && !this.cardsEntered
        ? Motion.CARD_AXIS_SCALE_START : 1
    })
    .animation(this.cardsEntered
      ? Motion.bloomTransformAnimByDist(this.cardDist('h_' + item.word, idx), this.motionMode, Motion.BASE_DELAY_PRIMARY)
      : null)
    .onClick(() => {
      Haptics.tap();
      const param: SearchRouteParam = { initialKeyword: item.word };
      this.stack.pushPathByName('search', param);
    })
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Scroll(this.scroller) {
        Column({ space: 10 }) {
          Row().width('100%').height(this.topInset + 58)

          // 剪贴板抖音口令识别浮卡（支持 PanGesture 跟手右滑清除）
          if (this.clipLink.kind !== 'none') {
            Row({ space: 10 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.link'))
                  .fontSize(18)
                  .fontColor([Tokens.accent])
              }
              .width(36)
              .height(36)
              .borderRadius(18)
              .backgroundColor(Tokens.accentSoft)

              Column({ space: 2 }) {
                Text('检测到剪贴板抖音链接（右滑忽略）')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                Text(this.clipLink.rawUrl)
                  .fontSize(11.5)
                  .fontColor(Tokens.dim)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Text('直达')
                .fontSize(Tokens.fsCaption)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
            }
            .width('100%')
            .padding({ left: 12, right: 12, top: 10, bottom: 10 })
            .borderRadius(Tokens.rCard)
            .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.surface)
            .backgroundEffect(Mat.glassEffect(this.hdsOn, true))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))
            .translate({ x: this.clipCardX })
            .opacity(Math.max(0.15, 1 - Math.abs(this.clipCardX) / 220))
            .transition(Motion.panelTransition(this.motionMode))
            .onClick(() => {
              void this.openClipLink();
            })
            .gesture(
              PanGesture({ direction: PanDirection.Horizontal })
                .onActionUpdate((e: GestureEvent) => {
                  if (e.offsetX > 0) {
                    this.clipCardX = e.offsetX;
                  }
                })
                .onActionEnd(() => {
                  if (this.clipCardX > 100) {
                    Haptics.soft();
                    this.getUIContext().animateTo(Motion.flagshipFollow(), () => {
                      this.clipCardX = 340;
                    });
                    setTimeout(() => {
                      this.clipDismissedRaw = this.clipLink.rawUrl;
                      this.clipLink = { kind: 'none', value: '', rawUrl: '' };
                      this.clipCardX = 0;
                    }, 180);
                  } else {
                    this.getUIContext().animateTo(Motion.flagshipFollow(), () => {
                      this.clipCardX = 0;
                    });
                  }
                })
            )
          }

          if (this.mode === 'curated') {
            // 分类横滑胶囊
            Scroll() {
              Row({ space: 8 }) {
                ForEach(CURATED_CATS, (c: SegmentOption) => {
                  Text(c.label)
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(this.catId === c.id ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.catId === c.id ? Tokens.accentInk : Tokens.dim)
                    .padding({ left: 13, right: 13, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.catId === c.id ? Tokens.accent : Tokens.surface)
                    .border({ width: 0.5, color: this.catId === c.id ? Tokens.accent : Tokens.line })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      if (this.catId === c.id) {
                        return;
                      }
                      Haptics.tick();
                      this.catId = c.id;
                      this.refreshSeq = 1;
                      void this.loadCurated(true);
                    })
                }, (c: SegmentOption) => c.id)
              }
              .padding({ left: 2, right: 2 })
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')

            if (this.loading && this.videos.length === 0) {
              Column({ space: 10 }) {
                LoadingProgress().width(32).height(32).color(Tokens.accent)
                Text('正在加载精选内容...').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ top: 72, bottom: 72 })
            } else if (this.videos.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.play_video'),
                title: '精选内容为空',
                desc: '点击刷新拉取最新抖音精选视频',
                actionLabel: '刷新',
                onAction: () => {
                  void this.loadCurated(true);
                }
              })
            } else {
              Grid() {
                ForEach(this.videos, (item: DouVideoItem, idx: number) => {
                  GridItem() {
                    this.VideoGridCard(item, idx)
                  }
                }, (item: DouVideoItem) => item.awemeId)
              }
              .columnsTemplate(this.colTemplate())
              .columnsGap(9)
              .rowsGap(9)
              .width('100%')

              Row() {
                Text(this.loading ? '正在加载更多...' : '加载更多精选')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 20, right: 20, top: 9, bottom: 9 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.tap();
                    void this.loadCurated(false);
                  })
              }
              .width('100%')
              .justifyContent(FlexAlign.Center)
              .padding({ top: 8, bottom: 8 })
            }
          } else {
            // 抖音热榜 4 榜切换
            Scroll() {
              Row({ space: 8 }) {
                ForEach(HOT_BOARDS, (b: SegmentOption) => {
                  Text(b.label)
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(this.hotBoard === b.id ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.hotBoard === b.id ? Tokens.accentInk : Tokens.dim)
                    .padding({ left: 13, right: 13, top: 6, bottom: 6 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(this.hotBoard === b.id ? Tokens.accent : Tokens.surface)
                    .border({ width: 0.5, color: this.hotBoard === b.id ? Tokens.accent : Tokens.line })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      if (this.hotBoard === b.id) {
                        return;
                      }
                      Haptics.tick();
                      this.hotBoard = b.id;
                      void this.loadHotBoard();
                    })
                }, (b: SegmentOption) => b.id)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .width('100%')

            if (this.hotList.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.flame_fill'),
                title: '热榜加载中',
                desc: '实时同步抖音官方热搜榜单',
                actionLabel: '刷新热榜',
                onAction: () => {
                  void this.loadHotBoard();
                }
              })
            } else {
              Column({ space: 9 }) {
                ForEach(this.hotList, (item: DouHotWordItem, idx: number) => {
                  this.HotWordRow(item, idx)
                }, (item: DouHotWordItem) => item.position + '_' + item.word)
              }
              .width('100%')
            }
          }

          Row().width('100%').height(this.bottomInset + Tokens.dockReserve)
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad })
      }
      .width('100%')
      .height('100%')
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .onDidScroll(() => {
        const y: number = this.scroller.currentOffset().yOffset;
        const nextScrolled: boolean = y > 10;
        if (nextScrolled !== this.scrolled) {
          this.scrolled = nextScrolled;
        }
      })

      // 顶部通透吸顶栏（右 -> 左错峰横扫，滚下自动高密度磨砂，停顶完全通透）
      Row({ space: 10 }) {
        Row() {
          SlidingSegment({
            options: TOP_MODES,
            selected: this.mode,
            compact: true,
            onSelect: (id: string) => {
              this.mode = id;
              this.triggerBloom();
            }
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)

        Blank()

        if (this.mode === 'curated') {
          Row() {
            GlassSymbolButton({
              symbol: this.gridCols === 1 ? $r('sys.symbol.list_bullet')
                : (this.gridCols === 3 ? $r('sys.symbol.dot_grid_2x2') : $r('sys.symbol.square_grid_2x2')),
              label: '切换列数',
              btnSize: 38,
              iconSize: 18,
              spinAngle: this.colSpinAngle,
              onTap: () => {
                this.cycleColumns();
              }
            })
          }
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_INNER_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)
        }

        Row() {
          GlassSymbolButton({
            symbol: $r('sys.symbol.arrow_clockwise'),
            label: '刷新',
            btnSize: 38,
            iconSize: 18,
            onTap: () => {
              if (this.mode === 'curated') {
                void this.loadCurated(true);
              } else {
                void this.loadHotBoard();
              }
            }
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_OUTER_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_OUTER_DELAY, this.motionMode) : null)
      }
      .width('100%')
      .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.topInset + 8, bottom: 10 })
      .backgroundColor(this.scrolled ? (this.hdsOn ? Color.Transparent : Tokens.bg) : Color.Transparent)
      .backgroundEffect(this.scrolled ? Mat.headerScrollGlass(this.hdsOn) : { radius: 0, color: Color.Transparent })
      .border({
        width: { bottom: this.scrolled ? 0.5 : 0 },
        color: this.scrolled ? Tokens.lineSoft : Color.Transparent
      })
      .animation(Motion.fadeOpts())
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Tokens.bg)
  }
}
