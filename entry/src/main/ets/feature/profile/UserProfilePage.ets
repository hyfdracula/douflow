import { HdsNavDestination } from '@kit.UIDesignKit';
import { EmptyStateView, SubPageHeader } from '../../common/Chrome';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  DouAuthor,
  DouMixInfo,
  DouVideoItem,
  MixRouteParam,
  UserProfileRouteParam,
  VideoDetailRouteParam
} from '../../common/Types';
import { AuthorPostsResult, DouInteractApi } from '../../core/api/DouInteractApi';
import { DouHttp } from '../../core/net/DouHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';

const PROFILE_TABS: SegmentOption[] = [
  { id: 'post', label: '作品' },
  { id: 'mix', label: '合集' },
  { id: 'like', label: '喜欢' }
];

@Component
export struct UserProfilePage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: UserProfileRouteParam = { secUid: '' };

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private author: DouAuthor | null = null;
  @State private tab: string = 'post';
  @State private posts: DouVideoItem[] = [];
  @State private likes: DouVideoItem[] = [];
  @State private mixes: DouMixInfo[] = [];
  @State private loading: boolean = false;
  @State private followed: boolean = false;
  @State private scrolled: boolean = false;
  @State private postCursor: string = '0';
  @State private postHasMore: boolean = false;
  @State private cardsEntered: boolean = true;

  private bloom: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private bloomTimer: number = -1;

  aboutToAppear(): void {
    const localF: string[] = PrefsStore.loadFollowedSecUids();
    this.followed = this.param.secUid !== '' && localF.indexOf(this.param.secUid) >= 0;
    void this.loadAll();
  }

  aboutToDisappear(): void {
    if (this.bloomTimer >= 0) {
      clearTimeout(this.bloomTimer);
      this.bloomTimer = -1;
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
    }, 36);
  }

  private async loadAll(): Promise<void> {
    if (this.param.secUid === '') {
      return;
    }
    this.loading = true;
    const profile: DouAuthor | null = await DouInteractApi.fetchAuthorProfile(this.param.secUid);
    if (profile !== null) {
      this.author = profile;
      this.followed = profile.isFollowed;
    }
    const res: AuthorPostsResult = await DouInteractApi.fetchAuthorPosts(this.param.secUid, 'post', '0');
    this.posts = res.items;
    this.postCursor = res.cursor;
    this.postHasMore = res.hasMore;
    this.loading = false;
    this.triggerBloom();
  }

  private async switchTab(next: string): Promise<void> {
    this.tab = next;
    if (next === 'mix' && this.mixes.length === 0) {
      this.loading = true;
      this.mixes = await DouInteractApi.fetchAuthorMixes(this.param.secUid);
      this.loading = false;
    } else if (next === 'like' && this.likes.length === 0) {
      this.loading = true;
      const res: AuthorPostsResult = await DouInteractApi.fetchAuthorPosts(this.param.secUid, 'like', '0');
      this.likes = res.items;
      this.loading = false;
    }
    this.triggerBloom();
  }

  private async loadMorePosts(): Promise<void> {
    if (this.loading || !this.postHasMore) {
      return;
    }
    this.loading = true;
    const res: AuthorPostsResult = await DouInteractApi.fetchAuthorPosts(this.param.secUid, 'post', this.postCursor);
    this.loading = false;
    const merged: DouVideoItem[] = [];
    for (let i: number = 0; i < this.posts.length; i++) {
      merged.push(this.posts[i]);
    }
    for (let i: number = 0; i < res.items.length; i++) {
      merged.push(res.items[i]);
    }
    this.posts = merged;
    this.postCursor = res.cursor;
    this.postHasMore = res.hasMore;
  }

  private toggleFollow(): void {
    const next: boolean = PrefsStore.toggleFollowedSecUid(this.param.secUid);
    this.followed = next;
    if (next) {
      Haptics.success();
      Toast.ok('已关注');
    } else {
      Haptics.soft();
      Toast.info('已取消关注');
    }
    if (DouHttp.isLoggedIn()) {
      void DouInteractApi.followAuthor(this.param.secUid, next);
    }
  }

  private displayName(): string {
    if (this.author !== null && this.author.nickname !== '') {
      return this.author.nickname;
    }
    return this.param.nickname !== undefined && this.param.nickname !== '' ? this.param.nickname : '作者主页';
  }

  private displayAvatar(): string {
    if (this.author !== null && this.author.avatar !== '') {
      return this.author.avatar;
    }
    return this.param.avatar !== undefined ? this.param.avatar : '';
  }

  private activeVideos(): DouVideoItem[] {
    return this.tab === 'like' ? this.likes : this.posts;
  }

  private distOf(key: string, idx: number): number {
    if (idx >= Motion.BLOOM_MAX_ITEMS) {
      return -1;
    }
    return this.bloom.distanceOf(key, idx * 64);
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column({ space: 12 }) {
            Row().width('100%').height(98)

            // 作者抬头卡
            Column({ space: 12 }) {
              Row({ space: 14 }) {
                Image(this.displayAvatar())
                  .width(68)
                  .height(68)
                  .borderRadius(34)
                  .objectFit(ImageFit.Cover)
                  .backgroundColor(Tokens.surface2)
                  .border({ width: 2, color: Tokens.accentSoft })

                Column({ space: 4 }) {
                  Text(this.displayName())
                    .fontSize(Tokens.fsTitle)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.fg)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  if (this.author !== null && this.author.uniqueId !== '') {
                    Text('抖音号：' + this.author.uniqueId +
                      (this.author.ipLocation !== '' ? ' · ' + this.author.ipLocation : ''))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  }
                  if (this.author !== null && this.author.verifiedReason !== '') {
                    Text(this.author.verifiedReason)
                      .fontSize(11)
                      .fontColor(Tokens.accent)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(this.followed ? '已关注' : '关注')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.followed ? Tokens.dim : Tokens.accentInk)
                  .padding({ left: 16, right: 16, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(this.followed ? Tokens.surface2 : Tokens.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.toggleFollow();
                  })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              if (this.author !== null && this.author.signature !== '') {
                Text(this.author.signature)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.dim)
                  .lineHeight(19)
                  .width('100%')
              }

              if (this.author !== null) {
                Row() {
                  Column({ space: 2 }) {
                    Text(Format.count(this.author.favoritedCount))
                      .fontSize(Tokens.fsSection).fontWeight(FontWeight.Bold).fontColor(Tokens.fg)
                    Text('获赞').fontSize(11).fontColor(Tokens.dim2)
                  }.layoutWeight(1)

                  Column({ space: 2 }) {
                    Text(Format.count(this.author.followerCount))
                      .fontSize(Tokens.fsSection).fontWeight(FontWeight.Bold).fontColor(Tokens.fg)
                    Text('粉丝').fontSize(11).fontColor(Tokens.dim2)
                  }.layoutWeight(1)

                  Column({ space: 2 }) {
                    Text(Format.count(this.author.followingCount))
                      .fontSize(Tokens.fsSection).fontWeight(FontWeight.Bold).fontColor(Tokens.fg)
                    Text('关注').fontSize(11).fontColor(Tokens.dim2)
                  }.layoutWeight(1)

                  Column({ space: 2 }) {
                    Text(Format.count(this.author.awemeCount))
                      .fontSize(Tokens.fsSection).fontWeight(FontWeight.Bold).fontColor(Tokens.fg)
                    Text('作品').fontSize(11).fontColor(Tokens.dim2)
                  }.layoutWeight(1)
                }
                .width('100%')
                .padding({ top: 4 })
              }
            }
            .width('100%')
            .padding(16)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .shadow(Mat.cardShadow(this.hdsOn))

            SlidingSegment({
              options: PROFILE_TABS,
              selected: this.tab,
              onSelect: (id: string) => {
                void this.switchTab(id);
              }
            })

            if (this.loading && this.activeVideos().length === 0 && this.mixes.length === 0) {
              Column({ space: 10 }) {
                LoadingProgress().width(30).height(30).color(Tokens.accent)
                Text('正在拉取作者主页...').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ top: 48, bottom: 48 })
            } else if (this.tab === 'mix') {
              if (this.mixes.length === 0) {
                EmptyStateView({ symbol: $r('sys.symbol.rectangle_stack'), title: '暂无公开合集' })
              } else {
                Column({ space: 9 }) {
                  ForEach(this.mixes, (m: DouMixInfo) => {
                    Row({ space: 12 }) {
                      Image(m.cover)
                        .width(64)
                        .height(64)
                        .borderRadius(Tokens.rMd)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                      Column({ space: 4 }) {
                        Text(m.mixName)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(FontWeight.Bold)
                          .fontColor(Tokens.fg)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text('共 ' + m.totalEpisodes + ' 集' + (m.desc !== '' ? ' · ' + m.desc : ''))
                          .fontSize(Tokens.fsCaption)
                          .fontColor(Tokens.dim2)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([Tokens.dim2])
                    }
                    .width('100%')
                    .padding(12)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      Haptics.tap();
                      const mp: MixRouteParam = {
                        mixId: m.mixId,
                        mixName: m.mixName,
                        authorName: this.displayName()
                      };
                      this.stack.pushPathByName('mix_detail', mp);
                    })
                  }, (m: DouMixInfo) => m.mixId)
                }
                .width('100%')
              }
            } else if (this.activeVideos().length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.play_video'),
                title: this.tab === 'like' ? '作者未公开喜欢列表' : '暂无公开作品'
              })
            } else {
              Grid() {
                ForEach(this.activeVideos(), (item: DouVideoItem, idx: number) => {
                  GridItem() {
                    Stack({ alignContent: Alignment.BottomStart }) {
                      Image(item.cover)
                        .width('100%')
                        .aspectRatio(0.75)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                      Row({ space: 3 }) {
                        SymbolGlyph($r('sys.symbol.heart_fill')).fontSize(10).fontColor(['#FFFFFF'])
                        Text(Format.count(item.diggCount)).fontSize(10.5).fontColor('#FFFFFF')
                      }
                      .padding({ left: 6, right: 7, top: 2, bottom: 2 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor('#73000000')
                      .margin({ left: 6, bottom: 6 })
                    }
                    .width('100%')
                    .borderRadius(Tokens.rMd)
                    .clip(true)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onAreaChange((_o: Area, n: Area) => {
                      if (idx < Motion.BLOOM_MAX_ITEMS) {
                        this.bloom.record('u_' + item.awemeId, n);
                      }
                    })
                    .opacity(this.distOf('u_' + item.awemeId, idx) >= 0 && Motion.isFlagship(this.motionMode)
                      ? (this.cardsEntered ? 1 : 0) : 1)
                    .animation(this.cardsEntered
                      ? Motion.bloomOpacityAnimByDist(this.distOf('u_' + item.awemeId, idx), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                      : null)
                    .scale({
                      x: this.distOf('u_' + item.awemeId, idx) >= 0 && Motion.isFlagship(this.motionMode) && !this.cardsEntered
                        ? Motion.CARD_AXIS_SCALE_START : 1,
                      y: this.distOf('u_' + item.awemeId, idx) >= 0 && Motion.isFlagship(this.motionMode) && !this.cardsEntered
                        ? Motion.CARD_AXIS_SCALE_START : 1
                    })
                    .animation(this.cardsEntered
                      ? Motion.bloomTransformAnimByDist(this.distOf('u_' + item.awemeId, idx), this.motionMode, Motion.BASE_DELAY_SECONDARY)
                      : null)
                    .onClick(() => {
                      Haptics.tap();
                      const vp: VideoDetailRouteParam = {
                        items: this.activeVideos(),
                        startIndex: idx,
                        title: this.displayName()
                      };
                      this.stack.pushPathByName('video_detail', vp);
                    })
                  }
                }, (item: DouVideoItem) => item.awemeId)
              }
              .columnsTemplate('1fr 1fr 1fr')
              .columnsGap(6)
              .rowsGap(6)
              .width('100%')

              if (this.tab === 'post' && this.postHasMore) {
                Row() {
                  Text(this.loading ? '加载中...' : '加载更多作品')
                    .fontSize(Tokens.fsFoot)
                    .fontColor(Tokens.accent)
                    .padding({ left: 18, right: 18, top: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accentSoft)
                    .onClick(() => {
                      void this.loadMorePosts();
                    })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .padding({ top: 6 })
              }
            }

            Row().width('100%').height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onDidScroll(() => {
          const next: boolean = this.scroller.currentOffset().yOffset > 12;
          if (next !== this.scrolled) {
            this.scrolled = next;
          }
        })

        SubPageHeader({
          title: this.displayName(),
          scrolled: this.scrolled,
          onBack: () => {
            this.stack.pop();
          }
        })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
  }
}

/** 合集连续剧列表页 */
@Component
export struct MixDetailPage {
  @Consume('stack') stack: NavPathStack;
  @Prop param: MixRouteParam = { mixId: '', mixName: '' };

  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private items: DouVideoItem[] = [];
  @State private loading: boolean = false;
  @State private scrolled: boolean = false;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    void this.loadMix();
  }

  private async loadMix(): Promise<void> {
    if (this.param.mixId === '') {
      return;
    }
    this.loading = true;
    const res: AuthorPostsResult = await DouInteractApi.fetchMixPosts(this.param.mixId, '0');
    this.items = res.items;
    this.loading = false;
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column({ space: 9 }) {
            Row().width('100%').height(98)

            if (this.loading) {
              Column({ space: 10 }) {
                LoadingProgress().width(32).height(32).color(Tokens.accent)
                Text('正在加载合集剧集...').fontSize(Tokens.fsFoot).fontColor(Tokens.dim2)
              }
              .width('100%')
              .padding({ top: 64 })
            } else if (this.items.length === 0) {
              EmptyStateView({ symbol: $r('sys.symbol.rectangle_stack'), title: '合集暂无剧集' })
            } else {
              ForEach(this.items, (v: DouVideoItem, idx: number) => {
                Row({ space: 12 }) {
                  Image(v.cover)
                    .width(74)
                    .height(98)
                    .borderRadius(Tokens.rMd)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                  Column({ space: 6 }) {
                    Text('第 ' + (v.mix.currentEpisode > 0 ? v.mix.currentEpisode : (idx + 1)) + ' 集')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.accent)
                    Text(v.desc !== '' ? v.desc : '合集作品')
                      .fontSize(Tokens.fsBody)
                      .fontColor(Tokens.fg)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text('赞 ' + Format.count(v.diggCount) + ' · ' + Format.durationMs(v.durationMs))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding(10)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                .onClick(() => {
                  Haptics.tap();
                  const vp: VideoDetailRouteParam = {
                    items: this.items,
                    startIndex: idx,
                    title: this.param.mixName
                  };
                  this.stack.pushPathByName('video_detail', vp);
                })
              }, (v: DouVideoItem) => v.awemeId)
            }

            Row().width('100%').height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad })
        }
        .width('100%')
        .height('100%')
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .onDidScroll(() => {
          this.scrolled = this.scroller.currentOffset().yOffset > 10;
        })

        SubPageHeader({
          title: this.param.mixName !== '' ? this.param.mixName : '作品合集',
          subtitle: this.param.authorName ?? '',
          scrolled: this.scrolled,
          onBack: () => {
            this.stack.pop();
          }
        })
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
  }
}
