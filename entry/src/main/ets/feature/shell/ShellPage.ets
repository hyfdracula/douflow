import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion, MOTION_VIVID } from '../../common/Motion';
import { SafeArea } from '../../common/SafeArea';
import { Tokens } from '../../common/Tokens';
import { SearchRouteParam } from '../../common/Types';
import { DiscoverTabPage } from '../discover/DiscoverTabPage';
import { FeedTabPage } from '../feed/FeedTabPage';
import { MineTabPage } from '../mine/MineTabPage';

interface DockTabItem {
  idx: number;
  label: string;
  icon: Resource;
  iconActive: Resource;
}

const DOCK_TABS: DockTabItem[] = [
  { idx: 0, label: '刷视频', icon: $r('sys.symbol.play_circle'), iconActive: $r('sys.symbol.play_circle_fill') },
  { idx: 1, label: '发现', icon: $r('sys.symbol.compass'), iconActive: $r('sys.symbol.flame_fill') },
  { idx: 2, label: '我的', icon: $r('sys.symbol.person'), iconActive: $r('sys.symbol.person_fill') }
];

/**
 * 主外壳：
 * - 沉浸全屏「刷视频」+ 精选瀑布与热榜「发现」+ 高频直达「我的」；
 * - 底部悬浮 Rosen GPU .backgroundEffect 液态玻璃胶囊 + 独立圆形搜索键（方向感知 one-by-one 跟随 + ReplaceSymbolEffect 矢量形变）；
 * - 首页暗场舞台自动使用深色通透玻璃，切至发现/我的自动平滑过渡为当前深浅主题玻璃。
 */
@Component
export struct ShellPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('winWidthVp') winWidthVp: number = 390;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('accentRev') accentRev: number = 0;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private tabIdx: number = 0;
  @State private tabSwitchTick: number = 0;

  aboutToAppear(): void {
    const saved: number | undefined = AppStorage.get<number>('shellTab');
    if (saved !== undefined && saved >= 0 && saved <= 2) {
      this.tabIdx = saved;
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
    this.tabIdx = i;
    this.tabSwitchTick += 1;
    AppStorage.setOrCreate('shellTab', i);
    this.syncStatusBarForTab(i);
  }

  private isDarkStage(): boolean {
    return this.tabIdx === 0;
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      // 1. 三大核心页面保活栈（切换 Tab 零重载、自动暂停离屏视频）
      Stack() {
        Stack() {
          FeedTabPage({ isActive: this.tabIdx === 0 })
        }
        .width('100%')
        .height('100%')
        .visibility(this.tabIdx === 0 ? Visibility.Visible : Visibility.None)

        Stack() {
          DiscoverTabPage({ isActive: this.tabIdx === 1 })
        }
        .width('100%')
        .height('100%')
        .visibility(this.tabIdx === 1 ? Visibility.Visible : Visibility.None)

        Stack() {
          MineTabPage({ isActive: this.tabIdx === 2 })
        }
        .width('100%')
        .height('100%')
        .visibility(this.tabIdx === 2 ? Visibility.Visible : Visibility.None)
      }
      .width('100%')
      .height('100%')

      // 2. 底部液态玻璃悬浮胶囊 + 独立搜索圆钮
      Row({ space: 10 }) {
        Row({ space: 4 }) {
          ForEach(DOCK_TABS, (tab: DockTabItem) => {
            Column({ space: 2 }) {
              SymbolGlyph(this.tabIdx === tab.idx ? tab.iconActive : tab.icon)
                .fontSize(21)
                .fontColor([this.tabIdx === tab.idx
                  ? Tokens.accent
                  : (this.isDarkStage() ? '#CCFFFFFF' : Tokens.dim)])
                .symbolEffect(Motion.replaceEffect(), this.tabSwitchTick)

              Text(tab.label)
                .fontSize(10.5)
                .fontWeight(this.tabIdx === tab.idx ? FontWeight.Bold : FontWeight.Normal)
                .fontColor(this.tabIdx === tab.idx
                  ? Tokens.accent
                  : (this.isDarkStage() ? '#B3FFFFFF' : Tokens.dim2))
            }
            .layoutWeight(1)
            .padding({ top: 7, bottom: 7 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(this.tabIdx === tab.idx
              ? (this.isDarkStage() ? '#24FFFFFF' : Tokens.accentSoft)
              : Color.Transparent)
            .animation(Motion.flagshipSnappy())
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
            .onClick(() => {
              this.switchTab(tab.idx);
            })
          }, (tab: DockTabItem) => String(tab.idx))
        }
        .width(this.winWidthVp < 370 ? 220 : 244)
        .padding({ left: 6, right: 6, top: 4, bottom: 4 })
        .borderRadius(Tokens.rPill)
        .backgroundColor(this.hdsOn
          ? Color.Transparent
          : (this.isDarkStage() ? '#CC12151E' : Tokens.surface))
        .backgroundEffect(this.isDarkStage()
          ? Mat.videoGlassEffect(this.hdsOn, true)
          : Mat.glassEffect(this.hdsOn, true))
        .border(this.isDarkStage() ? Mat.videoRimBorder(this.hdsOn) : Mat.glassRimBorder(this.hdsOn))
        .shadow(Mat.glassFloatShadow(this.hdsOn))

        // 独立悬浮圆形搜索键
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(20)
            .fontColor([this.isDarkStage() ? '#FFFFFF' : Tokens.fg])
        }
        .width(52)
        .height(52)
        .borderRadius(26)
        .backgroundColor(this.hdsOn
          ? Color.Transparent
          : (this.isDarkStage() ? '#CC12151E' : Tokens.surface))
        .backgroundEffect(this.isDarkStage()
          ? Mat.videoGlassEffect(this.hdsOn, true)
          : Mat.glassEffect(this.hdsOn, true))
        .border(this.isDarkStage() ? Mat.videoRimBorder(this.hdsOn) : Mat.glassRimBorder(this.hdsOn))
        .shadow(Mat.glassFloatShadow(this.hdsOn))
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
        .onClick(() => {
          Haptics.tap();
          const param: SearchRouteParam = { initialKeyword: '' };
          this.stack.pushPathByName('search', param);
        })
      }
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)
      .margin({ bottom: Math.max(12, this.bottomInset + 4) })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.isDarkStage() ? '#050608' : Tokens.bg)
  }
}
