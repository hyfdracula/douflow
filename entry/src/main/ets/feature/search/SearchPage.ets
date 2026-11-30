import { HdsNavDestination } from '@kit.UIDesignKit';
import { EmptyStateView, GlassSymbolButton } from '../../common/Chrome';
import { Format, ParsedDouyinLink } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { SafeArea } from '../../common/SafeArea';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  DouAuthor,
  DouHotWordItem,
  DouVideoItem,
  LiveRoomRouteParam,
  UserProfileRouteParam,
  VideoDetailRouteParam
} from '../../common/Types';
import { DouInteractApi, SearchPageResult } from '../../core/api/DouInteractApi';
import { DouHttp } from '../../core/net/DouHttp';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';

const SORT_OPTIONS: SegmentOption[] = [
  { id: '0', label: '综合' },
  { id: '1', label: '最多赞' },
  { id: '2', label: '最新发布' }
];

@Component
export struct SearchPage {
  @Consume('stack') stack: NavPathStack;
  @Prop initialKeyword: string = '';

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('showHotSearch') showHotSearch: boolean = true;

  @State private query: string = '';
  @State private sortId: string = '0';
  @State private searching: boolean = false;
  @State private searched: boolean = false;
  @State private errorMsg: string = '';
  @State private videos: DouVideoItem[] = [];
  @State private users: DouAuthor[] = [];
  @State private history: string[] = [];
  @State private hotWords: DouHotWordItem[] = [];
  @State private cursor: number = 0;
  @State private hasMore: boolean = false;
  @State private cardsEntered: boolean = true;

  private bloom: BloomWaveTracker = new BloomWaveTracker();
  private bloomTimer: number = -1;

  aboutToAppear(): void {
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    this.history = PrefsStore.loadSearchHistory();
    if (this.showHotSearch) {
      void this.loadHotSuggestions();
    }
    if (this.initialKeyword !== '') {
      this.query = this.initialKeyword;
      void this.runSearch(true);
    }
  }

