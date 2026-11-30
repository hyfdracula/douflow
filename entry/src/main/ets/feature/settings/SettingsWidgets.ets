import { GlassSymbolButton } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { VividSpinIcon } from '../../common/MotionWidgets';
import { Tokens } from '../../common/Tokens';

export interface PickOption {
  id: string;
  label: string;
  desc?: string;
}

@Component
export struct SettingsHeader {
  @Prop title: string = '';
  @Prop topInset: number = 40;
  onBack: () => void = () => {};

  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private hdrEntered: boolean = true;
  private sweepTimer: number = -1;

  aboutToAppear(): void {
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.hdrEntered = false;
      this.sweepTimer = setTimeout(() => {
        this.sweepTimer = -1;
        this.hdrEntered = true;
      }, 24);
    } else {
      this.hdrEntered = true;
    }
  }

  aboutToDisappear(): void {
    if (this.sweepTimer >= 0) {
      clearTimeout(this.sweepTimer);
      this.sweepTimer = -1;
    }
  }

  private sweepOn(): boolean {
    return Motion.isFlagship(this.motionMode);
  }

  build() {
    Row({ space: 10 }) {
      Row() {
        GlassSymbolButton({
          symbol: $r('sys.symbol.chevron_left'),
          label: '返回',
          btnSize: 38,
          iconSize: 20,
          onTap: () => {
            this.onBack();
          }
        })
      }
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_BACK_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_BACK_DELAY, this.motionMode) : null)

      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(Tokens.fg)
        .layoutWeight(1)
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
    }
    .width('100%')
    .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.topInset + 8, bottom: 10 })
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct SettingsGroupTitle {
  @Prop label: string = '';
  @Prop entered: boolean = true;
  @Prop distanceVp: number = -1;
  @Prop baseDelay: number = Motion.BASE_DELAY_SECONDARY;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  private useBloom(): boolean {
    return this.distanceVp >= 0 && Motion.isFlagship(this.motionMode);
  }

  build() {
    Text(this.label)
      .fontSize(Tokens.fsCaption)
      .fontWeight(FontWeight.Medium)
      .fontColor(Tokens.dim2)
      .width('100%')
      .padding({ left: 6, top: 8, bottom: 2 })
      .opacity(this.useBloom() ? (this.entered ? 1 : 0) : 1)
      .animation(this.useBloom() && this.entered
        ? Motion.bloomOpacityAnimByDist(this.distanceVp, this.motionMode, this.baseDelay)
        : null)
      .scale({
        x: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
        y: this.useBloom() && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
      })
      .animation(this.useBloom() && this.entered
        ? Motion.bloomTransformAnimByDist(this.distanceVp, this.motionMode, this.baseDelay)
        : null)
  }
}

@Component
export struct SettingsLinkCard {
  @Prop icon: Resource = $r('sys.symbol.gearshape');
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop valueText: string = '';
  @Prop showArrow: boolean = true;
  @Prop danger: boolean = false;
  @Prop entered: boolean = true;
  @Prop distanceVp: number = 0;
  @Prop baseDelay: number = Motion.BASE_DELAY_SECONDARY;
  onTap: () => void = () => {};
  onMeasured: (area: Area) => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  private cardDelay(): number {
    return Motion.bloomDelayByDistance(this.distanceVp, this.baseDelay);
  }

