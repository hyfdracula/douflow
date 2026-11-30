import uiMaterial from '@ohos.arkui.uiMaterial';
import { hdsMaterial } from '@kit.UIDesignKit';
import { Tokens } from './Tokens';

/**
 * HarmonyOS 6 材质白名单与双皮肤引擎：
 * - systemMaterial(ImmersiveMaterial) 严格仅用于 titleBar / TabBar / bindPopup / bindSheet；
 * - 页面正文之上的悬浮胶囊、视频叠加控件、操作抽屉、评论输入栏统一使用 Rosen GPU .backgroundEffect；
 * - 实时支持深浅色、沉浸光感（液态玻璃）/ 经典实色双皮肤与三档玻璃质量。
 */
export class Mat {
  private static barCache: uiMaterial.Material | undefined = undefined;
  private static overlayCache: uiMaterial.Material | undefined = undefined;
  private static hwImmersive: boolean | undefined = undefined;
  private static hwMaterial: boolean | undefined = undefined;

  static invalidate(): void {
    Mat.barCache = undefined;
    Mat.overlayCache = undefined;
  }

  private static checkHwImmersive(): boolean {
    if (Mat.hwImmersive === undefined) {
      try {
        const types: hdsMaterial.MaterialType[] = hdsMaterial.getSystemMaterialTypes();
        Mat.hwImmersive = types.indexOf(hdsMaterial.MaterialType.IMMERSIVE) >= 0;
      } catch (_e) {
        Mat.hwImmersive = false;
      }
    }
    return Mat.hwImmersive === true;
  }

  static isNativeSupported(): boolean {
    if (Mat.hwMaterial === undefined) {
      try {
        Mat.hwMaterial = uiMaterial.isImmersiveMaterialSupported();
      } catch (_e) {
        Mat.hwMaterial = false;
      }
    }
    return Mat.hwMaterial === true;
  }

  static isImmersiveReady(): boolean {
    const v: boolean | undefined = AppStorage.get<boolean>('hdsOn');
    if (v === false) {
      return false;
    }
    return Mat.checkHwImmersive();
  }

  static empty(): uiMaterial.Material {
    return uiMaterial.Material.empty;
  }

  private static make(
    style: uiMaterial.ImmersiveStyle,
    tintColor: string,
    interactive: boolean,
    applyShadow: boolean,
    lightColor?: string
  ): uiMaterial.Material {
    try {
      const opts: uiMaterial.ImmersiveOptions = {
        style: style,
        materialColor: tintColor,
        applyShadow: applyShadow,
        interactive: interactive
      };
      if (lightColor !== undefined) {
        const light: uiMaterial.LightEffectOptions = { color: lightColor };
        opts.lightEffect = light;
      }
      return new uiMaterial.ImmersiveMaterial(opts);
    } catch (_e) {
      return uiMaterial.Material.empty;
    }
  }

  static bar(): uiMaterial.Material {
    if (Mat.barCache === undefined) {
      Mat.barCache = Mat.make(
        uiMaterial.ImmersiveStyle.REGULAR,
        Tokens.isDark ? '#8C121620' : '#A6FFFFFF',
        false,
        false,
        Tokens.isDark ? '#66FFFFFF' : '#CCFFFFFF'
      );
    }
    return Mat.barCache as uiMaterial.Material;
  }

  static overlay(glass: boolean): uiMaterial.Material {
    if (!glass || !Mat.isNativeSupported()) {
      return uiMaterial.Material.empty;
    }
    if (Mat.overlayCache === undefined) {
      Mat.overlayCache = Mat.make(
        uiMaterial.ImmersiveStyle.THIN,
        Tokens.isDark ? '#38141A26' : '#3BFFFFFF',
        false,
        true,
        Tokens.isDark ? '#73FFFFFF' : '#F2FFFFFF'
      );
    }
    return Mat.overlayCache as uiMaterial.Material;
  }

