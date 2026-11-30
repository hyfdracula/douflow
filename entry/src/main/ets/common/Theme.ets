import { ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { AppCtx } from './AppCtx';
import { Mat } from './Mat';
import { SafeArea } from './SafeArea';
import { Tokens } from './Tokens';

export const THEME_AUTO: string = 'auto';
export const THEME_DARK: string = 'dark';
export const THEME_LIGHT: string = 'light';

let applyingColorMode: boolean = false;
let hasAppliedTheme: boolean = false;
let lastAppliedMode: string = '';
let lastAppliedDark: boolean = false;
let lastAppliedColorMode: ConfigurationConstant.ColorMode = ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
let hasAppliedColorMode: boolean = false;

export function markThemeTransition(durationMs: number = 1100): void {
  AppStorage.setOrCreate('themeSuppressUntil', Date.now() + durationMs);
}

export function bumpThemeRevNow(): void {
  const rev: number = AppStorage.get<number>('themeRev') ?? 0;
  AppStorage.setOrCreate('themeRev', rev + 1);
}

export function isApplyingColorMode(): boolean {
  return applyingColorMode;
}

export function normalizeThemeMode(raw: string): string {
  if (raw === THEME_DARK || raw === THEME_LIGHT || raw === THEME_AUTO) {
    return raw;
  }
  return THEME_AUTO;
}

export function resolveDark(mode: string, systemDark: boolean): boolean {
  if (mode === THEME_DARK) {
    return true;
  }
  if (mode === THEME_LIGHT) {
    return false;
  }
  return systemDark;
}

export function applyAccentColor(accentId: string): void {
  Tokens.applyAccent(accentId);
  AppStorage.setOrCreate('accentId', Tokens.accentId);
  AppStorage.setOrCreate('accentColor', Tokens.accent);
  const rev: number = AppStorage.get<number>('accentRev') ?? 0;
  AppStorage.setOrCreate('accentRev', rev + 1);
}

export function applyTheme(
  modeIn: string,
  systemDarkIn: boolean,
  trustSystemDark: boolean = false,
  deferRevBump: boolean = false
): boolean {
  const mode: string = normalizeThemeMode(modeIn);
  AppStorage.setOrCreate('themeMode', mode);
  let effectiveSysDark: boolean = systemDarkIn;
  let colorModeChanged: boolean = false;

  try {
    const ctx = AppCtx.abilityOrNull();
    if (ctx !== null) {
      const targetMode: ConfigurationConstant.ColorMode = mode === THEME_AUTO
        ? ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET
        : (mode === THEME_DARK
          ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK
          : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      if (!hasAppliedColorMode || targetMode !== lastAppliedColorMode) {
        applyingColorMode = true;
        try {
          ctx.getApplicationContext().setColorMode(targetMode);
          hasAppliedColorMode = true;
          lastAppliedColorMode = targetMode;
          colorModeChanged = true;
        } finally {
          applyingColorMode = false;
        }
      }
      if (mode === THEME_AUTO && !trustSystemDark && !colorModeChanged &&
        ctx.config !== undefined && ctx.config.colorMode !== undefined) {
        if (ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK ||
          ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT) {
          effectiveSysDark = ctx.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
          AppStorage.setOrCreate('sysDark', effectiveSysDark);
        }
      }
    }
  } catch (_e) {
    applyingColorMode = false;
  }

  const prevDark: boolean | undefined = AppStorage.get<boolean>('themeDark');
  const dark: boolean = resolveDark(mode, effectiveSysDark);
  if (hasAppliedTheme && mode === lastAppliedMode && dark === lastAppliedDark && prevDark === dark) {
    return false;
  }
  const darkChanged: boolean = prevDark !== undefined && prevDark !== dark;
  hasAppliedTheme = true;
  lastAppliedMode = mode;
  lastAppliedDark = dark;

  Tokens.applyDark(dark);
  Mat.invalidate();
  SafeArea.syncSystemBar(dark, Tokens.bg);
  AppStorage.setOrCreate('themeBg', Tokens.bg);
  AppStorage.setOrCreate('themeDark', dark);
  AppStorage.setOrCreate('accentColor', Tokens.accent);
  try {
    const win: window.Window | null = AppCtx.windowOrNull();
    if (win !== null) {
      win.setWindowBackgroundColor(Tokens.bg);
    }
  } catch (_e) {
  }
  if (darkChanged && !deferRevBump) {
    bumpThemeRevNow();
  }
  return darkChanged;
}
