import { bundleManager } from '@kit.AbilityKit';
import { HdsNavDestination } from '@kit.UIDesignKit';
import { Format } from '../../common/Format';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { applyAccentColor } from '../../common/Theme';
import { Toast } from '../../common/Toast';
import { ACCENT_PRESETS, AccentPreset, Tokens } from '../../common/Tokens';
import { DouHttp, EngineStats } from '../../core/net/DouHttp';
import { DouWebBridge } from '../../core/net/DouWebBridge';
import { AppSettings, PrefsStore } from '../../core/storage/PrefsStore';
import { SettingsGroupTitle, SettingsHeader, SettingsToggleCard } from './SettingsWidgets';

const QUALITY_OPTS: SegmentOption[] = [
  { id: 'exquisite', label: '精美玻璃' },
  { id: 'soft', label: '轻柔磨砂' },
  { id: 'smooth', label: '流畅零模糊' }
];

const SPEED_OPTS: SegmentOption[] = [
  { id: '0.75', label: '0.75x' },
  { id: '1', label: '1.0x' },
  { id: '1.25', label: '1.25x' },
  { id: '1.5', label: '1.5x' },
  { id: '2', label: '2.0x' }
];

const MIN_DIGG_OPTS: SegmentOption[] = [
  { id: '0', label: '不限' },
  { id: '100', label: '100+' },
  { id: '1000', label: '1000+' },
  { id: '10000', label: '1万+' }
];

/** 1. 外观、8 套主题色、玻璃质量与动态桌面图标 */
@Component
export struct SettingsAppearancePage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('materialQuality') materialQuality: string = 'exquisite';
  @StorageLink('accentId') accentId: string = 'rose';
  @StorageLink('accentRev') accentRev: number = 0;

  @State private currentIcon: string = 'default';

  aboutToAppear(): void {
    this.currentIcon = PrefsStore.settings().appIcon;
  }

  private pickAccent(id: string): void {
    Haptics.tick();
    const cfg: AppSettings = PrefsStore.settings();
    cfg.accentId = id;
    PrefsStore.saveSettings(cfg);
    applyAccentColor(id);
    Toast.ok('已应用强调色：' + Tokens.presetOf(id).name);
  }

  private pickQuality(q: string): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.materialQuality = q;
    PrefsStore.saveSettings(cfg);
    Mat.invalidate();
    Toast.ok('材质档位已即时更新');
  }

  private switchAppIcon(id: string): void {
    Haptics.confirm();
    try {
      const targetName: string = id === 'neon_pulse' ? 'neon_pulse' : '';
      bundleManager.setAlternateIcon(targetName).then(() => {
        this.currentIcon = id;
        const cfg: AppSettings = PrefsStore.settings();
        cfg.appIcon = id;
        PrefsStore.saveSettings(cfg);
        Haptics.success();
        Toast.ok('桌面图标已动态切换');
      }).catch(() => {
        Toast.info('当前系统版本暂不支持动态替换桌面图标');
      });
    } catch (_e) {
      Toast.info('当前环境暂不支持动态替换桌面图标');
    }
  }

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '外观与材质定制',
          topInset: this.topInset,
          onBack: () => {
            this.stack.pop();
          }
        })

        Scroll() {
          Column({ space: 12 }) {
            SettingsGroupTitle({ label: '主题强调色（全站即时响应）' })

            Grid() {
              ForEach(ACCENT_PRESETS, (p: AccentPreset) => {
                GridItem() {
                  Column({ space: 6 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      Row()
                        .width(34)
                        .height(34)
                        .borderRadius(17)
                        .backgroundColor(Tokens.isDark ? p.dark : p.light)
                      if (this.accentId === p.id) {
                        SymbolGlyph($r('sys.symbol.checkmark'))
                          .fontSize(15)
                          .fontColor(['#FFFFFF'])
                      }
                    }
                    Text(p.name)
                      .fontSize(11.5)
                      .fontWeight(this.accentId === p.id ? FontWeight.Bold : FontWeight.Normal)
                      .fontColor(this.accentId === p.id ? Tokens.accent : Tokens.dim)
                  }
                  .width('100%')
                  .padding({ top: 10, bottom: 10 })
                  .borderRadius(Tokens.rCard)
                  .backgroundColor(this.accentId === p.id ? Tokens.accentSoft : Mat.cardBg(this.hdsOn))
                  .border({ width: 1, color: this.accentId === p.id ? Tokens.accent : Mat.cardBorderColor(this.hdsOn) })
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.pickAccent(p.id);
                  })
                }
              }, (p: AccentPreset) => p.id)
            }
            .columnsTemplate('1fr 1fr 1fr 1fr')
            .columnsGap(8)
            .rowsGap(8)
            .width('100%')

            SettingsGroupTitle({ label: '液态玻璃渲染质量' })
            Column({ space: 10 }) {
              Text('悬浮控件统一使用 Rosen GPU 实时玻璃，可按设备性能自由调节模糊密度。')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
                .width('100%')
              SlidingSegment({
                options: QUALITY_OPTS,
                selected: this.materialQuality,
                onSelect: (id: string) => {
                  this.pickQuality(id);
                }
              })
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            SettingsGroupTitle({ label: '动态桌面图标（API 26 免重启生效）' })
            Row({ space: 10 }) {
              this.IconChoiceCard('default', '暗夜音符（默认）', $r('app.media.icon_default_dark'))
              this.IconChoiceCard('neon_pulse', '纯白音符', $r('app.media.icon_neon_pulse'))
            }
            .width('100%')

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

  @Builder
  private IconChoiceCard(id: string, label: string, img: Resource) {
    Column({ space: 8 }) {
      Image(img)
        .width(56)
        .height(56)
        .borderRadius(14)
      Text(label)
        .fontSize(Tokens.fsFoot)
        .fontWeight(this.currentIcon === id ? FontWeight.Bold : FontWeight.Normal)
        .fontColor(this.currentIcon === id ? Tokens.accent : Tokens.fg)
    }
    .layoutWeight(1)
    .padding(14)
    .borderRadius(Tokens.rCard)
    .backgroundColor(this.currentIcon === id ? Tokens.accentSoft : Mat.cardBg(this.hdsOn))
    .border({ width: 1, color: this.currentIcon === id ? Tokens.accent : Mat.cardBorderColor(this.hdsOn) })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
    .onClick(() => {
      this.switchAppIcon(id);
    })
  }
}