  /** 页面悬浮控件 Rosen GPU 实时玻璃材质 */
  static glassEffect(glass: boolean, dense: boolean = false): BackgroundEffectOptions {
    const q: string = AppStorage.get<string>('materialQuality') ?? 'exquisite';
    if (!glass || q === 'smooth') {
      const off: BackgroundEffectOptions = { radius: 0, color: Color.Transparent };
      return off;
    }
    const isSoft: boolean = q === 'soft';
    const opts: BackgroundEffectOptions = {
      radius: isSoft ? (dense ? 18 : 14) : (dense ? 30 : 22),
      saturation: isSoft ? (Tokens.isDark ? 1.18 : 1.12) : (Tokens.isDark ? 1.45 : 1.35),
      brightness: Tokens.isDark ? 0.96 : 1.02,
      color: dense
        ? (Tokens.isDark ? (isSoft ? '#88141A26' : '#6E141A26') : (isSoft ? '#A6FFFFFF' : '#85FFFFFF'))
        : (Tokens.isDark ? (isSoft ? '#5A161B26' : '#42161B26') : (isSoft ? '#78FFFFFF' : '#52FFFFFF')),
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  /** 沉浸暗场视频舞台之上的深色通透液态玻璃（悬浮按钮/倍速胶囊/顶栏频道胶囊） */
  static videoGlassEffect(glass: boolean, dense: boolean = false): BackgroundEffectOptions {
    const q: string = AppStorage.get<string>('materialQuality') ?? 'exquisite';
    if (!glass || q === 'smooth') {
      const off: BackgroundEffectOptions = { radius: 0, color: Color.Transparent };
      return off;
    }
    const isSoft: boolean = q === 'soft';
    const opts: BackgroundEffectOptions = {
      radius: isSoft ? (dense ? 16 : 12) : (dense ? 26 : 18),
      saturation: isSoft ? 1.16 : 1.38,
      brightness: 0.92,
      color: dense ? '#7810131C' : '#4D10131C',
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  /** 顶部滚动吸顶栏高密度磨砂（仅在列表滚动后触发，静止时完全通透无渐变遮罩） */
  static headerScrollGlass(glass: boolean): BackgroundEffectOptions {
    const q: string = AppStorage.get<string>('materialQuality') ?? 'exquisite';
    if (!glass || q === 'smooth') {
      const off: BackgroundEffectOptions = { radius: 0, color: Color.Transparent };
      return off;
    }
    const isSoft: boolean = q === 'soft';
    const opts: BackgroundEffectOptions = {
      radius: isSoft ? 22 : 34,
      saturation: isSoft ? 1.12 : (Tokens.isDark ? 1.35 : 1.25),
      brightness: Tokens.isDark ? 0.92 : 1.02,
      color: Tokens.isDark ? '#CC0B0D12' : '#DCF4F6F9',
      adaptiveColor: AdaptiveColor.DEFAULT,
      policy: BlurStyleActivePolicy.ALWAYS_ACTIVE
    };
    return opts;
  }

  static glassRimBorder(glass: boolean): BorderOptions {
    const b: BorderOptions = {
      width: 1,
      color: glass ? (Tokens.isDark ? '#4DFFFFFF' : '#CCFFFFFF') : Tokens.line
    };
    return b;
  }

  static videoRimBorder(glass: boolean): BorderOptions {
    const b: BorderOptions = {
      width: 0.8,
      color: glass ? '#38FFFFFF' : '#26FFFFFF'
    };
    return b;
  }

  static glassFloatShadow(glass: boolean): ShadowOptions {
    if (glass) {
      const s: ShadowOptions = {
        radius: 20,
        color: Tokens.isDark ? '#52000000' : '#1C1C2C4D',
        offsetX: 0,
        offsetY: 6
      };
      return s;
    }
    return Mat.floatShadow(false);
  }

  static cardBg(glass: boolean): string {
    return glass ? Tokens.glassStrong : Tokens.surface;
  }

  static cardBorderColor(glass: boolean): string {
    if (glass) {
      return Tokens.isDark ? '#2BFFFFFF' : '#BAFFFFFF';
    }
    return Tokens.line;
  }

  static cardBorder(glass: boolean): BorderOptions {
    const b: BorderOptions = {
      width: 1,
      color: Mat.cardBorderColor(glass)
    };
    return b;
  }

  static cardShadow(glass: boolean): ShadowOptions {
    if (glass) {
      const s: ShadowOptions = {
        radius: 16,
        color: Tokens.isDark ? '#38000000' : '#141C2C4D',
        offsetX: 0,
        offsetY: 5
      };
      return s;
    }
    const empty: ShadowOptions = { radius: 0, color: Color.Transparent };
    return empty;
  }

  static floatShadow(glass: boolean): ShadowOptions {
    if (glass) {
      const s: ShadowOptions = {
        radius: 24,
        color: Tokens.popShadow,
        offsetX: 0,
        offsetY: 8
      };
      return s;
    }
    const flat: ShadowOptions = {
      radius: 8,
      color: Tokens.isDark ? '#24000000' : '#10101828',
      offsetX: 0,
      offsetY: 2
    };
    return flat;
  }

  static floatBorderColor(glass: boolean): string {
    if (glass) {
      return Tokens.isDark ? '#47FFFFFF' : '#B8FFFFFF';
    }
    return Tokens.line;
  }

  static popupOpts(
    glass: boolean,
    builder: CustomBuilder,
    placement: Placement,
    offset: Position,
    onStateChange: (visible: boolean) => void,
    radius: number = 20,
    transition?: TransitionEffect
  ): CustomPopupOptions {
    const native: boolean = glass && Mat.isNativeSupported();
    const opts: CustomPopupOptions = {
      builder: builder,
      placement: placement,
      popupColor: glass
        ? (native ? Color.Transparent : (Tokens.isDark ? '#66141A26' : '#73FFFFFF'))
        : Tokens.surface,
      backgroundBlurStyle: glass
        ? (native ? BlurStyle.NONE : BlurStyle.COMPONENT_THIN)
        : BlurStyle.NONE,
      systemMaterial: native ? Mat.overlay(true) : uiMaterial.Material.empty,
      enableArrow: false,
      radius: radius,
      offset: offset,
      onStateChange: (e) => {
        onStateChange(e.isVisible);
      }
    };
    if (transition !== undefined) {
      opts.transition = transition;
    }
    return opts;
  }

  static sheetOpts(
    glass: boolean,
    height: SheetSize | Length,
    onDisappear?: () => void,
    showClose: boolean = false,
    dragBar: boolean = true
  ): SheetOptions {
    const native: boolean = glass && Mat.isNativeSupported();
    const opts: SheetOptions = {
      height: height,
      dragBar: dragBar,
      showClose: showClose,
      backgroundColor: glass
        ? (native ? Color.Transparent : (Tokens.isDark ? '#66141A26' : '#73FFFFFF'))
        : Tokens.surface,
      blurStyle: glass ? (native ? BlurStyle.NONE : BlurStyle.COMPONENT_THIN) : BlurStyle.NONE,
      maskColor: glass
        ? (Tokens.isDark ? '#2B000000' : '#140F172A')
        : (Tokens.isDark ? '#73000000' : '#400F172A'),
      borderWidth: 1,
      borderColor: glass ? Mat.floatBorderColor(true) : Tokens.line,
      systemMaterial: native ? Mat.overlay(true) : uiMaterial.Material.empty,
      onDisappear: onDisappear
    };
    return opts;
  }
}
