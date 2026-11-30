import { Haptics } from './Haptics';
import { Mat } from './Mat';
import { Motion, MOTION_VIVID } from './Motion';
import { Tokens } from './Tokens';

@Component
export struct GlassSymbolButton {
  @Prop symbol: Resource = $r('sys.symbol.chevron_left');
  @Prop label: string = '';
  btnSize: number = 40;
  iconSize: number = 20;
  @Prop badgeCount: number = 0;
  @Prop accentTint: boolean = false;
  @Prop darkOverlay: boolean = false;
  @Prop spinAngle: number = 0;
  @Prop replaceTrigger: number = -1;
  onTap: () => void = () => {};

  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private pressing: boolean = false;

  private badgeText(): string {
    if (this.badgeCount <= 0) {
      return '';
    }
    return this.badgeCount > 99 ? '99+' : String(this.badgeCount);
  }

  private rimBorder(): BorderOptions {
    if (this.pressing && Motion.isFlagship(this.motionMode) && this.hdsOn) {
      const lit: BorderOptions = { width: 1.2, color: Tokens.accent };
      return lit;
    }
    if (this.darkOverlay) {
      return Mat.videoRimBorder(this.hdsOn);
    }
    return Mat.glassRimBorder(this.hdsOn);
  }

  private iconColor(): string {
    if (this.accentTint) {
      return Tokens.accent;
    }
    return this.darkOverlay ? '#FFFFFF' : Tokens.fg;
  }

  build() {
    Stack({ alignContent: Alignment.TopEnd }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.replaceTrigger >= 0) {
          SymbolGlyph(this.symbol)
            .fontSize(this.iconSize)
            .fontColor([this.iconColor()])
            .symbolEffect(Motion.replaceEffect(), this.replaceTrigger)
            .rotate({ z: 1, angle: this.spinAngle })
            .animation(Motion.iconTapSpinAnim(this.motionMode))
        } else {
          SymbolGlyph(this.symbol)
            .fontSize(this.iconSize)
            .fontColor([this.iconColor()])
            .rotate({ z: 1, angle: this.spinAngle })
            .animation(Motion.iconTapSpinAnim(this.motionMode))
        }
      }
      .width(this.btnSize)
      .height(this.btnSize)
      .borderRadius(Tokens.rPill)
      .backgroundColor(this.hdsOn ? Color.Transparent : (this.darkOverlay ? '#8010131C' : Tokens.surface))
      .backgroundEffect(this.darkOverlay ? Mat.videoGlassEffect(this.hdsOn, false) : Mat.glassEffect(this.hdsOn, false))
      .border(this.rimBorder())
      .shadow(this.hdsOn ? { radius: 10, color: Tokens.isDark ? '#33000000' : '#121C2C4D', offsetY: 2 } : { radius: 0, color: Color.Transparent })

      if (this.badgeCount > 0) {
        Text(this.badgeText())
          .fontSize(9.5)
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .padding({ left: 5, right: 5, top: 1, bottom: 1 })
          .borderRadius(Tokens.rPill)
          .backgroundColor('#EF4444')
          .contentTransition(Motion.numTransitionIfPos(this.badgeCount))
          .offset({ x: 4, y: -3 })
      }
    }
    .width(this.btnSize)
    .height(this.btnSize)
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
    .accessibilityText(this.label)
    .onTouch((e: TouchEvent) => {
      if (e.type === TouchType.Down) {
        this.pressing = true;
      } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
        this.pressing = false;
      }
    })
    .onClick(() => {
      if (this.label === '返回') {
        Haptics.soft();
      } else {
        Haptics.tap();
      }
      this.onTap();
    })
  }
}

@Component
export struct SubPageHeader {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop scrolled: boolean = false;
  @Prop rightSymbol: Resource | undefined = undefined;
  @Prop rightLabel: string = '';
  onBack: () => void = () => {};
  onRight: () => void = () => {};

  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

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

      Column() {
        Text(this.title)
          .fontSize(Tokens.fsTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle !== '') {
          Text(this.subtitle)
            .fontSize(Tokens.fsCaption)
            .fontColor(Tokens.dim2)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 1 })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
      .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
      .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)
      .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_TITLE_X : 0 })
      .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_TITLE_DELAY, this.motionMode) : null)

      if (this.rightLabel !== '') {
        Row() {
          Text(this.rightLabel)
            .fontSize(Tokens.fsFoot)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              Haptics.tap();
              this.onRight();
            })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
      } else if (this.rightSymbol !== undefined) {
        Row() {
          GlassSymbolButton({
            symbol: this.rightSymbol,
            label: '更多',
            btnSize: 38,
            iconSize: 19,
            onTap: () => {
              this.onRight();
            }
          })
        }
        .opacity(this.sweepOn() ? (this.hdrEntered ? 1 : 0) : 1)
        .animation(this.hdrEntered ? Motion.headerOpacityAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
        .translate({ x: this.sweepOn() && !this.hdrEntered ? Motion.HDR_SUB_RIGHT_X : 0 })
        .animation(this.hdrEntered ? Motion.headerSweepAnim(Motion.HDR_SUB_RIGHT_DELAY, this.motionMode) : null)
      }
    }
    .width('100%')
    .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: this.topInset + 8, bottom: 10 })
    .backgroundColor(this.scrolled ? (this.hdsOn ? Color.Transparent : Tokens.bg) : Color.Transparent)
    .backgroundEffect(this.scrolled ? Mat.headerScrollGlass(this.hdsOn) : { radius: 0, color: Color.Transparent })
    .border({
      width: { bottom: this.scrolled ? 0.5 : 0 },
      color: this.scrolled ? Tokens.lineSoft : Color.Transparent
    })
    .animation(Motion.fadeOpts())
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct EmptyStateView {
  symbol: Resource = $r('sys.symbol.play_video');
  @Prop title: string = '暂无内容';
  @Prop desc: string = '';
  @Prop actionLabel: string = '';
  onAction: () => void = () => {};

  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;

  build() {
    Column({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.symbol)
          .fontSize(30)
          .fontColor([Tokens.accent])
      }
      .width(64)
      .height(64)
      .borderRadius(Tokens.rPill)
      .backgroundColor(Tokens.accentSoft)

      Text(this.title)
        .fontSize(Tokens.fsSub)
        .fontWeight(FontWeight.Medium)
        .fontColor(Tokens.fg)

      if (this.desc !== '') {
        Text(this.desc)
          .fontSize(Tokens.fsFoot)
          .fontColor(Tokens.dim2)
          .textAlign(TextAlign.Center)
          .constraintSize({ maxWidth: 268 })
      }

      if (this.actionLabel !== '') {
        Text(this.actionLabel)
          .fontSize(Tokens.fsBody)
          .fontWeight(FontWeight.Medium)
          .fontColor(Tokens.accentInk)
          .padding({ left: 20, right: 20, top: 9, bottom: 9 })
          .borderRadius(Tokens.rPill)
          .backgroundColor(Tokens.accent)
          .margin({ top: 4 })
          .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
          .onClick(() => {
            Haptics.tap();
            this.onAction();
          })
      }
    }
    .width('100%')
    .padding({ top: 64, bottom: 64, left: 24, right: 24 })
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
