import { AppCtx } from '../../common/AppCtx';
import { GlassSymbolButton } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_VIVID } from '../../common/Motion';
import { VividSpinIcon } from '../../common/MotionWidgets';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DouAuthor, UserProfileRouteParam } from '../../common/Types';
import { DouInteractApi } from '../../core/api/DouInteractApi';
import { DouHttp } from '../../core/net/DouHttp';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';

interface BentoEntry {
  id: string;
  title: string;
  subtitle: string;
  symbol: Resource;
  route: string;
}

/**
 * 「我的」页：
 * - 顶栏右 -> 左错峰横扫（设置按钮 + 无痕开关胶囊）；
 * - 紧凑个人抬头卡（游客模式清晰引导一键登录，登录态直达个人主页）；
 * - 2x2 Bento 液态玻璃快捷区 + 高频偏好入口，全线接入 BloomWaveTracker 与 VividSpinIcon 二段 180° 旋正。
 */
@Component
export struct MineTabPage {
  @Consume('stack') stack: NavPathStack;
  @Prop isActive: boolean = false;

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('douLoggedIn') @Watch('onAuthChanged') douLoggedIn: boolean = false;
  @StorageLink('incognitoMode') incognitoMode: boolean = false;
  @StorageLink('currentUserNick') userNick: string = '';
  @StorageLink('currentUserAvatar') userAvatar: string = '';
  @StorageLink('currentUserSecUid') userSecUid: string = '';

  @State private hdrEntered: boolean = true;
  @State private cardsEntered: boolean = true;
  @State private favCount: number = 0;
  @State private histCount: number = 0;
  @State private savedCount: number = 0;
  @State private scrolled: boolean = false;

  private bloom: BloomWaveTracker = new BloomWaveTracker();
  private scroller: Scroller = new Scroller();
  private sweepTimer: number = -1;
  private bloomTimer: number = -1;

  aboutToAppear(): void {
    this.refreshCounts();
    if (this.douLoggedIn && this.userNick === '') {
      void this.syncUserProfile();
    }
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.cardsEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
      this.bloomTimer = setTimeout(() => {
        this.bloomTimer = -1;
        this.cardsEntered = true;
      }, 42);
    }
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

  private onAuthChanged(): void {
    if (this.douLoggedIn) {
      void this.syncUserProfile();
    }
  }

  private async syncUserProfile(): Promise<void> {
    const me: DouAuthor | null = await DouInteractApi.fetchCurrentUser();
    if (me !== null) {
      AppStorage.setOrCreate('currentUserNick', me.nickname);
      AppStorage.setOrCreate('currentUserAvatar', me.avatar);
      AppStorage.setOrCreate('currentUserSecUid', me.secUid);
    }
  }

  private refreshCounts(): void {
    this.favCount = PrefsStore.loadLocalFavs().length;
    this.histCount = PrefsStore.loadHistory().length;
    this.savedCount = PrefsStore.loadSavedMedia().length;
  }