/** 2. 播放与手势偏好页 */
@Component
export struct SettingsPlayerPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private autoPlayNext: boolean = true;
  @State private loopSingle: boolean = false;
  @State private preferHigh: boolean = true;
  @State private preferH265: boolean = false;
  @State private clipboardAuto: boolean = true;
  @State private defaultSpeed: string = '1';

  aboutToAppear(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.autoPlayNext = cfg.autoPlayNext;
    this.loopSingle = cfg.loopSingle;
    this.preferHigh = cfg.preferHighQuality;
    this.preferH265 = cfg.preferH265;
    this.clipboardAuto = cfg.clipboardAutoDetect;
    this.defaultSpeed = String(cfg.defaultSpeed);
  }

  private update(mut: (c: AppSettings) => void): void {
    const cfg: AppSettings = PrefsStore.settings();
    mut(cfg);
    PrefsStore.saveSettings(cfg);
  }

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '播放引擎与交互偏好',
          topInset: this.topInset,
          onBack: () => {
            this.stack.pop();
          }
        })

        Scroll() {
          Column({ space: 9 }) {
            SettingsToggleCard({
              icon: $r('sys.symbol.forward_end_fill'),
              title: '播完自动连刷下一条',
              subtitle: '开启后当前短视频播放完毕自动平滑滑到下一条',
              isOn: this.autoPlayNext,
              onChanged: (v: boolean) => {
                this.autoPlayNext = v;
                this.update((c: AppSettings) => {
                  c.autoPlayNext = v;
                });
              }
            })

            SettingsToggleCard({
              icon: $r('sys.symbol.arrow_clockwise'),
              title: '单条视频循环播放',
              subtitle: '开启后优先单曲循环，不再自动跳转下一条',
              isOn: this.loopSingle,
              onChanged: (v: boolean) => {
                this.loopSingle = v;
                this.update((c: AppSettings) => {
                  c.loopSingle = v;
                });
              }
            })

            SettingsToggleCard({
              icon: $r('sys.symbol.film'),
              title: '优先 1080P 高码率原画',
              subtitle: '自动从多码率轨选取清晰度最高的无水印流',
              isOn: this.preferHigh,
              onChanged: (v: boolean) => {
                this.preferHigh = v;
                this.update((c: AppSettings) => {
                  c.preferHighQuality = v;
                });
              }
            })

            SettingsToggleCard({
              icon: $r('sys.symbol.bolt'),
              title: '优先 H.265 / HEVC 硬解',
              subtitle: '更省流量；若老设备偶发花屏建议保持关闭（默认 H.264）',
              isOn: this.preferH265,
              onChanged: (v: boolean) => {
                this.preferH265 = v;
                this.update((c: AppSettings) => {
                  c.preferH265 = v;
                });
              }
            })

            SettingsToggleCard({
              icon: $r('sys.symbol.link'),
              title: '自动识别剪贴板抖音口令',
              subtitle: '复制 v.douyin.com 分享文案后在口令直达页快速解析',
              isOn: this.clipboardAuto,
              onChanged: (v: boolean) => {
                this.clipboardAuto = v;
                this.update((c: AppSettings) => {
                  c.clipboardAutoDetect = v;
                });
              }
            })

            Column({ space: 10 }) {
              Text('默认播放倍速（长按屏幕随时临时 2.0x）')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .width('100%')
              SlidingSegment({
                options: SPEED_OPTS,
                selected: this.defaultSpeed,
                compact: true,
                onSelect: (id: string) => {
                  this.defaultSpeed = id;
                  this.update((c: AppSettings) => {
                    c.defaultSpeed = Number(id);
                  });
                  Toast.ok('默认倍速设为 ' + id + 'x');
                }
              })
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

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

/** 3. 纯净信息流筛选引擎设置页 */
@Component
export struct SettingsFilterPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private filterAds: boolean = true;
  @State private filterLive: boolean = true;
  @State private showHotSearch: boolean = true;
  @State private minDigg: string = '0';
  @State private keywords: string[] = [];
  @State private newKeyword: string = '';

  aboutToAppear(): void {
    const cfg: AppSettings = PrefsStore.settings();
    this.filterAds = cfg.filterAds;
    this.filterLive = cfg.filterLiveCards;
    this.showHotSearch = cfg.showHotSearch;
    this.minDigg = String(cfg.minDiggFilter);
    this.keywords = cfg.blockedKeywords.slice();
  }

  private save(): void {
    const cfg: AppSettings = PrefsStore.settings();
    cfg.filterAds = this.filterAds;
    cfg.filterLiveCards = this.filterLive;
    cfg.showHotSearch = this.showHotSearch;
    cfg.minDiggFilter = Number(this.minDigg);
    cfg.blockedKeywords = this.keywords.slice();
    PrefsStore.saveSettings(cfg);
  }

  private addKeyword(): void {
    const clean: string = this.newKeyword.trim();
    if (clean === '') {
      return;
    }
    if (this.keywords.indexOf(clean) < 0) {
      this.keywords.push(clean);
      this.keywords = this.keywords.slice();
      this.save();
      Haptics.confirm();
    }
    this.newKeyword = '';
  }

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '纯净筛选引擎',
          topInset: this.topInset,
          onBack: () => {
            this.stack.pop();
          }
        })

        Scroll() {
          Column({ space: 9 }) {
            SettingsToggleCard({
              icon: $r('sys.symbol.flame_fill'),
              title: '搜索页显示抖音热搜榜',
              subtitle: '关闭后搜索页保持极简，且不再请求热搜词接口',
              isOn: this.showHotSearch,
              onChanged: (v: boolean) => {
                this.showHotSearch = v;
                this.save();
              }
            })

            SettingsToggleCard({
              icon: $r('sys.symbol.nosign'),
              title: '自动拦截广告卡片',
              subtitle: '精准剔除信息流中的商业推广与广告视频（is_ads）',
              isOn: this.filterAds,
              onChanged: (v: boolean) => {
                this.filterAds = v;
                this.save();
              }
            })

            SettingsToggleCard({
              icon: $r('sys.symbol.video_fill'),
              title: '自动屏蔽直播推流插卡',
              subtitle: '刷短视频时不插入带货直播间（仍可通过链接直达直播间）',
              isOn: this.filterLive,
              onChanged: (v: boolean) => {
                this.filterLive = v;
                this.save();
              }
            })

            Column({ space: 10 }) {
              Text('最低点赞数门槛（过滤低质搬运）')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .width('100%')
              SlidingSegment({
                options: MIN_DIGG_OPTS,
                selected: this.minDigg,
                compact: true,
                onSelect: (id: string) => {
                  this.minDigg = id;
                  this.save();
                  Toast.ok('筛选门槛已更新');
                }
              })
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            Column({ space: 10 }) {
              Text('标题/作者关键词屏蔽')
                .fontSize(Tokens.fsBody)
                .fontWeight(FontWeight.Medium)
                .fontColor(Tokens.fg)
                .width('100%')
              Row({ space: 8 }) {
                TextInput({ text: this.newKeyword, placeholder: '输入不想看到的关键词...' })
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(Tokens.fsBody)
                  .fontColor(Tokens.fg)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(Tokens.rPill)
                  .padding({ left: 12, right: 12 })
                  .onChange((v: string) => {
                    this.newKeyword = v;
                  })
                  .onSubmit(() => {
                    this.addKeyword();
                  })
                Text('添加')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .onClick(() => {
                    this.addKeyword();
                  })
              }
              .width('100%')

              if (this.keywords.length > 0) {
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.keywords, (kw: string) => {
                    Row({ space: 5 }) {
                      Text(kw).fontSize(Tokens.fsCaption).fontColor(Tokens.fg)
                      SymbolGlyph($r('sys.symbol.xmark')).fontSize(11).fontColor([Tokens.dim2])
                    }
                    .padding({ left: 10, right: 8, top: 5, bottom: 5 })
                    .margin({ right: 8, bottom: 8 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .onClick(() => {
                      Haptics.soft();
                      const next: string[] = [];
                      for (let i: number = 0; i < this.keywords.length; i++) {
                        if (this.keywords[i] !== kw) {
                          next.push(this.keywords[i]);
                        }
                      }
                      this.keywords = next;
                      this.save();
                    })
                  }, (kw: string) => kw)
                }
                .width('100%')
              }
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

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

/** 4. 双引擎协议诊断、配置备份与开源声明页 */
@Component
export struct SettingsEnginePage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('topInset') topInset: number = 40;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;

  @State private stats: EngineStats = DouHttp.stats();
  @State private arkWebOn: boolean = true;
  @State private importJson: string = '';

  aboutToAppear(): void {
    this.arkWebOn = PrefsStore.settings().arkWebFallbackOn;
    this.stats = DouHttp.stats();
  }

  private refreshStats(): void {
    DouWebBridge.harvestCookiesFromJar();
    this.stats = DouHttp.stats();
    Haptics.tap();
  }

  build() {
    HdsNavDestination() {
      Column() {
        SettingsHeader({
          title: '双引擎诊断与关于',
          topInset: this.topInset,
          onBack: () => {
            this.stack.pop();
          }
        })

        Scroll() {
          Column({ space: 10 }) {
            // 实时协议引擎仪表卡
            Column({ space: 8 }) {
              Row() {
                Text('端侧双引擎实时状态')
                  .fontSize(Tokens.fsSub)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.fg)
                Blank()
                Text('刷新诊断')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.accent)
                  .onClick(() => {
                    this.refreshStats();
                  })
              }
              .width('100%')

              this.DiagRow('纯算 Fast-Path 命中', this.stats.fastPathHits + ' 次（SM3 + ABogus + WebSign）')
              this.DiagRow('ArkWeb 按需护航', this.stats.webBridgeHits + ' 次（' + (this.stats.webBridgeReady ? '运行中' : '休眠待命 · 零占用') + '）')
              this.DiagRow('访客 ttwid / webid', (this.stats.hasTtwid ? '已就绪' : '待获取') + ' / ' + (this.stats.hasWebid ? '已就绪' : '待获取'))
              this.DiagRow('高阶身份 UIFID', this.stats.hasUifid ? '已铸造（支持详情/评论/主页）' : '等待 ArkWeb 静默同步')
              this.DiagRow('账号登录态', this.stats.isLoggedIn ? '已登录（支持关注/互动/评论）' : '游客免登模式')

              Row({ space: 10 }) {
                Text('重载 ArkWeb 护航内核')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => {
                    Haptics.tap();
                    DouWebBridge.reloadBridge();
                    Toast.info('正在重载 ArkWeb 身份引擎...');
                  })

                Text('打开验证 / 登录页')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.fg)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.surface2)
                  .onClick(() => {
                    Haptics.tap();
                    this.stack.pushPathByName('login', new Object());
                  })
              }
              .width('100%')
              .padding({ top: 4 })
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            SettingsToggleCard({
              icon: $r('sys.symbol.bolt_fill'),
              title: '启用 ArkWeb 风控自愈兜底',
              subtitle: '纯算受限时自动由系统内置 Chromium 运行官方 bdms 续签',
              isOn: this.arkWebOn,
              onChanged: (v: boolean) => {
                this.arkWebOn = v;
                const cfg: AppSettings = PrefsStore.settings();
                cfg.arkWebFallbackOn = v;
                PrefsStore.saveSettings(cfg);
              }
            })

            // 本机配置 JSON 导出 / 导入
            Column({ space: 10 }) {
              Text('本机配置备份与恢复')
                .fontSize(Tokens.fsSub)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
                .width('100%')
              Row({ space: 10 }) {
                Text('导出配置到剪贴板')
                  .fontSize(Tokens.fsFoot)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accentSoft)
                  .onClick(() => {
                    Haptics.success();
                    Format.copyText(PrefsStore.exportBackupJson());
                    Toast.ok('配置 JSON 已复制到剪贴板');
                  })
              }
              .width('100%')

              TextArea({ text: this.importJson, placeholder: '粘贴导出的 JSON 配置以一键恢复...' })
                .width('100%')
                .height(84)
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.fg)
                .backgroundColor(Tokens.surface2)
                .borderRadius(Tokens.rMd)
                .padding(8)
                .onChange((v: string) => {
                  this.importJson = v;
                })

              Text('导入并覆盖本机设置')
                .fontSize(Tokens.fsFoot)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.accentInk)
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding({ top: 9, bottom: 9 })
                .borderRadius(Tokens.rPill)
                .backgroundColor(Tokens.accent)
                .onClick(() => {
                  if (PrefsStore.importBackupJson(this.importJson)) {
                    Haptics.success();
                    Toast.ok('配置恢复成功');
                    this.importJson = '';
                  } else {
                    Toast.err('JSON 格式无效');
                  }
                })
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))

            // 开源与隐私声明
            Column({ space: 6 }) {
              Text('抖音山寨版 v1.1.0 (DouFlow) · GPL-3.0 开源')
                .fontSize(Tokens.fsSub)
                .fontWeight(FontWeight.Bold)
                .fontColor(Tokens.fg)
              Text('100% 鸿蒙原生（HarmonyOS NEXT API 26 / ArkTS / 零第三方 ohpm 依赖）。极简纯净刷视频体验，所有账号凭据、收藏、历史与设置仅保存在当前设备本地，不经任何中转服务器。本项目仅用于鸿蒙原生技术研究与个人学习交流。')
                .fontSize(Tokens.fsCaption)
                .fontColor(Tokens.dim2)
                .lineHeight(18)
            }
            .width('100%')
            .padding(14)
            .borderRadius(Tokens.rCard)
            .backgroundColor(Mat.cardBg(this.hdsOn))
            .border(Mat.cardBorder(this.hdsOn))
            .alignItems(HorizontalAlign.Start)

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

  @Builder
  private DiagRow(label: string, val: string) {
    Row() {
      Text(label).fontSize(Tokens.fsCaption).fontColor(Tokens.dim2)
      Blank()
      Text(val).fontSize(Tokens.fsCaption).fontWeight(FontWeight.Medium).fontColor(Tokens.fg)
    }
    .width('100%')
    .padding({ top: 2, bottom: 2 })
  }
}
