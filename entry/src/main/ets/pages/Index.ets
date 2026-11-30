import { image } from '@kit.ImageKit';
import { Configuration } from '@kit.AbilityKit';
import ConfigurationConstant from '@ohos.app.ability.ConfigurationConstant';
import { AppCtx } from '../common/AppCtx';
import { Format, ParsedDouyinLink } from '../common/Format';
import { GlassToastHost } from '../common/GlassToastHost';
import { Haptics } from '../common/Haptics';
import { Motion, MOTION_VIVID } from '../common/Motion';
import { applyTheme, bumpThemeRevNow, markThemeTransition, resolveDark, THEME_AUTO } from '../common/Theme';
import { Toast } from '../common/Toast';
import { Tokens } from '../common/Tokens';
import {
  LiveRoomRouteParam,
  MixRouteParam,
  SearchRouteParam,
  UserProfileRouteParam,
  VideoDetailRouteParam
} from '../common/Types';
import { DouHttp } from '../core/net/DouHttp';
import { DouWebBridgeHost } from '../core/net/DouWebBridge';
import { PrefsStore } from '../core/storage/PrefsStore';
import { VideoDetailPage } from '../feature/discover/VideoDetailPage';
import { LoginPage } from '../feature/mine/LoginPage';
import { HistoryPage, LinkParserPage, LocalFavoritesPage, SavedMediaPage } from '../feature/mine/MineSubPages';
import { LiveRoomPage } from '../feature/profile/LiveRoomPage';
import { MixDetailPage, UserProfilePage } from '../feature/profile/UserProfilePage';
import { SearchPage } from '../feature/search/SearchPage';
import { SettingsPage } from '../feature/settings/SettingsPage';
import {
  SettingsAppearancePage,
  SettingsEnginePage,
  SettingsFilterPage,
  SettingsPlayerPage
} from '../feature/settings/SettingsSubPages';
import { ShellPage } from '../feature/shell/ShellPage';

/**
 * DouFlow 根页面：
 * - 承载全站 Navigation 路由栈；
 * - 4 帧 GPU 快照深浅主题无缝溶解幕布（componentSnapshot.getSync，零闪烁零反色保路由栈）；
 * - 顶层全透传液态玻璃 Toast 宿主与全屏 geometryTransition 大图浏览器；
 * - 挂载 1x1 后台隐形 ArkWeb 身份铸造与官方 bdms 护航宿主。
 */
@Entry
@Component
struct Index {
  @Provide('stack') stack: NavPathStack = new NavPathStack();
  @StorageLink('themeBg') themeBg: string = Tokens.bg;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('themeRev') themeRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('bigImg') bigImg: string = '';
  @StorageLink('bigImgGeoId') bigImgGeoId: string = '';
  @StorageLink('sysConfigTick') @Watch('onSysConfigTick') sysConfigTick: number = 0;
  @StorageLink('themeReq') @Watch('onThemeReq') themeReq: string = '';
  @StorageLink('incomingDouyinLink') @Watch('onIncomingLink') incomingDouyinLink: string = '';
  @StorageLink('needVerifyNoticeTick') @Watch('onVerifyNotice') needVerifyNoticeTick: number = 0;
  @StorageLink('webBridgeActive') webBridgeActive: boolean = false;

  @State private themeMode: string = THEME_AUTO;
  @State private themeVeilOn: boolean = false;
  @State private themeVeilOpacity: number = 0;
  @State private themeVeilSnap: image.PixelMap | null = null;
  @State private themeVeilBg: string = Tokens.bg;

  private themeSwapSeq: number = 0;
  private themeSwapTimers: number[] = [];

  aboutToAppear(): void {
    this.themeMode = PrefsStore.settings().themeMode;
    void this.consumeIncomingLink();
  }

  aboutToDisappear(): void {
    this.clearThemeSwapTimers();
    this.releaseThemeSnap();
  }

  onPageShow(): void {
    this.reconcileSystemTheme();
    void this.consumeIncomingLink();
  }

  private systemDark(): boolean {
    return AppStorage.get<boolean>('sysDark') === true;
  }