  private toggleIncognito(): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.incognitoMode = !cfg.incognitoMode;
    PrefsStore.saveSettings(cfg);
    Haptics.toggle(cfg.incognitoMode);
    Toast.info(cfg.incognitoMode ? '已开启无痕刷视频（不记录本机历史）' : '已关闭无痕模式');
  }

  private logout(): void {
    AppCtx.confirm('退出抖音账号', '仅清除当前设备登录态，本地收藏与设置会保留。', '退出登录', () => {
      Haptics.warn();
      DouHttp.clearLoginSession();
      AppStorage.setOrCreate('currentUserNick', '');
      AppStorage.setOrCreate('currentUserAvatar', '');
      AppStorage.setOrCreate('currentUserSecUid', '');
      Toast.ok('已退出当前账号');
    }, true);
  }

  private bentoItems(): BentoEntry[] {
    return [
      {
        id: 'saved',
        title: '无水印下载',
        subtitle: this.savedCount > 0 ? (this.savedCount + ' 个原片') : '已存相册与沙箱',
        symbol: $r('sys.symbol.arrow_down_to_line'),
        route: 'saved_media'
      },
      {
        id: 'favs',
        title: '本地收藏',
        subtitle: this.favCount > 0 ? (this.favCount + ' 条作品') : '免登录亦可收藏',
        symbol: $r('sys.symbol.star'),
        route: 'local_favs'
      },
      {
        id: 'history',
        title: '观看历史',
        subtitle: this.histCount > 0 ? (this.histCount + ' 条足迹') : '支持无痕浏览',
        symbol: $r('sys.symbol.clock'),
        route: 'history'
      },
      {
        id: 'parser',
        title: '口令直达',
        subtitle: '短链 / 直播间解析',
        symbol: $r('sys.symbol.link'),
        route: 'link_parser'
      }
    ];
  }

  private distOf(key: string, fallback: number): number {
    return this.bloom.distanceOf(key, fallback);
  }

  private cardDelayOf(key: string, fallback: number): number {
    return Motion.bloomDelayByDistance(this.distOf(key, fallback), Motion.BASE_DELAY_PRIMARY);
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Scroll(this.scroller) {
        Column({ space: 12 }) {
          Row().width('100%').height(this.topInset + 58)

          // 1. 个人抬头卡
          Row({ space: 14 }) {
            if (this.douLoggedIn && this.userAvatar !== '') {
              Image(this.userAvatar)
                .width(58)
                .height(58)
                .borderRadius(29)
                .objectFit(ImageFit.Cover)
                .border({ width: 2, color: Tokens.accentSoft })
            } else {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.person_fill'))
                  .fontSize(28)
                  .fontColor([Tokens.accent])
              }
              .width(58)
              .height(58)
              .borderRadius(29)
              .backgroundColor(Tokens.accentSoft)
            }

            Column({ space: 4 }) {
              Text(this.douLoggedIn
                ? (this.userNick !== '' ? this.userNick : '已登录抖音')
                : '游客直刷模式')
                .fontSize(Tokens.fsTitle)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
                .maxLines(1)
              Text(this.douLoggedIn
                ? '已同步本机双引擎，支持关注流、评论与互动'
                : '无需服务器，登录抖音解锁关注、发评论与同步收藏')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
                .maxLines(2)
            }
            .layoutWeight(1)
            .alignItems(HorizontalAlign.Start)

            Text(this.douLoggedIn ? '切换' : '登录')
              .fontSize(Tokens.fsFoot)
              .fontWeight(FontWeight.Bold)
              .fontColor(Tokens.accentInk)
              .padding({ left: 15, right: 15, top: 8, bottom: 8 })
              .borderRadius(Tokens.rPill)
              .backgroundColor(Tokens.accent)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
              .onClick(() => {
                Haptics.tap();
                this.stack.pushPathByName('login', new Object());
              })
          }
          .width('100%')
          .padding(16)
          .borderRadius(Tokens.rCard)
          .backgroundColor(Mat.cardBg(this.hdsOn))
          .border(Mat.cardBorder(this.hdsOn))
          .shadow(Mat.cardShadow(this.hdsOn))
          .onAreaChange((_o: Area, n: Area) => {
            this.bloom.record('mine_hero', n);
          })
          .opacity(Motion.isFlagship(this.motionMode) ? (this.cardsEntered ? 1 : 0) : 1)
          .animation(this.cardsEntered
            ? Motion.bloomOpacityAnimByDist(this.distOf('mine_hero', 0), this.motionMode, Motion.BASE_DELAY_PRIMARY)
            : null)
          .scale({
            x: Motion.isFlagship(this.motionMode) && !this.cardsEntered ? Motion.CARD_AXIS_SCALE_START : 1,
            y: Motion.isFlagship(this.motionMode) && !this.cardsEntered ? Motion.CARD_AXIS_SCALE_START : 1
          })
          .animation(this.cardsEntered
            ? Motion.bloomTransformAnimByDist(this.distOf('mine_hero', 0), this.motionMode, Motion.BASE_DELAY_PRIMARY)
            : null)
          .onClick(() => {
            if (this.douLoggedIn && this.userSecUid !== '') {
              Haptics.tap();
              const up: UserProfileRouteParam = {
                secUid: this.userSecUid,
                nickname: this.userNick,
                avatar: this.userAvatar
              };
              this.stack.pushPathByName('user_profile', up);
            } else {
              Haptics.tap();
              this.stack.pushPathByName('login', new Object());
            }
          })

          // 2. 2x2 Bento 液态玻璃快捷区（独立圆角卡 + 真实空间距离绽放 + 二段 180° 旋正图标）
          Grid() {
            ForEach(this.bentoItems(), (entry: BentoEntry, idx: number) => {
              GridItem() {
                Column({ space: 10 }) {
                  Row() {
                    VividSpinIcon({
                      symbol: entry.symbol,
                      entered: this.cardsEntered,
                      cardDelay: this.cardDelayOf('bento_' + entry.id, 100 + idx * 55),
                      glyphSize: 22,
                      slotSize: 24
                    })
                    Blank()
                    SymbolGlyph($r('sys.symbol.chevron_right'))
                      .fontSize(12)
                      .fontColor([Tokens.dim2])
                  }
                  .width('100%')

                  Column({ space: 2 }) {
                    Text(entry.title)
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                    Text(entry.subtitle)
                      .fontSize(11.5)
                      .fontColor(Tokens.dim2)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .padding(14)
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                .onAreaChange((_o: Area, n: Area) => {
                  this.bloom.record('bento_' + entry.id, n);
                })
                .opacity(Motion.isFlagship(this.motionMode) ? (this.cardsEntered ? 1 : 0) : 1)
                .animation(this.cardsEntered
                  ? Motion.bloomOpacityAnimByDist(this.distOf('bento_' + entry.id, 100 + idx * 55), this.motionMode, Motion.BASE_DELAY_PRIMARY)
                  : null)
                .scale({
                  x: Motion.isFlagship(this.motionMode) && !this.cardsEntered ? Motion.CARD_AXIS_SCALE_START : 1,
                  y: Motion.isFlagship(this.motionMode) && !this.cardsEntered ? Motion.CARD_AXIS_SCALE_START : 1
                })
                .animation(this.cardsEntered
                  ? Motion.bloomTransformAnimByDist(this.distOf('bento_' + entry.id, 100 + idx * 55), this.motionMode, Motion.BASE_DELAY_PRIMARY)
                  : null)
                .onClick(() => {
                  Haptics.tap();
                  this.refreshCounts();
                  this.stack.pushPathByName(entry.route, new Object());
                })
              }
            }, (entry: BentoEntry) => entry.id)
          }
          .columnsTemplate('1fr 1fr')
          .columnsGap(9)
          .rowsGap(9)
          .width('100%')

          // 3. 独立圆角快捷功能卡（间距 9vp，无组内分割线）
          Column({ space: 9 }) {
            this.QuickActionCard(
              'qa_appearance',
              260,
              $r('sys.symbol.paintpalette'),
              '外观、液态玻璃与物理动效',
              '深浅溶解、灵动/经典动效、8 套强调色与桌面图标',
              () => {
                this.stack.pushPathByName('settings_appearance', new Object());
              }
            )
            this.QuickActionCard(
              'qa_filter',
              330,
              $r('sys.symbol.funnel'),
              '纯净筛选与热搜开关',
              '一键关闭热搜榜、拦截广告与直播插卡、屏蔽关键词与作者',
              () => {
                this.stack.pushPathByName('settings_filter', new Object());
              }
            )
            this.QuickActionCard(
              'qa_engine',
              400,
              $r('sys.symbol.bolt'),
              '双引擎协议诊断与配置备份',
              '查看 Fast-Path / ArkWeb 命中统计、重置凭证与导出备份',
              () => {
                this.stack.pushPathByName('settings_engine', new Object());
              }
            )
            this.QuickActionCard(
              'qa_settings',
              470,
              $r('sys.symbol.gearshape'),
              '全部设置',
              '播放手势、9 级触感、隐私与开源说明',
              () => {
                this.stack.pushPathByName('settings', new Object());
              }
            )
          }
          .width('100%')

          if (this.douLoggedIn) {
            Row() {
              Text('退出当前抖音账号')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.err)
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .padding({ top: 13, bottom: 13 })
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
            .onClick(() => {
              this.logout();
            })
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
        const next: boolean = this.scroller.currentOffset().yOffset > 10;
        if (next !== this.scrolled) {
          this.scrolled = next;
        }
      })

      // 顶栏（右 -> 左错峰横扫）
      Row({ space: 10 }) {
        Text('我的')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
          .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)
          .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_LEFT_X : 0 })
          .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_LEFT_DELAY, this.motionMode) : null)

        Blank()

        Row() {
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.eye_slash'))
              .fontSize(14)
              .fontColor([this.incognitoMode ? Tokens.accent : Tokens.dim])
            Text(this.incognitoMode ? '无痕中' : '无痕')
              .fontSize(Tokens.fsCaption)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.incognitoMode ? Tokens.accent : Tokens.dim)
          }
          .padding({ left: 11, right: 11, top: 7, bottom: 7 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(this.incognitoMode ? Tokens.accentSoft : (this.hdsOn ? Color.Transparent : Tokens.surface))
          .backgroundEffect(this.incognitoMode ? { radius: 0, color: Color.Transparent } : Mat.glassEffect(this.hdsOn, false))
          .border(this.incognitoMode ? { width: 1, color: Tokens.accent } : Mat.glassRimBorder(this.hdsOn))
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            this.toggleIncognito();
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_PRIMARY_RIGHT_INNER_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_PRIMARY_RIGHT_INNER_DELAY, this.motionMode) : null)

        Row() {
          GlassSymbolButton({
            symbol: $r('sys.symbol.gearshape'),
            label: '设置',
            btnSize: 38,
            iconSize: 19,
            onTap: () => {
              this.stack.pushPathByName('settings', new Object());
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

  @Builder
  private QuickActionCard(
    key: string,
    fallbackDist: number,
    symbol: Resource,
    title: string,
    subtitle: string,
    onTap: () => void
  ) {
    Row({ space: 12 }) {
      VividSpinIcon({
        symbol: symbol,
        entered: this.cardsEntered,
        cardDelay: this.cardDelayOf(key, fallbackDist),
        glyphSize: 22,
        slotSize: 24
      })
      Column({ space: 3 }) {
        Text(title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
        Text(subtitle)
          .fontSize(11.5)
          .fontColor(Tokens.dim2)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(13)
        .fontColor([Tokens.dim2])
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
    .shadow(Mat.cardShadow(this.hdsOn))
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onAreaChange((_o: Area, n: Area) => {
      this.bloom.record(key, n);
    })
    .opacity(Motion.isFlagship(this.motionMode) ? (this.cardsEntered ? 1 : 0) : 1)
    .animation(this.cardsEntered
      ? Motion.bloomOpacityAnimByDist(this.distOf(key, fallbackDist), this.motionMode, Motion.BASE_DELAY_PRIMARY)
      : null)
    .scale({
      x: Motion.isFlagship(this.motionMode) && !this.cardsEntered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: Motion.isFlagship(this.motionMode) && !this.cardsEntered ? Motion.CARD_AXIS_SCALE_START : 1
    })
    .animation(this.cardsEntered
      ? Motion.bloomTransformAnimByDist(this.distOf(key, fallbackDist), this.motionMode, Motion.BASE_DELAY_PRIMARY)
      : null)
    .onClick(() => {
      Haptics.tap();
      onTap();
    })
  }
}
