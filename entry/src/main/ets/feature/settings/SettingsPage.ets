import { HdsNavDestination } from '@kit.UIDesignKit';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { BloomWaveTracker, Motion, MOTION_CLASSIC, MOTION_VIVID } from '../../common/Motion';
import { THEME_AUTO, THEME_DARK, THEME_LIGHT } from '../../common/Theme';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import {
  AnchorPopupOptions,
  PickOption,
  SettingsGroupTitle,
  SettingsHeader,
  SettingsLinkCard,
  SettingsToggleCard
} from './SettingsWidgets';

const MOTION_OPTS: PickOption[] = [
  { id: MOTION_VIVID, label: '灵动（默认）', desc: '空间距离瀑布绽放、180° 图标旋正、顶栏错峰横扫、液态玻璃提示' },
  { id: MOTION_CLASSIC, label: '经典', desc: '保留统一弹簧、数字翻滚、一镜到底、主题溶解与线性触感' }
];

const THEME_OPTS: PickOption[] = [
  { id: THEME_AUTO, label: '跟随系统', desc: '随系统深浅外观自动平滑溶解切换' },
  { id: THEME_LIGHT, label: '浅色模式', desc: '通透日间卡片与亮色液态玻璃' },
  { id: THEME_DARK, label: '深色模式', desc: '暗场黑曜石背景与沉浸玻璃光泽' }
];

const SKIN_OPTS: PickOption[] = [
  { id: 'glass', label: '沉浸光感 · 液态玻璃', desc: 'HarmonyOS 6 原生 ImmersiveMaterial + Rosen 实时玻璃模糊' },
  { id: 'solid', label: '经典实色', desc: '零模糊高对比实色卡片 + 1px 清晰轮廓线' }
];

/**
 * 主设置页：
 * - 单条独立圆角卡（radius=16vp, space=9vp, 无组内分割线）；
 * - 完整落地 BloomWaveTracker 空间距离瀑布绽放 + VividSpinIcon 二段 180° 旋正 + 锚点液态玻璃下拉卡。
 */
