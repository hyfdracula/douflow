import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SafeArea } from '../../common/SafeArea';
import { Tokens } from '../../common/Tokens';
import { FeedTabPage } from '../feed/FeedTabPage';
import { MineTabPage } from '../mine/MineTabPage';

interface DockTabItem {
  idx: number;
  label: string;
}

const DOCK_TABS: DockTabItem[] = [
  { idx: 0, label: '首页' },
  { idx: 1, label: '我的' }
];

/**
 * 极简双 Tab 主外壳（已彻底移除「发现」页，一切为刷视频的清晰与直观服务）：
 * - 底部超薄贴底栏（44vp + 安全区），紧贴屏幕最底缘，彻底解放视频垂直观影视野；
 * - 首页暗场舞台零实时模糊过绘（#D9050608 纯净低开销底栏），切至「我的」自动切换当前深浅玻璃底栏；
 * - 进入视频清屏纯净模式时自动隐去底栏，达到 100% 无遮挡全屏观影。
 */
@Component
export struct ShellPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('videoCleanMode') videoCleanMode: boolean = false;

  @State private tabIdx: number = 0;

  aboutToAppear(): void {
    const saved: number | undefined = AppStorage.get<number>('shellTab');
    if (saved !== undefined && (saved === 0 || saved === 1)) {
      this.tabIdx = saved;
    } else {
      this.tabIdx = 0;
      AppStorage.setOrCreate('shellTab', 0);
    }
    this.syncStatusBarForTab(this.tabIdx);
  }

  private syncStatusBarForTab(i: number): void {
    if (i === 0) {
      SafeArea.syncSystemBar(true, '#050608');
    } else {
      SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    }
  }

  private switchTab(i: number): void {
    if (this.tabIdx === i) {
      Haptics.soft();
      AppStorage.setOrCreate('tabReselectTick', i + '|' + Date.now());
      return;
    }
    Haptics.tap();
    if (i !== 0 && this.videoCleanMode) {
      AppStorage.setOrCreate('videoCleanMode', false);
    }
    this.tabIdx = i;
    AppStorage.setOrCreate('shellTab', i);
    this.syncStatusBarForTab(i);
  }

  private isDarkStage(): boolean {
    return this.tabIdx === 0;
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 1. 首页刷视频 + 我的 双页面保活栈
      Stack() {
        Stack() {
          FeedTabPage({ isActive: this.tabIdx === 0 })
        }
        .width('100%')
        .height('100%')
        .visibility(this.tabIdx === 0 ? Visibility.Visible : Visibility.None)

        Stack() {
          MineTabPage({ isActive: this.tabIdx === 1 })
        }
        .width('100%')
        .height('100%')
        .visibility(this.tabIdx === 1 ? Visibility.Visible : Visibility.None)
      }
      .width('100%')
      .height('100%')

      // 2. 极简贴底双 Tab 栏（清屏观看时自动隐藏）
      if (!(this.isDarkStage() && this.videoCleanMode)) {
        Row() {
          ForEach(DOCK_TABS, (tab: DockTabItem) => {
            Column({ space: 3 }) {
              Text(tab.label)
                .fontSize(15.5)
                .fontWeight(this.tabIdx === tab.idx ? FontWeight.Bold : FontWeight.Medium)
                .fontColor(this.tabIdx === tab.idx
                  ? (this.isDarkStage() ? '#FFFFFF' : Tokens.fg)
                  : (this.isDarkStage() ? '#8CFFFFFF' : Tokens.dim2))
                .animation(Motion.fadeOpts(140))

              Row()
                .width(this.tabIdx === tab.idx ? 18 : 0)
                .height(2.5)
                .borderRadius(2)
                .backgroundColor(this.isDarkStage() ? '#FFFFFF' : Tokens.accent)
                .animation(Motion.flagshipSnappy())
            }
            .layoutWeight(1)
            .height(44)
            .justifyContent(FlexAlign.Center)
            .alignItems(HorizontalAlign.Center)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              this.switchTab(tab.idx);
            })
          }, (tab: DockTabItem) => String(tab.idx))
        }
        .width('100%')
        .padding({ bottom: this.bottomInset })
        .backgroundColor(this.isDarkStage()
          ? '#D9050608'
          : (this.hdsOn ? Color.Transparent : Tokens.surface))
        .backgroundEffect(this.isDarkStage()
          ? { radius: 0, color: Color.Transparent }
          : Mat.glassEffect(this.hdsOn, true))
        .border({
          width: { top: 0.5 },
          color: this.isDarkStage() ? '#1AFFFFFF' : Tokens.lineSoft
        })
        .transition(TransitionEffect.OPACITY.animation(Motion.fadeOpts(140)))
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.isDarkStage() ? '#050608' : Tokens.bg)
  }
}
