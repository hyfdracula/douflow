import vibrator from '@ohos.vibrator';

/**
 * 9 级语义线性马达触感引擎：
 * 优先通过 vibrator.isSupportEffectSync（带内存缓存）调用原生预设波形，
 * 不支持时自动降级为多段时序脉冲，受全局触感开关控制。
 */
export class Haptics {
  static enabled: boolean = true;
  private static supportCache: Map<string, boolean> = new Map<string, boolean>();
  private static seq: number = 0;

  static tick(): void {
    Haptics.fire('haptic.clock.timer', [7], 'touch');
  }

  static tap(): void {
    Haptics.fire('haptic.effect.soft', [11], 'touch');
  }

  static toggle(isOn: boolean): void {
    if (isOn) {
      Haptics.fire('haptic.effect.sharp', [13], 'touch');
    } else {
      Haptics.fire('haptic.effect.soft', [8], 'touch');
    }
  }

  static soft(): void {
    Haptics.fire('haptic.effect.soft', [14], 'physicalFeedback');
  }

  static confirm(): void {
    Haptics.fire('haptic.effect.hard', [18], 'touch');
  }

  static success(): void {
    Haptics.fire('haptic.notice.success', [10, 55, 16], 'notification');
  }

  static warn(): void {
    Haptics.fire('haptic.notice.warning', [18, 65, 18], 'notification');
  }

  static error(): void {
    Haptics.fire('haptic.notice.fail', [14, 45, 14, 45, 22], 'notification');
  }

  static long(): void {
    Haptics.fire('haptic.effect.hard', [26], 'physicalFeedback');
  }

  private static isPresetSupported(effectId: string): boolean {
    const cached: boolean | undefined = Haptics.supportCache.get(effectId);
    if (cached !== undefined) {
      return cached;
    }
    let ok: boolean = false;
    try {
      ok = vibrator.isSupportEffectSync(effectId);
    } catch (_e) {
      ok = false;
    }
    Haptics.supportCache.set(effectId, ok);
    return ok;
  }

  private static fire(effectId: string, fallbackPattern: number[], usage: vibrator.Usage): void {
    if (!Haptics.enabled) {
      return;
    }
    const curSeq: number = ++Haptics.seq;
    if (Haptics.isPresetSupported(effectId)) {
      try {
        vibrator.startVibration(
          { type: 'preset', effectId: effectId, count: 1 },
          { id: 0, usage: usage }
        ).catch(() => {
          Haptics.supportCache.set(effectId, false);
          if (curSeq === Haptics.seq) {
            Haptics.firePattern(fallbackPattern, usage, curSeq);
          }
        });
        return;
      } catch (_e) {
        Haptics.supportCache.set(effectId, false);
      }
    }
    Haptics.firePattern(fallbackPattern, usage, curSeq);
  }

  private static firePattern(pattern: number[], usage: vibrator.Usage, seqId: number): void {
    if (!Haptics.enabled || pattern.length === 0) {
      return;
    }
    const triggerOnce = (ms: number): void => {
      try {
        vibrator.startVibration(
          { type: 'time', duration: ms },
          { id: 0, usage: usage }
        ).catch(() => {
        });
      } catch (_e) {
      }
    };
    triggerOnce(pattern[0]);
    let offset: number = pattern[0];
    for (let i: number = 1; i + 1 < pattern.length; i += 2) {
      offset += pattern[i];
      const dur: number = pattern[i + 1];
      setTimeout(() => {
        if (Haptics.enabled && seqId === Haptics.seq) {
          triggerOnce(dur);
        }
      }, offset);
      offset += dur;
    }
  }
}