@Component
export struct SettingsPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('themeMode') themeMode: string = THEME_AUTO;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;
  @StorageLink('hapticsOn') hapticsOn: boolean = true;
  @StorageLink('accentRev') accentRev: number = 0;

  @State private entered: boolean = true;
  @State private motionPopOpen: boolean = false;
  @State private themePopOpen: boolean = false;
  @State private skinPopOpen: boolean = false;

  private bloom: BloomWaveTracker = new BloomWaveTracker();
  private enterTimer: number = -1;

  aboutToAppear(): void {
    if (Motion.isFlagship(this.motionMode) && !Motion.isEnterSuppressed()) {
      this.entered = false;
      this.enterTimer = setTimeout(() => {
        this.enterTimer = -1;
        this.entered = true;
      }, 36);
    }
  }

  aboutToDisappear(): void {
    if (this.enterTimer >= 0) {
      clearTimeout(this.enterTimer);
      this.enterTimer = -1;
    }
  }

  private dist(key: string, fallback: number): number {
    return this.bloom.distanceOf(key, fallback);
  }

  private themeLabel(): string {
    if (this.themeMode === THEME_DARK) {
      return '深色模式';
    }
    if (this.themeMode === THEME_LIGHT) {
      return '浅色模式';
    }
    return '跟随系统';
  }

  private setMotionMode(next: string): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.motionMode = Motion.normalize(next);
    PrefsStore.saveSettings(cfg);
    this.motionPopOpen = false;
    Toast.ok(cfg.motionMode === MOTION_VIVID ? '已切换为灵动交互动效' : '已切换为经典物理动效');
  }

  private setThemeMode(next: string): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.themeMode = next;
    PrefsStore.saveSettings(cfg);
    this.themePopOpen = false;
    AppStorage.setOrCreate('themeReq', next + '|' + Date.now());
  }

  private setSkinMode(next: string): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.hdsOn = next === 'glass';
    PrefsStore.saveSettings(cfg);
    Mat.invalidate();
    this.skinPopOpen = false;
    Toast.ok(cfg.hdsOn ? '已开启沉浸光感液态玻璃' : '已切换为经典实色皮肤');
  }

  private setHaptics(on: boolean): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.hapticsOn = on;
    PrefsStore.saveSettings(cfg);
  }

  @Builder
  private motionPopBuilder() {
    AnchorPopupOptions({
      options: MOTION_OPTS,
      selectedId: this.motionMode,
      onPick: (id: string) => {
        this.setMotionMode(id);
      }
    })
  }

  @Builder
  private themePopBuilder() {
    AnchorPopupOptions({
      options: THEME_OPTS,
      selectedId: this.themeMode,
      onPick: (id: string) => {
        this.setThemeMode(id);
      }
    })
  }

  @Builder
  private skinPopBuilder() {
    AnchorPopupOptions({
      options: SKIN_OPTS,
      selectedId: this.hdsOn ? 'glass' : 'solid',
      onPick: (id: string) => {
        this.setSkinMode(id);
      }
    })
  }

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '设置',
          topInset: this.topInset,
          onBack: () => {
            this.stack.pop();
          }
        })

        Scroll() {
          Column({ space: 9 }) {
            SettingsGroupTitle({
              label: '动效、材质与触感',
              entered: this.entered,
              distanceVp: this.dist('g_motion', 0)
            })
              .onAreaChange((_o: Area, n: Area) => {
                this.bloom.record('g_motion', n);
              })

            Row() {
              SettingsLinkCard({
                icon: $r('sys.symbol.wand_and_stars'),
                title: '交互动效',
                subtitle: '统一物理弹簧内核，零重启即时生效',
                valueText: this.motionMode === MOTION_VIVID ? '灵动' : '经典',
                entered: this.entered,
                distanceVp: this.dist('c_motion', 40),
                onMeasured: (a: Area) => {
                  this.bloom.record('c_motion', a);
                },
                onTap: () => {
                  this.motionPopOpen = true;
                }
              })
            }
            .width('100%')
            .bindPopup(this.motionPopOpen, Mat.popupOpts(
              this.hdsOn,
              this.motionPopBuilder,
              Placement.BottomRight,
              { x: -12, y: 4 },
              (v: boolean) => {
                this.motionPopOpen = v;
              },
              20,
              Motion.popupMenuTransition(this.motionMode, true)
            ))

            Row() {
              SettingsLinkCard({
                icon: $r('sys.symbol.paintbrush'),
                title: '界面材质皮肤',
                subtitle: '沉浸光感（液态玻璃）与经典实色自由切换',
                valueText: this.hdsOn ? '沉浸光感' : '经典实色',
                entered: this.entered,
                distanceVp: this.dist('c_skin', 110),
                onMeasured: (a: Area) => {
                  this.bloom.record('c_skin', a);
                },
                onTap: () => {
                  this.skinPopOpen = true;
                }
              })
            }
            .width('100%')
            .bindPopup(this.skinPopOpen, Mat.popupOpts(
              this.hdsOn,
              this.skinPopBuilder,
              Placement.BottomRight,
              { x: -12, y: 4 },
              (v: boolean) => {
                this.skinPopOpen = v;
              },
              20,
              Motion.popupMenuTransition(this.motionMode, true)
            ))

            Row() {
              SettingsLinkCard({
                icon: this.themeDark ? $r('sys.symbol.moon') : $r('sys.symbol.sun_max'),
                title: '深浅主题外观',
                subtitle: '全屏 GPU 快照平滑溶解，零闪烁零反色',
                valueText: this.themeLabel(),
                entered: this.entered,
                distanceVp: this.dist('c_theme', 180),
                onMeasured: (a: Area) => {
                  this.bloom.record('c_theme', a);
                },
                onTap: () => {
                  this.themePopOpen = true;
                }
              })
            }
            .width('100%')
            .bindPopup(this.themePopOpen, Mat.popupOpts(
              this.hdsOn,
              this.themePopBuilder,
              Placement.BottomRight,
              { x: -12, y: 4 },
              (v: boolean) => {
                this.themePopOpen = v;
              },
              20,
              Motion.popupMenuTransition(this.motionMode, true)
            ))

            SettingsToggleCard({
              icon: $r('sys.symbol.waveform'),
              title: '9 级语义线性马达触感',
              subtitle: '点赞确认、开关清脆回弹、滚动刻度微震',
              isOn: this.hapticsOn,
              entered: this.entered,
              distanceVp: this.dist('c_haptics', 250),
              onMeasured: (a: Area) => {
                this.bloom.record('c_haptics', a);
              },
              onChanged: (on: boolean) => {
                this.setHaptics(on);
              }
            })

            SettingsLinkCard({
              icon: $r('sys.symbol.paintpalette'),
              title: '主题色、玻璃质量与桌面图标',
              subtitle: '8 套强调色、精美/轻柔/流畅档位与动态换图标',
              entered: this.entered,
              distanceVp: this.dist('c_appearance', 320),
              onMeasured: (a: Area) => {
                this.bloom.record('c_appearance', a);
              },
              onTap: () => {
                this.stack.pushPathByName('settings_appearance', new Object());
              }
            })

            SettingsGroupTitle({
              label: '播放与纯净体验',
              entered: this.entered,
              distanceVp: this.dist('g_play', 390)
            })
              .onAreaChange((_o: Area, n: Area) => {
                this.bloom.record('g_play', n);
              })

            SettingsLinkCard({
              icon: $r('sys.symbol.play_circle'),
              title: '播放引擎与交互偏好',
              subtitle: '自动连刷、单条循环、默认倍速、画质与剪贴板直达',
              entered: this.entered,
              distanceVp: this.dist('c_player', 440),
              onMeasured: (a: Area) => {
                this.bloom.record('c_player', a);
              },
              onTap: () => {
                this.stack.pushPathByName('settings_player', new Object());
              }
            })

            SettingsLinkCard({
              icon: $r('sys.symbol.funnel'),
              title: '纯净筛选与热搜开关',
              subtitle: '关闭搜索热搜榜、自动拦截广告与直播推流、屏蔽关键词',
              entered: this.entered,
              distanceVp: this.dist('c_filter', 510),
              onMeasured: (a: Area) => {
                this.bloom.record('c_filter', a);
              },
              onTap: () => {
                this.stack.pushPathByName('settings_filter', new Object());
              }
            })

            SettingsGroupTitle({
              label: '协议与开源信息',
              entered: this.entered,
              distanceVp: this.dist('g_engine', 580)
            })
              .onAreaChange((_o: Area, n: Area) => {
                this.bloom.record('g_engine', n);
              })

            SettingsLinkCard({
              icon: $r('sys.symbol.bolt'),
              title: '双引擎协议诊断、备份与关于',
              subtitle: 'Fast-Path / ArkWeb 运行状态、配置备份与 GPL-3.0 声明',
              entered: this.entered,
              distanceVp: this.dist('c_engine', 630),
              onMeasured: (a: Area) => {
                this.bloom.record('c_engine', a);
              },
              onTap: () => {
                this.stack.pushPathByName('settings_engine', new Object());
              }
            })

            Row().width('100%').height(this.bottomInset + 24)
          }
          .width('100%')
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad })
        }
        .layoutWeight(1)
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
  }
}
