import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { KeyboardAvoidMode, UIContext, window } from '@kit.ArkUI';
import { AppCtx } from './AppCtx';

const INSET_PREF_STORE: string = 'douflow_cfg';

/**
 * 窗口安全区、系统栏前景色、屏幕常亮与引用计数软键盘 GPU 避让管理。
 */
export class SafeArea {
  private static mainWin: window.Window | null = null;
  private static avoidBound: boolean = false;
  private static kbBound: boolean = false;
  private static kbNoneRefCount: number = 0;
  private static hasPendingBar: boolean = false;
  private static lastDark: boolean = false;
  private static lastBg: string = '#0B0D12';
  private static barApplied: boolean = false;
  private static appliedBarDark: boolean = false;
  private static appliedBarBg: string = '';

  static preloadSavedInsets(ctx: common.UIAbilityContext): void {
    try {
      const p: preferences.Preferences = preferences.getPreferencesSync(ctx, { name: INSET_PREF_STORE });
      const topRaw: number = Number(p.getSync('lastTopInset', '0') as string);
      const botRaw: number = Number(p.getSync('lastBottomInset', '0') as string);
      if (Number.isFinite(topRaw) && topRaw >= 28 && topRaw <= 72) {
        AppStorage.setOrCreate('topInset', Math.ceil(topRaw));
      }
      if (Number.isFinite(botRaw) && botRaw >= 12 && botRaw <= 44) {
        AppStorage.setOrCreate('bottomInset', Math.ceil(botRaw));
      }
    } catch (_e) {
    }
  }

  private static persistInsets(topVp: number, bottomVp: number): void {
    try {
      const ctx: common.UIAbilityContext | null = AppCtx.abilityOrNull();
      if (ctx === null) {
        return;
      }
      const p: preferences.Preferences = preferences.getPreferencesSync(ctx, { name: INSET_PREF_STORE });
      const prevTop: string = p.getSync('lastTopInset', '') as string;
      const prevBot: string = p.getSync('lastBottomInset', '') as string;
      const nextTop: string = String(topVp);
      const nextBot: string = String(bottomVp);
      if (prevTop !== nextTop || prevBot !== nextBot) {
        p.putSync('lastTopInset', nextTop);
        p.putSync('lastBottomInset', nextBot);
        void p.flush();
      }
    } catch (_e) {
    }
  }

  private static readonly onAvoidChange: (opts: window.AvoidAreaOptions) => void =
    (opts: window.AvoidAreaOptions): void => {
      if (SafeArea.mainWin === null) {
        return;
      }
      if (opts.type === window.AvoidAreaType.TYPE_SYSTEM ||
        opts.type === window.AvoidAreaType.TYPE_CUTOUT ||
        opts.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR) {
        SafeArea.refreshInsets(SafeArea.mainWin);
      }
    };

  private static readonly onKbHeightChange: (heightPx: number) => void = (heightPx: number): void => {
    const vp: number = heightPx > 0 ? SafeArea.toVp(SafeArea.mainWin, heightPx) : 0;
    AppStorage.setOrCreate('kbHeightVp', vp);
  };

  private static toVp(win: window.Window | null, px: number): number {
    if (px <= 0) {
      return 0;
    }
    if (win !== null) {
      try {
        const uiCtx: UIContext = win.getUIContext();
        if (uiCtx !== undefined && uiCtx !== null) {
          const v: number = uiCtx.px2vp(px);
          if (Number.isFinite(v) && v > 0) {
            return Math.ceil(v);
          }
        }
      } catch (_e) {
      }
    }
    const fallback: number = AppCtx.px2vp(px);
    return fallback > 0 ? Math.ceil(fallback) : Math.ceil(px / 3.25);
  }

  private static topPxOf(win: window.Window, kind: window.AvoidAreaType): number {
    try {
      const area: window.AvoidArea = win.getWindowAvoidArea(kind);
      if (area === undefined || area.topRect === undefined || area.topRect.height <= 0) {
        return 0;
      }
      return area.topRect.top + area.topRect.height;
    } catch (_e) {
      return 0;
    }
  }

  private static bottomPxOf(win: window.Window, kind: window.AvoidAreaType): number {
    try {
      const area: window.AvoidArea = win.getWindowAvoidArea(kind);
      if (area === undefined || area.bottomRect === undefined || area.bottomRect.height <= 0) {
        return 0;
      }
      return area.bottomRect.height;
    } catch (_e) {
      return 0;
    }
  }

