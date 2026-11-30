import { HdsNavDestination } from '@kit.UIDesignKit';
import { AppCtx } from '../../common/AppCtx';
import { EmptyStateView, SubPageHeader } from '../../common/Chrome';
import { Format, ParsedDouyinLink } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SafeArea } from '../../common/SafeArea';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import {
  DouVideoItem,
  HistoryRecord,
  LiveRoomRouteParam,
  SavedMediaRecord,
  UserProfileRouteParam,
  VideoDetailRouteParam
} from '../../common/Types';
import { DouFeedApi } from '../../core/api/DouFeedApi';
import { DouMediaSaver, DownloadResult } from '../../core/api/DouMediaSaver';
import { DouHttp } from '../../core/net/DouHttp';
import { PrefsStore } from '../../core/storage/PrefsStore';

/** 观看历史页 */
@Component
export struct HistoryPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private list: HistoryRecord[] = [];
  @State private scrolled: boolean = false;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.list = PrefsStore.loadHistory();
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column({ space: 9 }) {
            Row().width('100%').height(98)

            if (this.list.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.clock'),
                title: '暂无观看历史',
                desc: '刷过的视频会自动记录在本机（无痕模式下不记录）'
              })
            } else {
              ForEach(this.list, (item: HistoryRecord) => {
                Row({ space: 12 }) {
                  Image(item.cover)
                    .width(64)
                    .height(86)
                    .borderRadius(Tokens.rMd)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                  Column({ space: 5 }) {
                    Text(item.desc)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text('@' + item.authorName + ' · ' + Format.relativeTime(Math.floor(item.watchedAt / 1000)))
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)

                  SymbolGlyph($r('sys.symbol.trash'))
                    .fontSize(16)
                    .fontColor([Tokens.dim2])
                    .padding(6)
                    .onClick(() => {
                      Haptics.soft();
                      PrefsStore.removeHistory(item.awemeId);
                      this.list = PrefsStore.loadHistory();
                    })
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
                    items: [],
                    startIndex: 0,
                    awemeId: item.awemeId,
                    title: '历史回看'
                  };
                  this.stack.pushPathByName('video_detail', vp);
                })
              }, (item: HistoryRecord) => item.awemeId)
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
          title: '观看历史',
          scrolled: this.scrolled,
          rightLabel: this.list.length > 0 ? '清空' : '',
          onBack: () => {
            this.stack.pop();
          },
          onRight: () => {
            AppCtx.confirm('清空历史', '确定清空全部本机观看记录吗？', '清空', () => {
              Haptics.warn();
              PrefsStore.clearHistory();
              this.list = [];
              Toast.ok('已清空历史记录');
            }, true);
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

/** 本地收藏页（支持游客零门槛收藏与一键全部连播） */
@Component
export struct LocalFavoritesPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private list: DouVideoItem[] = [];
  @State private scrolled: boolean = false;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.list = PrefsStore.loadLocalFavs();
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column({ space: 9 }) {
            Row().width('100%').height(98)

            if (this.list.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.star'),
                title: '还没有收藏作品',
                desc: '在刷视频时点击右侧星标即可永久收藏到本机'
              })
            } else {
              Grid() {
                ForEach(this.list, (v: DouVideoItem, idx: number) => {
                  GridItem() {
                    Column() {
                      Image(v.cover)
                        .width('100%')
                        .aspectRatio(0.8)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                      Column({ space: 4 }) {
                        Text(v.desc !== '' ? v.desc : v.author.nickname)
                          .fontSize(Tokens.fsFoot)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text('@' + v.author.nickname)
                          .fontSize(11)
                          .fontColor(Tokens.dim2)
                          .maxLines(1)
                      }
                      .width('100%')
                      .padding(9)
                      .alignItems(HorizontalAlign.Start)
                    }
                    .width('100%')
                    .borderRadius(Tokens.rCard)
                    .clip(true)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      Haptics.tap();
                      const vp: VideoDetailRouteParam = {
                        items: this.list,
                        startIndex: idx,
                        title: '本地收藏连播'
                      };
                      this.stack.pushPathByName('video_detail', vp);
                    })
                  }
                }, (v: DouVideoItem) => v.awemeId)
              }
              .columnsTemplate('1fr 1fr')
              .columnsGap(9)
              .rowsGap(9)
              .width('100%')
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
          title: '本地收藏',
          scrolled: this.scrolled,
          rightLabel: this.list.length > 0 ? '全部连播' : '',
          onBack: () => {
            this.stack.pop();
          },
          onRight: () => {
            const vp: VideoDetailRouteParam = {
              items: this.list,
              startIndex: 0,
              title: '本地收藏连播'
            };
            this.stack.pushPathByName('video_detail', vp);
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

/** 无水印下载管理页 */
@Component
export struct SavedMediaPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private records: SavedMediaRecord[] = [];
  @State private scrolled: boolean = false;
  private scroller: Scroller = new Scroller();

  aboutToAppear(): void {
    this.records = PrefsStore.loadSavedMedia();
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Top }) {
        Scroll(this.scroller) {
          Column({ space: 9 }) {
            Row().width('100%').height(98)

            if (this.records.length === 0) {
              EmptyStateView({
                symbol: $r('sys.symbol.arrow_down_to_line'),
                title: '暂无已下载无水印原片',
                desc: '在刷视频时点击右侧「无水印」按钮即可一键保存到系统相册'
              })
            } else {
              ForEach(this.records, (rec: SavedMediaRecord) => {
                Row({ space: 12 }) {
                  Image(rec.cover)
                    .width(60)
                    .height(80)
                    .borderRadius(Tokens.rMd)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                  Column({ space: 4 }) {
                    Text(rec.title)
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.fg)
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text((rec.kind === 'image' ? '无水印原图' : '无水印 MP4') + ' · ' + Format.bytes(rec.sizeBytes))
                      .fontSize(11.5)
                      .fontColor(Tokens.accent)
                    Text('@' + rec.authorName + ' · ' + Format.relativeTime(Math.floor(rec.savedAt / 1000)))
                      .fontSize(11)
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
                    items: [],
                    startIndex: 0,
                    awemeId: rec.awemeId,
                    title: '已下载作品'
                  };
                  this.stack.pushPathByName('video_detail', vp);
                })
              }, (rec: SavedMediaRecord) => rec.id)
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
          title: '无水印下载',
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

/** 抖音口令 / 短链 / 直播间一键解析直达页 */
@Component
export struct LinkParserPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private input: string = '';
  @State private parsing: boolean = false;
  @State private previewItem: DouVideoItem | null = null;
  @State private statusNote: string = '';

  aboutToAppear(): void {
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    const clip: string = Format.readClipboardText();
    if (Format.parseDouyinInput(clip).kind !== 'none') {
      this.input = clip;
    }
  }

  aboutToDisappear(): void {
    const tab: number = AppStorage.get<number>('shellTab') ?? 0;
    if (tab === 0) {
      SafeArea.syncSystemBar(true, '#050608');
    }
  }

  private async resolveNow(): Promise<void> {
    const raw: string = this.input.trim();
    if (raw === '' || this.parsing) {
      return;
    }
    const parsed: ParsedDouyinLink = Format.parseDouyinInput(raw);
    if (parsed.kind === 'none') {
      Toast.err('未识别到抖音链接、短链、直播间或 19 位作品 ID');
      return;
    }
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

    this.parsing = true;
    this.previewItem = null;
    this.statusNote = '正在解析链接...';
    let awemeId: string = parsed.kind === 'aweme' ? parsed.value : '';
    if (parsed.kind === 'short') {
      const resolved: string = await DouHttp.resolveShortUrl(parsed.value);
      const again: ParsedDouyinLink = Format.parseDouyinInput(resolved);
      if (again.kind === 'live') {
        this.parsing = false;
        const lp: LiveRoomRouteParam = { webRid: again.value };
        this.stack.pushPathByName('live_room', lp);
        return;
      }
      awemeId = again.value;
    }

    if (awemeId === '') {
      this.parsing = false;
      this.statusNote = '短链重定向解析失败，请复制完整抖音视频链接重试';
      return;
    }

    const detail: DouVideoItem | null = await DouFeedApi.fetchAwemeDetail(awemeId);
    this.parsing = false;
    if (detail === null) {
      this.statusNote = '作品详情获取失败，可登录后重试或直接点击下方跳转播放';
      return;
    }
    this.previewItem = detail;
    this.statusNote = '解析成功，已获取无水印高清直链';
    Haptics.success();
  }

  private async savePreview(allowAlbum: boolean): Promise<void> {
    if (this.previewItem === null) {
      return;
    }
    Toast.info('正在下载无水印文件...');
    const res: DownloadResult = await DouMediaSaver.saveWork(this.previewItem, allowAlbum);
    if (res.ok) {
      Haptics.success();
      Toast.ok(res.message);
    } else {
      Toast.err(res.message);
    }
  }

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: '口令与链接直达',
          subtitle: '支持 v.douyin.com / 视频 / 图文 / 直播间',
          onBack: () => {
            this.stack.pop();
          }
        })

        Scroll() {
          Column({ space: 14 }) {
            Column({ space: 10 }) {
              Text('粘贴抖音分享文案、短链或直播间链接')
                .fontSize(Tokens.fsSub)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)

              TextArea({
                text: this.input,
                placeholder: '例如：https://v.douyin.com/xxxxx/ 或 live.douyin.com/123456'
              })
                .width('100%')
                .height(106)
                .fontSize(Tokens.fsBody)
                .fontColor(Tokens.fg)
                .backgroundColor(Tokens.surface2)
                .borderRadius(Tokens.rMd)
                .padding(10)
                .onChange((v: string) => {
                  this.input = v;
                })

              Row({ space: 10 }) {
                Text('粘贴剪贴板')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .padding({ left: 14, right: 14, top: 10, bottom: 10 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                  .onClick(() => {
                    Haptics.tap();
                    const c: string = Format.readClipboardText();
                    if (c !== '') {
                      this.input = c;
                    } else {
                      Toast.info('剪贴板为空');
                    }
                  })

                Text(this.parsing ? '解析中...' : '立即解析')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
                  .layoutWeight(1)
                  .textAlign(TextAlign.Center)
                  .padding({ top: 10, bottom: 10 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    void this.resolveNow();
                  })
              }
              .width('100%')

              if (this.statusNote !== '') {
                Text(this.statusNote)
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
              }
            }
            .width('100%')
            .padding(16)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .alignItems(HorizontalAlign.Start)

            if (this.previewItem !== null) {
              Column({ space: 12 }) {
                Row({ space: 12 }) {
                  Image(this.previewItem.cover)
                    .width(74)
                    .height(98)
                    .borderRadius(Tokens.rMd)
                    .objectFit(ImageFit.Cover)
                  Column({ space: 5 }) {
                    Text(this.previewItem.desc !== '' ? this.previewItem.desc : '无标题作品')
                      .fontSize(Tokens.fsBody)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .maxLines(3)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text('@' + this.previewItem.author.nickname + ' · 赞 ' + Format.count(this.previewItem.diggCount))
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')

                Row({ space: 10 }) {
                  Text('全屏播放')
                    .fontSize(Tokens.fsBody)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.accentInk)
                    .layoutWeight(1)
                    .textAlign(TextAlign.Center)
                    .padding({ top: 10, bottom: 10 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      if (this.previewItem !== null) {
                        Haptics.tap();
                        const vp: VideoDetailRouteParam = {
                          items: [this.previewItem],
                          startIndex: 0,
                          title: '口令直达'
                        };
                        this.stack.pushPathByName('video_detail', vp);
                      }
                    })

                  SaveButton({
                    icon: SaveIconStyle.FULL_FILLED,
                    text: SaveDescription.SAVE_TO_GALLERY,
                    buttonType: ButtonType.Capsule
                  })
                    .height(40)
                    .backgroundColor(Tokens.surface2)
                    .fontColor(Tokens.fg)
                    .iconColor(Tokens.accent)
                    .onClick((_e: ClickEvent, res: SaveButtonOnClickResult) => {
                      void this.savePreview(res === SaveButtonOnClickResult.SUCCESS);
                    })
                }
                .width('100%')
              }
              .width('100%')
              .padding(14)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
            }
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8, bottom: this.bottomInset + 24 })
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
  }
}
