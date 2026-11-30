import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { Adaptive } from '../common/Adaptive';
import { AppCtx } from '../common/AppCtx';
import { Format, ParsedDouyinLink } from '../common/Format';
import { SafeArea } from '../common/SafeArea';
import { applyAccentColor, applyTheme, isApplyingColorMode, THEME_AUTO } from '../common/Theme';
import { Tokens } from '../common/Tokens';
import { DouHttp } from '../core/net/DouHttp';
import { AppSettings, PrefsStore } from '../core/storage/PrefsStore';

const TAG: string = 'DouFlow';

export default class EntryAbility extends UIAbility {
  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(0x0000, TAG, 'EntryAbility onCreate');
    AppCtx.bindAbility(this.context);
    PrefsStore.init(this.context);
    DouHttp.init();
    const cfg: AppSettings = PrefsStore.settings();
    PrefsStore.syncRuntimeAppStorage(cfg);
    applyAccentColor(cfg.accentId);

    if (this.context.config !== undefined && this.context.config.colorMode !== undefined) {
      AppStorage.setOrCreate(
        'sysDark',
        this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK
      );
    }
    this.handleIncomingWant(want);
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.handleIncomingWant(want);
  }

  onForeground(): void {
    AppStorage.setOrCreate('appForegroundTick', Date.now());
  }

  onBackground(): void {
    AppStorage.setOrCreate('appBackgroundTick', Date.now());
  }

  /**
   * 关键避坑：onConfigurationUpdate 回调触发瞬间，this.context.config.colorMode 仍可能滞后为旧值，
   * 严格读取 newConfig.colorMode 并通过 isApplyingColorMode() 防止递归覆写。
   */
  onConfigurationUpdate(newConfig: Configuration): void {
    const mode: string = AppStorage.get<string>('themeMode') ?? THEME_AUTO;
    if (isApplyingColorMode() || mode !== THEME_AUTO) {
      return;
    }
    if (newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
      newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
      const isDark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      AppStorage.setOrCreate('sysDark', isDark);
      AppStorage.setOrCreate('sysConfigTick', Date.now());
    }
  }

  private handleIncomingWant(want: Want): void {
    const uri: string = want.uri !== undefined ? want.uri : '';
    if (uri === '') {
      return;
    }
    const parsed: ParsedDouyinLink = Format.parseDouyinInput(uri);
    if (parsed.kind !== 'none') {
      AppStorage.setOrCreate('incomingDouyinLink', parsed.rawUrl + '|' + Date.now());
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    AppCtx.bindAbility(this.context);
    void this.setupWindowAndLoad(windowStage);
  }

  /** 冷启动首帧零微闪：loadContent 前异步落定全屏、持久化安全区默认值与幂等主题色 */
  private async setupWindowAndLoad(windowStage: window.WindowStage): Promise<void> {
    try {
      const win: window.Window = windowStage.getMainWindowSync();
      AppCtx.bindWindow(win);
      SafeArea.preloadSavedInsets(this.context);

      const sysDark: boolean = AppStorage.get<boolean>('sysDark') === true;
      const cfg: AppSettings = PrefsStore.settings();
      applyAccentColor(cfg.accentId);
      applyTheme(cfg.themeMode, sysDark);
      try {
        win.setWindowBackgroundColor('#0B0D12');
      } catch (_e) {
      }
      SafeArea.attach(win);

      const initTasks: Array<Promise<void>> = [
        win.setWindowLayoutFullScreen(true).catch((e: BusinessError) => {
          hilog.error(0x0000, TAG, 'layoutFullScreen failed: %{public}s', JSON.stringify(e));
        }),
        win.setWindowSystemBarEnable(['status']).catch((e: BusinessError) => {
          hilog.error(0x0000, TAG, 'barEnable failed: %{public}s', JSON.stringify(e));
        }),
        SafeArea.syncSystemBarAsync(true, '#0B0D12')
      ];
      await Promise.all(initTasks);
      SafeArea.refreshInsets(win);
      Adaptive.attach(win);

      windowStage.loadContent('pages/Index', (err) => {
        if (err.code) {
          hilog.error(0x0000, TAG, 'loadContent failed: %{public}s', JSON.stringify(err));
          return;
        }
        AppCtx.bindWindow(win);
        SafeArea.attach(win);
        Adaptive.attach(win);
        SafeArea.setKeyboardResize(win);
      });
    } catch (err) {
      hilog.error(0x0000, TAG, 'window setup failed: %{public}s', JSON.stringify(err));
    }
  }

  onDestroy(): void {
    Adaptive.detach();
    SafeArea.detach();
    AppCtx.clearWindow();
    hilog.info(0x0000, TAG, 'EntryAbility onDestroy');
  }
}