  static refreshInsets(win: window.Window): void {
    const sysTop: number = SafeArea.topPxOf(win, window.AvoidAreaType.TYPE_SYSTEM);
    const cutTop: number = SafeArea.topPxOf(win, window.AvoidAreaType.TYPE_CUTOUT);
    const rawTop: number = SafeArea.toVp(win, Math.max(sysTop, cutTop));
    const topVp: number = rawTop <= 0 ? 40 : Math.min(72, Math.max(28, Math.ceil(rawTop)));

    const sysBot: number = SafeArea.bottomPxOf(win, window.AvoidAreaType.TYPE_SYSTEM);
    const navBot: number = SafeArea.bottomPxOf(win, window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
    const rawBot: number = SafeArea.toVp(win, Math.max(sysBot, navBot));
    const botVp: number = rawBot <= 0 ? 20 : Math.min(44, Math.max(12, Math.ceil(rawBot)));

    AppStorage.setOrCreate('topInset', topVp);
    AppStorage.setOrCreate('bottomInset', botVp);
    SafeArea.persistInsets(topVp, botVp);
  }

  static attach(win: window.Window): void {
    if (SafeArea.mainWin !== null && SafeArea.mainWin !== win) {
      if (SafeArea.avoidBound) {
        try {
          SafeArea.mainWin.off('avoidAreaChange', SafeArea.onAvoidChange);
        } catch (_e) {
        }
        SafeArea.avoidBound = false;
      }
      if (SafeArea.kbBound) {
        try {
          SafeArea.mainWin.off('keyboardHeightChange', SafeArea.onKbHeightChange);
        } catch (_e) {
        }
        SafeArea.kbBound = false;
      }
    }
    SafeArea.mainWin = win;
    SafeArea.refreshInsets(win);
    if (!SafeArea.avoidBound) {
      try {
        win.on('avoidAreaChange', SafeArea.onAvoidChange);
        SafeArea.avoidBound = true;
      } catch (_e) {
      }
    }
    if (!SafeArea.kbBound) {
      try {
        win.on('keyboardHeightChange', SafeArea.onKbHeightChange);
        SafeArea.kbBound = true;
      } catch (_e) {
      }
    }
    if (SafeArea.hasPendingBar) {
      SafeArea.syncSystemBar(SafeArea.lastDark, SafeArea.lastBg);
    }
  }

  static detach(): void {
    if (SafeArea.mainWin !== null) {
      if (SafeArea.avoidBound) {
        try {
          SafeArea.mainWin.off('avoidAreaChange', SafeArea.onAvoidChange);
        } catch (_e) {
        }
        SafeArea.avoidBound = false;
      }
      if (SafeArea.kbBound) {
        try {
          SafeArea.mainWin.off('keyboardHeightChange', SafeArea.onKbHeightChange);
        } catch (_e) {
        }
        SafeArea.kbBound = false;
      }
    }
    SafeArea.barApplied = false;
    SafeArea.mainWin = null;
  }

  static syncSystemBar(dark: boolean, bg: string = ''): void {
    void SafeArea.syncSystemBarAsync(dark, bg);
  }

  static async syncSystemBarAsync(dark: boolean, bg: string = ''): Promise<void> {
    SafeArea.lastDark = dark;
    if (bg !== '') {
      SafeArea.lastBg = bg;
    }
    SafeArea.hasPendingBar = true;
    if (SafeArea.mainWin === null) {
      return;
    }
    if (SafeArea.barApplied && SafeArea.appliedBarDark === dark && SafeArea.appliedBarBg === SafeArea.lastBg) {
      return;
    }
    SafeArea.barApplied = true;
    SafeArea.appliedBarDark = dark;
    SafeArea.appliedBarBg = SafeArea.lastBg;
    const contentColor: string = dark ? '#F2F4F8' : '#18191C';
    const props: window.SystemBarProperties = {
      statusBarColor: '#00000000',
      statusBarContentColor: contentColor,
      isStatusBarLightIcon: dark,
      navigationBarColor: '#00000000',
      navigationBarContentColor: contentColor,
      isNavigationBarLightIcon: dark
    };
    try {
      await SafeArea.mainWin.setWindowSystemBarProperties(props);
    } catch (_e) {
      SafeArea.barApplied = false;
    }
  }

  static async setKeepScreenOn(on: boolean): Promise<void> {
    if (SafeArea.mainWin === null) {
      return;
    }
    try {
      await SafeArea.mainWin.setWindowKeepScreenOn(on);
    } catch (_e) {
    }
  }

  static setKeyboardResize(win: window.Window): void {
    if (SafeArea.kbNoneRefCount > 0) {
      return;
    }
    try {
      win.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
    } catch (_e) {
    }
  }

  /** 引用计数式托管 KeyboardAvoidMode.NONE，供评论输入流 1:1 GPU 耦合使用 */
  static acquireKeyboardNone(): void {
    SafeArea.kbNoneRefCount += 1;
    if (SafeArea.mainWin === null) {
      return;
    }
    try {
      SafeArea.mainWin.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.NONE);
    } catch (_e) {
    }
  }

  static releaseKeyboardNone(): void {
    if (SafeArea.kbNoneRefCount > 0) {
      SafeArea.kbNoneRefCount -= 1;
    }
    if (SafeArea.kbNoneRefCount === 0 && SafeArea.mainWin !== null) {
      try {
        SafeArea.mainWin.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
      } catch (_e) {
      }
    }
  }
}