  private clearThemeSwapTimers(): void {
    for (let i: number = 0; i < this.themeSwapTimers.length; i++) {
      clearTimeout(this.themeSwapTimers[i]);
    }
    this.themeSwapTimers = [];
  }

  private releaseThemeSnap(): void {
    if (this.themeVeilSnap !== null) {
      const old: image.PixelMap = this.themeVeilSnap;
      this.themeVeilSnap = null;
      try {
        void old.release();
      } catch (_e) {
      }
    }
  }

  /** 深浅主题全屏 GPU 快照 4 帧平滑溶解（零闪烁、零反色、保路由栈与防入场重播） */
  private performThemeSwitch(mode: string, sysDark: boolean, trustSysDark: boolean): void {
    this.themeMode = mode;
    const prevDark: boolean = Tokens.isDark;
    const prevBg: string = Tokens.bg;
    const nextDark: boolean = resolveDark(mode, sysDark);
    if (nextDark === prevDark) {
      applyTheme(mode, sysDark, trustSysDark, false);
      return;
    }
    this.themeSwapSeq += 1;
    const seq: number = this.themeSwapSeq;
    this.clearThemeSwapTimers();
    this.releaseThemeSnap();
    this.themeVeilBg = prevBg;
    try {
      this.themeVeilSnap = this.getUIContext().getComponentSnapshot().getSync('douflow_theme_root', {
        waitUntilRenderFinished: false
      });
    } catch (_e) {
      this.themeVeilSnap = null;
    }
    this.themeVeilOpacity = 1;
    this.themeVeilOn = true;
    markThemeTransition(1100);

    const t1: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      applyTheme(mode, sysDark, trustSysDark, true);
    }, 16);
    this.themeSwapTimers.push(t1);

    const t2: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      bumpThemeRevNow();
    }, 76);
    this.themeSwapTimers.push(t2);

    const t3: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      try {
        this.getUIContext().animateTo({ duration: 260, curve: Curve.EaseInOut }, () => {
          this.themeVeilOpacity = 0;
        });
      } catch (_e) {
        this.themeVeilOpacity = 0;
      }
    }, 140);
    this.themeSwapTimers.push(t3);

    const t4: number = setTimeout(() => {
      if (seq !== this.themeSwapSeq) {
        return;
      }
      this.themeVeilOn = false;
      this.themeVeilOpacity = 0;
      this.releaseThemeSnap();
    }, 430);
    this.themeSwapTimers.push(t4);
  }

  private onSysConfigTick(): void {
    if (this.themeMode !== THEME_AUTO) {
      return;
    }
    const sysDarkNow: boolean = this.systemDark();
    if (resolveDark(this.themeMode, sysDarkNow) !== Tokens.isDark) {
      this.performThemeSwitch(this.themeMode, sysDarkNow, true);
    }
  }

  private reconcileSystemTheme(): void {
    if (this.themeMode !== THEME_AUTO) {
      return;
    }
    try {
      const cfg: Configuration = AppCtx.ability().config;
      if (cfg.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
        cfg.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
        const isDark: boolean = cfg.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
        AppStorage.setOrCreate('sysDark', isDark);
        if (isDark !== Tokens.isDark) {
          this.performThemeSwitch(this.themeMode, isDark, true);
        }
      }
    } catch (_e) {
    }
  }

  private onThemeReq(): void {
    const raw: string = this.themeReq;
    if (raw === '') {
      return;
    }
    const bar: number = raw.indexOf('|');
    const mode: string = bar > 0 ? raw.substring(0, bar) : raw;
    if (mode !== '') {
      this.performThemeSwitch(mode, this.systemDark(), false);
    }
  }

  private onVerifyNotice(): void {
    if (this.needVerifyNoticeTick > 0) {
      Toast.info('抖音触发安全验证，可在「我的 - 登录抖音」内完成一次滑块验证');
    }
  }

  private onIncomingLink(): void {
    void this.consumeIncomingLink();
  }

  private async consumeIncomingLink(): Promise<void> {
    const raw: string = this.incomingDouyinLink;
    if (raw === '') {
      return;
    }
    this.incomingDouyinLink = '';
    const bar: number = raw.lastIndexOf('|');
    const urlStr: string = bar > 0 ? raw.substring(0, bar) : raw;
    const parsed: ParsedDouyinLink = Format.parseDouyinInput(urlStr);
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
      const vp: VideoDetailRouteParam = { items: [], startIndex: 0, awemeId: awemeId, title: '外部直达' };
      this.stack.pushPathByName('video_detail', vp);
    }
  }

  private closeBigImg(): void {
    Haptics.soft();
    this.getUIContext().animateTo(Motion.flagshipSpring(), () => {
      this.bigImg = '';
      this.bigImgGeoId = '';
    });
  }

  @Builder
  pageMap(name: string, param: Object) {
    if (name === 'video_detail') {
      VideoDetailPage({ param: param as VideoDetailRouteParam })
    } else if (name === 'search') {
      SearchPage({ initialKeyword: param !== null && param !== undefined ? ((param as SearchRouteParam).initialKeyword ?? '') : '' })
    } else if (name === 'user_profile') {
      UserProfilePage({ param: param as UserProfileRouteParam })
    } else if (name === 'mix_detail') {
      MixDetailPage({ param: param as MixRouteParam })
    } else if (name === 'live_room') {
      LiveRoomPage({ param: param as LiveRoomRouteParam })
    } else if (name === 'login') {
      LoginPage()
    } else if (name === 'history') {
      HistoryPage()
    } else if (name === 'local_favs') {
      LocalFavoritesPage()
    } else if (name === 'saved_media') {
      SavedMediaPage()
    } else if (name === 'link_parser') {
      LinkParserPage()
    } else if (name === 'settings') {
      SettingsPage()
    } else if (name === 'settings_appearance') {
      SettingsAppearancePage()
    } else if (name === 'settings_player') {
      SettingsPlayerPage()
    } else if (name === 'settings_filter') {
      SettingsFilterPage()
    } else if (name === 'settings_engine') {
      SettingsEnginePage()
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      // 1. 按需挂载的 1x1 隐形 ArkWeb 身份铸造与官方 bdms 签名宿主（常态卸载零内存开销）
      if (this.webBridgeActive) {
        DouWebBridgeHost()
      }

      // 2. 全站 Navigation 主路由栈
      Navigation(this.stack) {
        Stack() {
          ForEach([this.themeRev], (_rev: number) => {
            ShellPage()
          }, (rev: number) => 'shell_' + rev)
        }
        .width('100%')
        .height('100%')
      }
      .id('douflow_nav_root')
      .navDestination(this.pageMap)
      .mode(NavigationMode.Stack)
      .hideTitleBar(true)
      .hideToolBar(true)
      .backgroundColor(this.themeBg)
      .width('100%')
      .height('100%')

      // 3. 深浅主题 4 帧 GPU 快照无缝溶解幕布
      if (this.themeVeilOn) {
        Stack() {
          if (this.themeVeilSnap !== null) {
            Image(this.themeVeilSnap)
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Fill)
              .syncLoad(true)
          } else {
            Row()
              .width('100%')
              .height('100%')
              .backgroundColor(this.themeVeilBg)
          }
        }
        .width('100%')
        .height('100%')
        .opacity(this.themeVeilOpacity)
        .hitTestBehavior(HitTestMode.None)
      }

      // 4. 顶层液态玻璃弹簧 Toast 宿主
      Row() {
        GlassToastHost()
      }
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)

      // 5. 全屏一镜到底大图查看器
      if (this.bigImg !== '') {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width('100%')
            .height('100%')
            .backgroundColor('#F2000000')
            .transition(TransitionEffect.OPACITY.animation({ duration: Motion.fade, curve: Motion.std }))
          Image(this.bigImg)
            .width('100%')
            .objectFit(ImageFit.Contain)
            .geometryTransition(Motion.geoId(this.bigImgGeoId), { follow: false })
        }
        .width('100%')
        .height('100%')
        .onClick(() => {
          this.closeBigImg();
        })
      }
    }
    .id('douflow_theme_root')
    .width('100%')
    .height('100%')
    .backgroundColor(this.themeBg)
  }
}
