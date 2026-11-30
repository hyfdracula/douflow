import { AppCtx } from './AppCtx';
import { Haptics } from './Haptics';
import { Motion } from './Motion';

/**
 * 全站轻提示出口：灵动档走顶层液态玻璃 Toast，经典档走原生 Toast。
 */
export class Toast {
  private static seq: number = 0;

  static ok(msg: string): void {
    Toast.dispatch(msg, 'ok', 1800);
  }

  static info(msg: string): void {
    Toast.dispatch(msg, 'info', 1900);
  }

  static err(msg: string): void {
    Haptics.error();
    Toast.dispatch(msg, 'err', 2600);
  }

  static show(msg: string, duration: number = 1800): void {
    Toast.dispatch(msg, 'info', duration);
  }

  private static dispatch(msg: string, kind: string, duration: number): void {
    if (Motion.isFlagship()) {
      Toast.seq += 1;
      AppStorage.setOrCreate('glassToastText', msg);
      AppStorage.setOrCreate('glassToastKind', kind);
      AppStorage.setOrCreate('glassToastDur', duration);
      AppStorage.setOrCreate('glassToastSeq', Toast.seq);
      return;
    }
    AppCtx.showToast(msg, duration);
  }
}
