import { Motion, MOTION_VIVID } from './Motion';
import { Tokens } from './Tokens';

let glowRoundCounter: number = 0;

/**
 * 纯主题色无底块图标二段式 180° 欠阻尼弹簧旋正组件：
 * - 第一拍（cardDelay + 64ms）：opacity 0->1 (95ms std) + scale 0.14->1.0 (iconFlyScaleSpring)；
 * - 第二拍（cardDelay + 88ms）：绕 Z 轴 +180° -> 0° (iconFlyRotateSpring)。
 */
@Component
export struct VividSpinIcon {
  symbol: Resource = $r('sys.symbol.star');
  @Prop entered: boolean = true;
  @Prop cardDelay: number = 0;
  @Prop glyphSize: number = 22;
  @Prop slotSize: number = 24;
  @Prop danger: boolean = false;
  @Prop customColor: string = '';

  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  private tintColor(): string {
    if (this.customColor !== '') {
      return this.customColor;
    }
    return this.danger ? Tokens.err : Tokens.accent;
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      SymbolGlyph(this.symbol)
        .fontSize(this.glyphSize)
        .fontColor([this.tintColor()])
        .opacity(Motion.isFlagship(this.motionMode) ? (this.entered ? 1 : 0) : 1)
        .animation(this.entered ? Motion.iconOpacityAnim(this.cardDelay, this.motionMode) : null)
        .scale({
          x: Motion.isFlagship(this.motionMode) ? (this.entered ? 1 : 0.14) : 1,
          y: Motion.isFlagship(this.motionMode) ? (this.entered ? 1 : 0.14) : 1
        })
        .animation(this.entered ? Motion.iconScaleAnim(this.cardDelay, this.motionMode) : null)
        .rotate({
          z: 1,
          angle: Motion.isFlagship(this.motionMode) ? (this.entered ? 0 : 180) : 0
        })
        .animation(this.entered ? Motion.iconRotateAnim(this.cardDelay, this.motionMode) : null)
    }
    .width(this.slotSize)
    .height(this.slotSize)
    .flexShrink(0)
  }
}

/**
 * 5 变体液态流光层（仅在运行态/加载解析态挂载，卸载自动停帧释放 GPU 资源）。
 */
@Component
export struct AiFlowGlow {
  @Prop radius: number = 16;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private variant: number = 0;
  @State private phase: number = 0;
  private tickTimer: number = -1;

  aboutToAppear(): void {
    glowRoundCounter = (glowRoundCounter + 1) % 5;
    this.variant = glowRoundCounter;
    if (!Motion.isFlagship(this.motionMode)) {
      return;
    }
    this.phase = 1;
    this.tickTimer = setInterval(() => {
      this.phase = (this.phase + 1) % 4;
    }, 920);
  }

  aboutToDisappear(): void {
    if (this.tickTimer >= 0) {
      clearInterval(this.tickTimer);
      this.tickTimer = -1;
    }
  }

  private waveShiftX(): string {
    if (this.phase === 0) {
      return '-42%';
    }
    if (this.phase === 1) {
      return '38%';
    }
    if (this.phase === 2) {
      return '16%';
    }
    return '-24%';
  }

  private ringScale(offset: number): number {
    const p: number = (this.phase + offset) % 4;
    return 0.55 + p * 0.32;
  }

  private ringOpacity(offset: number): number {
    const p: number = (this.phase + offset) % 4;
    return p === 3 ? 0.04 : (0.28 - p * 0.07);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.variant === 0 || !Motion.isFlagship(this.motionMode)) {
        Row()
          .width('100%')
          .height('100%')
          .borderRadius(this.radius)
          .border({ width: 1.5, color: Tokens.accent })
          .opacity(this.phase % 2 === 0 ? 0.22 : 0.52)
          .animation({ duration: 860, curve: Motion.std })
      } else if (this.variant === 1) {
        Row()
          .width('56%')
          .height('180%')
          .rotate({ z: 1, angle: 24 })
          .translate({ x: this.waveShiftX() })
          .linearGradient({
            angle: 90,
            colors: [['#00000000', 0.0], [Tokens.accentSoft, 0.5], ['#00000000', 1.0]]
          })
          .opacity(0.85)
          .animation({ duration: 880, curve: Motion.std })
      } else if (this.variant === 2) {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(120)
            .height(120)
            .borderRadius(60)
            .border({ width: 1.5, color: Tokens.accent })
            .scale({ x: this.ringScale(0), y: this.ringScale(0) })
            .opacity(this.ringOpacity(0))
            .animation({ duration: 880, curve: Motion.std })
          Row()
            .width(120)
            .height(120)
            .borderRadius(60)
            .border({ width: 1.5, color: Tokens.accent })
            .scale({ x: this.ringScale(1), y: this.ringScale(1) })
            .opacity(this.ringOpacity(1))
            .animation({ duration: 880, curve: Motion.std })
          Row()
            .width(120)
            .height(120)
            .borderRadius(60)
            .border({ width: 1.5, color: Tokens.accent })
            .scale({ x: this.ringScale(2), y: this.ringScale(2) })
            .opacity(this.ringOpacity(2))
            .animation({ duration: 880, curve: Motion.std })
        }
        .width('100%')
        .height('100%')
      } else if (this.variant === 3) {
        Row()
          .width('84%')
          .height('84%')
          .borderRadius(999)
          .backgroundColor(Tokens.accentSoft)
          .scale({
            x: this.phase % 2 === 0 ? 0.92 : 1.12,
            y: this.phase % 2 === 0 ? 0.92 : 1.12
          })
          .opacity(this.phase % 2 === 0 ? 0.30 : 0.60)
          .animation({ duration: 860, curve: Motion.std })
      } else {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(110)
            .height(110)
            .borderRadius(55)
            .backgroundColor(Tokens.accentSoft)
            .translate({
              x: this.phase % 2 === 0 ? -48 : 48,
              y: this.phase % 2 === 0 ? -16 : 16
            })
            .opacity(0.65)
            .animation({ duration: 900, curve: Motion.std })
          Row()
            .width(88)
            .height(88)
            .borderRadius(44)
            .backgroundColor(Tokens.accentTintBorder)
            .translate({
              x: this.phase % 2 === 0 ? 46 : -46,
              y: this.phase % 2 === 0 ? 18 : -18
            })
            .opacity(0.45)
            .animation({ duration: 900, curve: Motion.std })
        }
        .width('100%')
        .height('100%')
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(this.radius)
    .clip(true)
    .hitTestBehavior(HitTestMode.None)
  }
}