  private toggleHotSearchVisible(): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.showHotSearch = !cfg.showHotSearch;
    PrefsStore.saveSettings(cfg);
    Haptics.toggle(cfg.showHotSearch);
    if (cfg.showHotSearch) {
      Toast.info('已开启热搜榜');
      void this.loadHotSuggestions();
    } else {
      this.hotWords = [];
      Toast.info('已关闭热搜榜');
    }
  }

  aboutToDisappear(): void {
    if (this.bloomTimer >= 0) {
      clearTimeout(this.bloomTimer);
      this.bloomTimer = -1;
    }
    const tab: number = AppStorage.get<number>('shellTab') ?? 0;
    if (tab === 0) {
      SafeArea.syncSystemBar(true, '#050608');
    }
  }

  private async loadHotSuggestions(): Promise<void> {
    const list: DouHotWordItem[] = await DouInteractApi.fetchHotBoard('hot');
    this.hotWords = list.slice(0, 12);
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
    }, 36);
  }

  private async runSearch(reset: boolean): Promise<void> {
    const kw: string = this.query.trim();
    if (kw === '') {
      return;
    }

    // 支持直接粘贴抖音短链 / 作品 ID / 直播间 / 用户主页链接直达
    const parsed: ParsedDouyinLink = Format.parseDouyinInput(kw);
    if (parsed.kind !== 'none') {
      Haptics.confirm();
      if (parsed.kind === 'live') {
        const lp: LiveRoomRouteParam = { webRid: parsed.value };
        this.stack.pushPathByName('live_room', lp);
        return;
      }
      if (parsed.kind === 'user') {
        const up: UserProfileRouteParam = { secUid: parsed.value };
        this.stack.pushPathByName('user_profile', up);
        return;
      }
      let awemeId: string = parsed.kind === 'aweme' ? parsed.value : '';
      if (parsed.kind === 'short') {
        Toast.info('正在解析抖音短链...');
        const resolved: string = await DouHttp.resolveShortUrl(parsed.value);
        const again: ParsedDouyinLink = Format.parseDouyinInput(resolved);
        if (again.kind === 'live') {
          const lp: LiveRoomRouteParam = { webRid: again.value };
          this.stack.pushPathByName('live_room', lp);
          return;
        }
        awemeId = again.value;
      }
      if (awemeId !== '') {
        const vp: VideoDetailRouteParam = { items: [], startIndex: 0, awemeId: awemeId, title: '直达作品' };
        this.stack.pushPathByName('video_detail', vp);
        return;
      }
    }

    if (this.searching) {
      return;
    }
    this.searching = true;
    this.searched = true;
    if (reset) {
      this.errorMsg = '';
      PrefsStore.pushSearchHistory(kw);
      this.history = PrefsStore.loadSearchHistory();
    }
    const res: SearchPageResult = await DouInteractApi.searchVideos(
      kw,
      reset ? 0 : this.cursor,
      Number(this.sortId)
    );
    this.searching = false;
    this.cursor = res.cursor;
    this.hasMore = res.hasMore;

    if (reset) {
      this.videos = res.videos;
      this.users = res.users;
      this.errorMsg = res.errorMsg;
      this.triggerBloom();
    } else {
      const merged: DouVideoItem[] = [];
      for (let i: number = 0; i < this.videos.length; i++) {
        merged.push(this.videos[i]);
      }
      for (let i: number = 0; i < res.videos.length; i++) {
        merged.push(res.videos[i]);
      }
      this.videos = merged;
    }
  }

  private distOf(key: string, idx: number): number {
    if (idx >= Motion.BLOOM_MAX_ITEMS) {
      return -1;
    }
    return this.bloom.distanceOf(key, idx * 80);
  }

  build() {
    HdsNavDestination() {
      Column() {
        // 顶部一镜到底胶囊搜索栏
        Row({ space: 10 }) {
          GlassSymbolButton({
            symbol: $r('sys.symbol.chevron_left'),
            label: '返回',
            btnSize: 38,
            iconSize: 20,
            onTap: () => {
              this.stack.pop();
            }
          })

          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.magnifyingglass'))
              .fontSize(16)
              .fontColor([Tokens.dim2])

            TextInput({ text: this.query, placeholder: '搜视频、作者，或粘贴 v.douyin.com 直达' })
              .fontSize(Tokens.fsBody)
              .fontColor(Tokens.fg)
              .placeholderColor(Tokens.dim2)
              .backgroundColor(Color.Transparent)
              .layoutWeight(1)
              .enterKeyType(EnterKeyType.Search)
              .onChange((v: string) => {
                this.query = v;
                if (v.trim() === '') {
                  this.searched = false;
                }
              })
              .onSubmit(() => {
                void this.runSearch(true);
              })

            if (this.query !== '') {
              SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                .fontSize(17)
                .fontColor([Tokens.dim2])
                .onClick(() => {
                  Haptics.soft();
                  this.query = '';
                  this.searched = false;
                })
            }
          }
          .layoutWeight(1)
          .height(40)
          .padding({ left: 12, right: 10 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.hdsOn ? Color.Transparent : Tokens.surface)
          .backgroundEffect(Mat.glassEffect(this.hdsOn, false))
          .border(Mat.glassRimBorder(this.hdsOn))
          .geometryTransition(Motion.geoId('feed_search_orb'), { follow: false })

          Text('搜索')
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accentInk)
            .padding({ left: 14, right: 14, top: 8, bottom: 8 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              void this.runSearch(true);
            })
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.topInset + 8, bottom: 10 })
        .alignItems(VerticalAlign.Center)

        if (!this.searched) {
          Scroll() {
            Column({ space: 18 }) {
              if (this.history.length > 0) {
                Column({ space: 10 }) {
                  Row() {
                    Text('搜索历史')
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                    Blank()
                    Text('清空')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .onClick(() => {
                        Haptics.warn();
                        PrefsStore.clearSearchHistory();
                        this.history = [];
                      })
                  }
                  .width('100%')

                  Flex({ wrap: FlexWrap.Wrap }) {
                    ForEach(this.history, (h: string) => {
                      Text(h)
                        .fontSize(Tokens.fsCaption)
                        .fontColor(Tokens.fg)
                        .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                        .margin({ right: 8, bottom: 8 })
                        .borderRadius(Tokens.rPill)
                        .backgroundColor(Mat.cardBg(this.hdsOn))
                        .border(Mat.cardBorder(this.hdsOn))
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                        .onClick(() => {
                          Haptics.tap();
                          this.query = h;
                          void this.runSearch(true);
                        })
                    }, (h: string) => h)
                  }
                  .width('100%')
                }
                .width('100%')
              }

              if (this.showHotSearch) {
                Column({ space: 10 }) {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.flame_fill'))
                      .fontSize(16)
                      .fontColor([Tokens.accent])
                    Text('抖音热搜')
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                    Blank()
                    Text('关闭热搜')
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.surface2)
                      .onClick(() => {
                        this.toggleHotSearchVisible();
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)

                  if (this.hotWords.length > 0) {
                    Column({ space: 8 }) {
                      ForEach(this.hotWords, (hw: DouHotWordItem, idx: number) => {
                        Row({ space: 10 }) {
                          Text(hw.hotValue <= 0 ? '顶' : String(hw.position))
                            .fontSize(hw.hotValue <= 0 ? 11.5 : 14)
                            .fontWeight(FontWeight.Bold)
                            .fontColor(hw.hotValue <= 0 || idx < 3 ? Tokens.accent : Tokens.dim2)
                            .width(22)
                            .textAlign(TextAlign.Center)
                          Text(hw.word)
                            .fontSize(Tokens.fsBody)
                            .fontColor(Tokens.fg)
                            .layoutWeight(1)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          if (hw.hotValue > 0) {
                            Text(Format.count(hw.hotValue))
                              .fontSize(11.5)
                              .fontColor(Tokens.dim2)
                          }
                        }
                        .width('100%')
                        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                        .borderRadius(Tokens.rCard)
                        .backgroundColor(Mat.cardBg(this.hdsOn))
                        .border(Mat.cardBorder(this.hdsOn))
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                        .onClick(() => {
                          Haptics.tap();
                          this.query = hw.word;
                          void this.runSearch(true);
                        })
                      }, (hw: DouHotWordItem) => hw.position + '_' + hw.word)
                    }
                    .width('100%')
                  }
                }
                .width('100%')
              } else {
                Row({ space: 6 }) {
                  Text('热搜榜已关闭，保持极简搜索')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                  Text('重新开启')
                    .fontSize(Tokens.fsCaption)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(Tokens.accent)
                    .onClick(() => {
                      this.toggleHotSearchVisible();
                    })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 18, bottom: 8 })
              }
            }
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 6, bottom: this.bottomInset + 24 })
          }
          .layoutWeight(1)
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
        } else {
          // 排序分段
          Row() {
            SlidingSegment({
              options: SORT_OPTIONS,
              selected: this.sortId,
              compact: true,
              onSelect: (id: string) => {
                this.sortId = id;
                void this.runSearch(true);
              }
            })
            Blank()
            if (this.videos.length > 0) {
              Text('共 ' + this.videos.length + ' 条')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
            }
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: 10 })
          .alignItems(VerticalAlign.Center)

          if (this.searching && this.videos.length === 0) {
            Column({ space: 10 }) {
              LoadingProgress().width(32).height(32).color(Tokens.accent)
              Text('正在搜索抖音作品...').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2)
            }
            .width('100%')
            .layoutWeight(1)
            .justifyContent(FlexAlign.Center)
          } else if (this.videos.length === 0 && this.users.length === 0) {
            Column() {
              EmptyStateView({
                symbol: $r('sys.symbol.magnifyingglass'),
                title: '暂无匹配结果',
                desc: this.errorMsg !== '' ? this.errorMsg : '换个关键词试试，或登录抖音解锁完整搜索能力',
                actionLabel: DouHttp.isLoggedIn() ? '重试' : '登录抖音',
                onAction: () => {
                  if (DouHttp.isLoggedIn()) {
                    void this.runSearch(true);
                  } else {
                    this.stack.pushPathByName('login', new Object());
                  }
                }
              })
            }
            .layoutWeight(1)
          } else {
            Scroll() {
              Column({ space: 10 }) {
                if (this.users.length > 0) {
                  Scroll() {
                    Row({ space: 10 }) {
                      ForEach(this.users, (u: DouAuthor) => {
                        Row({ space: 8 }) {
                          Image(u.avatar)
                            .width(38)
                            .height(38)
                            .borderRadius(19)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                          Column({ space: 2 }) {
                            Text(u.nickname)
                              .fontSize(Tokens.fsFoot)
                              .fontWeight(FontWeight.Bold)
                              .fontColor(Tokens.fg)
                              .maxLines(1)
                            Text('粉丝 ' + Format.count(u.followerCount))
                              .fontSize(11)
                              .fontColor(Tokens.dim2)
                          }
                          .alignItems(HorizontalAlign.Start)
                        }
                        .padding({ left: 10, right: 14, top: 8, bottom: 8 })
                        .borderRadius(Tokens.rCard)
                        .backgroundColor(Mat.cardBg(this.hdsOn))
                        .border(Mat.cardBorder(this.hdsOn))
                        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                        .onClick(() => {
                          Haptics.tap();
                          const up: UserProfileRouteParam = {
                            secUid: u.secUid,
                            nickname: u.nickname,
                            avatar: u.avatar
                          };
                          this.stack.pushPathByName('user_profile', up);
                        })
                      }, (u: DouAuthor) => u.secUid)
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }

                Grid() {
                  ForEach(this.videos, (item: DouVideoItem, idx: number) => {
                    GridItem() {
                      Column() {
                        Stack({ alignContent: Alignment.BottomStart }) {
                          Image(item.cover)
                            .width('100%')
                            .aspectRatio(0.8)
                            .objectFit(ImageFit.Cover)
                            .backgroundColor(Tokens.surface2)
                          Row({ space: 3 }) {
                            SymbolGlyph($r('sys.symbol.heart_fill')).fontSize(11).fontColor(['#FFFFFF'])
                            Text(Format.count(item.diggCount)).fontSize(10.5).fontColor('#FFFFFF')
                          }
                          .padding({ left: 6, right: 7, top: 2, bottom: 2 })
                          .borderRadius(Tokens.rPill)
                          .backgroundColor('#73000000')
                          .margin({ left: 8, bottom: 8 })
                        }
                        .width('100%')
                        .clip(true)

                        Column({ space: 5 }) {
                          Text(item.desc !== '' ? item.desc : item.author.nickname)
                            .fontSize(Tokens.fsFoot)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(Tokens.fg)
                            .maxLines(2)
                            .lineHeight(18)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                          Text('@' + item.author.nickname)
                            .fontSize(11)
                            .fontColor(Tokens.dim2)
                            .maxLines(1)
                        }
                        .width('100%')
                        .padding({ left: 10, right: 10, top: 8, bottom: 10 })
                        .alignItems(HorizontalAlign.Start)
                      }
                      .width('100%')
                      .borderRadius(Tokens.rCard)
                      .clip(true)
                      .backgroundColor(Mat.cardBg(this.hdsOn))
                      .border(Mat.cardBorder(this.hdsOn))
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                      .onAreaChange((_o: Area, n: Area) => {
                        if (idx < Motion.BLOOM_MAX_ITEMS) {
                          this.bloom.record('s_' + item.awemeId, n);
                        }
                      })
                      .opacity(this.distOf('s_' + item.awemeId, idx) >= 0 && Motion.isFlagship(this.motionMode)
                        ? (this.cardsEntered ? 1 : 0) : 1)
                      .animation(this.cardsEntered
                        ? Motion.bloomOpacityAnimByDist(this.distOf('s_' + item.awemeId, idx), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                        : null)
                      .scale({
                        x: this.distOf('s_' + item.awemeId, idx) >= 0 && Motion.isFlagship(this.motionMode) && !this.cardsEntered
                          ? Motion.CARD_AXIS_SCALE_START : 1,
                        y: this.distOf('s_' + item.awemeId, idx) >= 0 && Motion.isFlagship(this.motionMode) && !this.cardsEntered
                          ? Motion.CARD_AXIS_SCALE_START : 1
                      })
                      .animation(this.cardsEntered
                        ? Motion.bloomTransformAnimByDist(this.distOf('s_' + item.awemeId, idx), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                        : null)
                      .onClick(() => {
                        Haptics.tap();
                        const vp: VideoDetailRouteParam = {
                          items: this.videos,
                          startIndex: idx,
                          title: '搜索 · ' + this.query
                        };
                        this.stack.pushPathByName('video_detail', vp);
                      })
                    }
                  }, (item: DouVideoItem) => item.awemeId)
                }
                .columnsTemplate('1fr 1fr')
                .columnsGap(9)
                .rowsGap(9)
                .width('100%')

                if (this.hasMore) {
                  Row() {
                    Text(this.searching ? '加载中...' : '加载更多结果')
                      .fontSize(Tokens.fsFoot)
                      .fontColor(Tokens.accent)
                      .padding({ left: 18, right: 18, top: 8, bottom: 8 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(Tokens.accentSoft)
                      .onClick(() => {
                        void this.runSearch(false);
                      })
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                  .padding({ top: 6, bottom: 8 })
                }
              }
              .width('100%')
              .padding({ left: Tokens.pagePad, right: Tokens.pagePad, bottom: this.bottomInset + 24 })
            }
            .layoutWeight(1)
            .scrollBar(BarState.Off)
          }
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
  }
}
