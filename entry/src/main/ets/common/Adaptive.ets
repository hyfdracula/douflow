import { display, window } from '@kit.ArkUI';
import { AppCtx } from './AppCtx';

export const BREAKPOINT_XS_END: number = 320;
export const BREAKPOINT_SM_END: number = 600;
export const BREAKPOINT_MD_END: number = 840;
export const BREAKPOINT_LG_END: number = 1440;

export type Breakpoint = 'xs' | 'sm' | 'md' | 'lg' | 'xl';
export type FoldState = 'folded' | 'half' | 'expanded';

export function breakpointOf(widthVp: number): Breakpoint {
  if (widthVp <= 0 || widthVp < BREAKPOINT_SM_END) {
    return widthVp > 0 && widthVp < BREAKPOINT_XS_END ? 'xs' : 'sm';
  }
  if (widthVp < BREAKPOINT_MD_END) {
    return 'md';
  }
  if (widthVp < BREAKPOINT_LG_END) {
    return 'lg';
  }
  return 'xl';
}

export function resolveGridColumns(widthVp: number, userCols: number): number {
  const safe: number = userCols === 1 ? 1 : (userCols === 3 ? 3 : 2);
  const bp: Breakpoint = breakpointOf(widthVp);
  if (bp === 'xs' || bp === 'sm') {
    return safe;
  }
  if (bp === 'md') {
    return safe === 1 ? 2 : (safe === 3 ? 4 : 3);
  }
  if (bp === 'lg') {
    return safe === 1 ? 2 : (safe === 3 ? 5 : 4);
  }
  return safe === 1 ? 3 : 5;
}

export function foldStateOf(status: number): FoldState {
  if (status <= 0) {
    return 'folded';
  }
  const axis: number = status >= 10 ? Math.floor(status / 10) : status;
  if (axis === 1) {
    return 'expanded';
  }
  if (axis === 3) {
    return 'half';
  }
  return 'folded';
}

export class Adaptive {
  private static boundWin: window.Window | null = null;
  private static sizeListening: boolean = false;
  private static foldListening: boolean = false;
  private static widthVp: number = 390;
  private static heightVp: number = 844;
  private static fold: FoldState = 'folded';

  private static readonly handleResize: (size: window.Size) => void = (size: window.Size): void => {
    Adaptive.updateFromPx(size.width, size.height);
  };

  private static readonly handleFold: (status: display.FoldStatus) => void = (status: display.FoldStatus): void => {
    Adaptive.fold = foldStateOf(status as number);
    Adaptive.publish();
  };

  private static updateFromPx(widthPx: number, heightPx: number): void {
    if (widthPx > 0) {
      const vp: number = Math.round(AppCtx.px2vp(widthPx));
      if (vp > 0) {
        Adaptive.widthVp = vp;
      }
    }
    if (heightPx > 0) {
      const vpH: number = Math.round(AppCtx.px2vp(heightPx));
      if (vpH > 0) {
        Adaptive.heightVp = vpH;
      }
    }
    Adaptive.publish();
  }

  private static publish(): void {
    const wide: boolean = Adaptive.widthVp >= BREAKPOINT_SM_END || Adaptive.fold === 'expanded';
    AppStorage.setOrCreate('winWidthVp', Adaptive.widthVp);
    AppStorage.setOrCreate('winHeightVp', Adaptive.heightVp);
    AppStorage.setOrCreate('foldState', Adaptive.fold);
    AppStorage.setOrCreate('wideScreen', wide);
  }

  static attach(win: window.Window): void {
    if (Adaptive.boundWin !== null && Adaptive.boundWin !== win && Adaptive.sizeListening) {
      try {
        Adaptive.boundWin.off('windowSizeChange', Adaptive.handleResize);
      } catch (_e) {
      }
      Adaptive.sizeListening = false;
    }
    Adaptive.boundWin = win;
    AppCtx.bindWindow(win);
    try {
      Adaptive.fold = display.isFoldable() ? foldStateOf(display.getFoldStatus() as number) : 'folded';
    } catch (_e) {
      Adaptive.fold = 'folded';
    }
    try {
      const rect = win.getWindowProperties().windowRect;
      if (rect !== undefined) {
        Adaptive.updateFromPx(rect.width, rect.height);
      } else {
        Adaptive.publish();
      }
    } catch (_e) {
      Adaptive.publish();
    }
    if (!Adaptive.sizeListening) {
      try {
        win.on('windowSizeChange', Adaptive.handleResize);
        Adaptive.sizeListening = true;
      } catch (_e) {
      }
    }
    if (!Adaptive.foldListening) {
      try {
        if (display.isFoldable()) {
          display.on('foldStatusChange', Adaptive.handleFold);
          Adaptive.foldListening = true;
        }
      } catch (_e) {
      }
    }
  }

  static detach(): void {
    if (Adaptive.boundWin !== null && Adaptive.sizeListening) {
      try {
        Adaptive.boundWin.off('windowSizeChange', Adaptive.handleResize);
      } catch (_e) {
      }
      Adaptive.sizeListening = false;
    }
    if (Adaptive.foldListening) {
      try {
        display.off('foldStatusChange', Adaptive.handleFold);
      } catch (_e) {
      }
      Adaptive.foldListening = false;
    }
    Adaptive.boundWin = null;
  }
}