  build() {
    Row({ space: 12 }) {
      VividSpinIcon({
        symbol: this.icon,
        entered: this.entered,
        cardDelay: this.cardDelay(),
        glyphSize: 22,
        slotSize: 24,
        danger: this.danger
      })

      Column({ space: 3 }) {
        Text(this.title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.danger ? Tokens.err : Tokens.fg)
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Row({ space: 4 }) {
        if (this.valueText !== '') {
          Text(this.valueText)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textAlign(TextAlign.End)
            .constraintSize({ maxWidth: 120 })
        }
        if (this.showArrow) {
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(13)
            .fontColor([Tokens.dim2])
        }
      }
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 13, bottom: 13 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
    .shadow(Mat.cardShadow(this.hdsOn))
    .alignItems(VerticalAlign.Center)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onAreaChange((_o: Area, n: Area) => {
      this.onMeasured(n);
    })
    .opacity(Motion.isFlagship(this.motionMode) ? (this.entered ? 1 : 0) : 1)
    .animation(this.entered
      ? Motion.bloomOpacityAnimByDist(this.distanceVp, this.motionMode, this.baseDelay)
      : null)
    .scale({
      x: Motion.isFlagship(this.motionMode) && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: Motion.isFlagship(this.motionMode) && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
    })
    .animation(this.entered
      ? Motion.bloomTransformAnimByDist(this.distanceVp, this.motionMode, this.baseDelay)
      : null)
    .onClick(() => {
      Haptics.tap();
      this.onTap();
    })
  }
}

@Component
export struct SettingsToggleCard {
  @Prop icon: Resource = $r('sys.symbol.gearshape');
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop isOn: boolean = false;
  @Prop entered: boolean = true;
  @Prop distanceVp: number = 0;
  @Prop baseDelay: number = Motion.BASE_DELAY_SECONDARY;
  onChanged: (on: boolean) => void = () => {};
  onMeasured: (area: Area) => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  private cardDelay(): number {
    return Motion.bloomDelayByDistance(this.distanceVp, this.baseDelay);
  }

  build() {
    Row({ space: 12 }) {
      VividSpinIcon({
        symbol: this.icon,
        entered: this.entered,
        cardDelay: this.cardDelay(),
        glyphSize: 22,
        slotSize: 24
      })

      Column({ space: 3 }) {
        Text(this.title)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.fg)
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(11.5)
            .fontColor(Tokens.dim2)
            .lineHeight(16)
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .selectedColor(Tokens.accent)
        .onChange((val: boolean) => {
          Haptics.toggle(val);
          this.onChanged(val);
        })
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 11, bottom: 11 })
    .borderRadius(Tokens.rCard)
    .backgroundColor(Mat.cardBg(this.hdsOn))
    .border(Mat.cardBorder(this.hdsOn))
    .shadow(Mat.cardShadow(this.hdsOn))
    .alignItems(VerticalAlign.Center)
    .onAreaChange((_o: Area, n: Area) => {
      this.onMeasured(n);
    })
    .opacity(Motion.isFlagship(this.motionMode) ? (this.entered ? 1 : 0) : 1)
    .animation(this.entered
      ? Motion.bloomOpacityAnimByDist(this.distanceVp, this.motionMode, this.baseDelay)
      : null)
    .scale({
      x: Motion.isFlagship(this.motionMode) && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1,
      y: Motion.isFlagship(this.motionMode) && !this.entered ? Motion.CARD_AXIS_SCALE_START : 1
    })
    .animation(this.entered
      ? Motion.bloomTransformAnimByDist(this.distanceVp, this.motionMode, this.baseDelay)
      : null)
  }
}

@Component
export struct AnchorPopupOptions {
  @Prop options: PickOption[] = [];
  @Prop selectedId: string = '';
  onPick: (id: string) => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 4 }) {
      ForEach(this.options, (opt: PickOption) => {
        Row({ space: 10 }) {
          Column({ space: 2 }) {
            Text(opt.label)
              .fontSize(Tokens.fsBody)
              .fontWeight(this.selectedId === opt.id ? FontWeight.Bold : FontWeight.Normal)
              .fontColor(this.selectedId === opt.id ? Tokens.accent : Tokens.fg)
            if (opt.desc !== undefined && opt.desc !== '') {
              Text(opt.desc)
                .fontSize(11)
                .fontColor(Tokens.dim2)
                .maxLines(2)
            }
          }
          .layoutWeight(1)
          .alignItems(HorizontalAlign.Start)

          if (this.selectedId === opt.id) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(16)
              .fontColor([Tokens.accent])
              .symbolEffect(Motion.bounceEffect(EffectDirection.UP), true)
          }
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 10, bottom: 10 })
        .borderRadius(Tokens.rMd)
        .backgroundColor(this.selectedId === opt.id ? Tokens.accentSoft : Color.Transparent)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
        .onClick(() => {
          Haptics.tick();
          this.onPick(opt.id);
        })
      }, (opt: PickOption) => opt.id)
    }
    .width(240)
    .padding(6)
  }
}
