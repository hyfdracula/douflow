import { webview } from '@kit.ArkWeb';
import { HdsNavDestination } from '@kit.UIDesignKit';
import { SubPageHeader } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { Motion } from '../../common/Motion';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DouAuthor, SavedAccountEntry } from '../../common/Types';
import { DouInteractApi } from '../../core/api/DouInteractApi';
import { DouHttp } from '../../core/net/DouHttp';
import { DOUYIN_WEB_UA, DouWebBridge } from '../../core/net/DouWebBridge';
import { PrefsStore } from '../../core/storage/PrefsStore';

/**
 * 面向小白的零门槛抖音登录页：
 * - 首选内置 ArkWeb 打开抖音官方登录（支持手机验证码 / 抖音扫码登录），
 *   登录完成后自动通过 WebCookieManager 采集全套 Cookie（含 HttpOnly sessionid 与 UIFID）并加密落盘；
 * - 支持一键刷新风控验证态（划完滑块点右上角「同步凭证」即刻生效）；
 * - 底部提供可折叠高级项：多账号切换与手动粘贴 Cookie。
 */
@Component
export struct LoginPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;

  @State private webMode: boolean = true;
  @State private statusText: string = '请使用手机号验证码或抖音 App 扫码登录，成功后自动保存';
  @State private cookieInput: string = '';
  @State private savedAccounts: SavedAccountEntry[] = [];
  @State private loadingWeb: boolean = true;

  private ctrl: webview.WebviewController = new webview.WebviewController();
  private pollTimer: number = -1;
  private captured: boolean = false;

  aboutToAppear(): void {
    this.savedAccounts = PrefsStore.loadSavedAccounts();
    this.startPolling();
  }

  aboutToDisappear(): void {
    this.stopPolling();
  }

  private startPolling(): void {
    this.stopPolling();
    this.pollTimer = setInterval(() => {
      void this.checkWebLogin(false);
    }, 1800);
  }

  private stopPolling(): void {
    if (this.pollTimer >= 0) {
      clearInterval(this.pollTimer);
      this.pollTimer = -1;
    }
  }

  private async checkWebLogin(manual: boolean): Promise<void> {
    if (this.captured && !manual) {
      return;
    }
    const ck: string = DouWebBridge.harvestCookiesFromJar();
    if (ck === '') {
      if (manual) {
        Toast.info('尚未检测到网页凭证，请先在页面内完成登录或验证');
      }
      return;
    }
    const hasSession: boolean = ck.indexOf('sessionid=') >= 0 ||
      ck.indexOf('sessionid_ss=') >= 0 ||
      ck.indexOf('sid_tt=') >= 0;

    if (!hasSession) {
      if (manual) {
        DouHttp.mergeCookieString(ck, true);
        DouWebBridge.reloadBridge();
        Haptics.success();
        Toast.ok('已同步访客与风控凭证（UIFID）');
      }
      return;
    }

    this.captured = true;
    this.stopPolling();
    DouHttp.mergeCookieString(ck, true);
    DouWebBridge.reloadBridge();
    this.statusText = '检测到登录成功，正在同步账号资料...';
    await this.saveCurrentAccount(ck);
    Haptics.success();
    Toast.ok('抖音账号登录成功');
    this.stack.pop();
  }

  private async saveCurrentAccount(cookie: string): Promise<void> {
    const me: DouAuthor | null = await DouInteractApi.fetchCurrentUser();
    const uid: string = me !== null && me.uid !== '' ? me.uid : ('u_' + Date.now());
    const entry: SavedAccountEntry = {
      uid: uid,
      secUid: me !== null ? me.secUid : '',
      nickname: me !== null && me.nickname !== '' ? me.nickname : '已登录抖音账号',
      avatar: me !== null ? me.avatar : '',
      cookie: cookie,
      savedAt: Date.now()
    };
    const list: SavedAccountEntry[] = PrefsStore.loadSavedAccounts();
    const next: SavedAccountEntry[] = [entry];
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].uid !== entry.uid) {
        next.push(list[i]);
      }
    }
    PrefsStore.saveAccounts(next);
    AppStorage.setOrCreate('currentUserNick', entry.nickname);
    AppStorage.setOrCreate('currentUserAvatar', entry.avatar);
    AppStorage.setOrCreate('currentUserSecUid', entry.secUid);
  }

  private async applyManualCookie(): Promise<void> {
    const raw: string = this.cookieInput.trim();
    if (raw === '' || raw.indexOf('=') < 0) {
      Toast.err('请粘贴有效的 Cookie 字符串');
      return;
    }
    DouHttp.setUserCookie(raw);
    await this.saveCurrentAccount(raw);
    Haptics.success();
    Toast.ok('Cookie 已应用并同步双引擎');
    this.stack.pop();
  }

  private switchAccount(acc: SavedAccountEntry): void {
    DouHttp.setUserCookie(acc.cookie);
    AppStorage.setOrCreate('currentUserNick', acc.nickname);
    AppStorage.setOrCreate('currentUserAvatar', acc.avatar);
    AppStorage.setOrCreate('currentUserSecUid', acc.secUid);
    Haptics.success();
    Toast.ok('已切换账号：' + acc.nickname);
    this.stack.pop();
  }

  build() {
    HdsNavDestination() {
      Column() {
        SubPageHeader({
          title: '登录抖音',
          subtitle: '凭证 100% 仅存本机',
          rightLabel: this.webMode ? '同步凭证' : '返回网页',
          onBack: () => {
            this.stack.pop();
          },
          onRight: () => {
            if (this.webMode) {
              void this.checkWebLogin(true);
            } else {
              this.webMode = true;
            }
          }
        })

        // 顶部状态指引条
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.info_circle_fill'))
            .fontSize(15)
            .fontColor([Tokens.accent])
          Text(this.statusText)
            .fontSize(12)
            .fontColor(Tokens.dim)
            .layoutWeight(1)
            .maxLines(2)
          Text(this.webMode ? '多账号 / Cookie' : '网页登录')
            .fontSize(11.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(Tokens.accent)
            .padding({ left: 9, right: 9, top: 4, bottom: 4 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accentSoft)
            .onClick(() => {
              Haptics.tap();
              this.webMode = !this.webMode;
            })
        }
        .width('100%')
        .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 4, bottom: 8 })
        .alignItems(VerticalAlign.Center)

        if (this.webMode) {
          Stack({ alignContent: Alignment.Center }) {
            Web({ src: 'https://www.douyin.com/user/self', controller: this.ctrl })
              .width('100%')
              .height('100%')
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .databaseAccess(true)
              .mixedMode(MixedMode.Compatible)
              .onControllerAttached(() => {
                try {
                  this.ctrl.setCustomUserAgent(DOUYIN_WEB_UA);
                } catch (_e) {
                }
              })
              .onPageBegin(() => {
                this.loadingWeb = true;
              })
              .onPageEnd(() => {
                this.loadingWeb = false;
                void this.checkWebLogin(false);
              })

            if (this.loadingWeb) {
              LoadingProgress().width(32).height(32).color(Tokens.accent)
            }
          }
          .width('100%')
          .layoutWeight(1)
        } else {
          Scroll() {
            Column({ space: 14 }) {
              if (this.savedAccounts.length > 0) {
                Column({ space: 8 }) {
                  Text('已保存账号（本机一键切换）')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .padding({ left: 4 })
                  ForEach(this.savedAccounts, (acc: SavedAccountEntry) => {
                    Row({ space: 12 }) {
                      Image(acc.avatar)
                        .width(40)
                        .height(40)
                        .borderRadius(20)
                        .objectFit(ImageFit.Cover)
                        .backgroundColor(Tokens.surface2)
                      Column({ space: 2 }) {
                        Text(acc.nickname)
                          .fontSize(Tokens.fsBody)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(Tokens.fg)
                        Text('点击立即切换')
                          .fontSize(11.5)
                          .fontColor(Tokens.dim2)
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                      SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(14).fontColor([Tokens.dim2])
                    }
                    .width('100%')
                    .padding(12)
                    .borderRadius(Tokens.rCard)
                    .backgroundColor(Mat.cardBg(this.hdsOn))
                    .border(Mat.cardBorder(this.hdsOn))
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
                    .onClick(() => {
                      this.switchAccount(acc);
                    })
                  }, (acc: SavedAccountEntry) => acc.uid)
                }
                .width('100%')
              }

              Column({ space: 10 }) {
                Text('高级模式：手动粘贴 Cookie')
                  .fontSize(Tokens.fsSub)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.fg)
                Text('供开发者或模拟器调试使用；普通用户请直接使用上方的网页一键登录。')
                  .fontSize(Tokens.fsCaption)
                  .fontColor(Tokens.dim2)
                  .lineHeight(18)

                TextArea({ text: this.cookieInput, placeholder: '粘贴包含 sessionid / ttwid 的完整 Cookie...' })
                  .width('100%')
                  .height(120)
                  .fontSize(Tokens.fsFoot)
                  .fontColor(Tokens.fg)
                  .backgroundColor(Tokens.surface2)
                  .borderRadius(Tokens.rMd)
                  .padding(10)
                  .onChange((v: string) => {
                    this.cookieInput = v;
                  })

                Text('应用并保存 Cookie')
                  .fontSize(Tokens.fsBody)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(Tokens.accentInk)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 12, bottom: 12 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor(Tokens.accent)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                  .onClick(() => {
                    void this.applyManualCookie();
                  })
              }
              .width('100%')
              .padding(16)
              .borderRadius(Tokens.rCard)
              .backgroundColor(Mat.cardBg(this.hdsOn))
              .border(Mat.cardBorder(this.hdsOn))
              .alignItems(HorizontalAlign.Start)
              .transition(Motion.panelTransition('vivid'))
            }
            .width('100%')
            .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8, bottom: this.bottomInset + 24 })
          }
          .layoutWeight(1)
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
  }
}
