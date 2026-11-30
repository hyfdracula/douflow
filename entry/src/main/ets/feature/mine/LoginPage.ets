import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { HdsNavDestination } from '@kit.UIDesignKit';
import { SubPageHeader } from '../../common/Chrome';
import { Haptics } from '../../common/Haptics';
import { Mat } from '../../common/Mat';
import { MOTION_VIVID } from '../../common/Motion';
import { SafeArea } from '../../common/SafeArea';
import { SegmentOption, SlidingSegment } from '../../common/SlidingSegment';
import { Toast } from '../../common/Toast';
import { Tokens } from '../../common/Tokens';
import { DouAuthor, SavedAccountEntry } from '../../common/Types';
import { DouInteractApi } from '../../core/api/DouInteractApi';
import { DouMediaSaver } from '../../core/api/DouMediaSaver';
import { DouHttp } from '../../core/net/DouHttp';
import { DOUYIN_WEB_UA, DouWebBridge } from '../../core/net/DouWebBridge';
import { PrefsStore } from '../../core/storage/PrefsStore';

const LOGIN_MODES: SegmentOption[] = [
  { id: 'qr', label: '扫码登录' },
  { id: 'sms', label: '手机验证码' }
];

const DOUYIN_LOGIN_URL: string = 'https://www.douyin.com/user/self';

/**
 * 极简原生抖音登录页（单 ArkWeb 驱动双原生模式，轻快零冗余）：
 * - 默认「扫码登录」：精准提取抖音官方登录窗中的真实正方形二维码（严格校验尺寸 >= 120px 与弹窗上下文，
 *   绝不误抓导航 Logo），自动跟随官方状态轮询（等待扫码 / 已扫码请确认 / 已过期一键刷新），
 *   配合鸿蒙原生 SaveButton 一键存相册，同一部手机也能在抖音扫相册快速登录；
 * - 「手机验证码」：原生 +86 手机号 + 6 位短信验证码表单，自动切至 +86 区号并驱动官方发码；
 *   若触发抖音滑块安全验证，在原位清晰展开验证窗口，手动滑动通过后自动收起并续发；
 * - 右上角抽屉支持本机多账号一键切换与手动 Cookie 导入。
 */
@Component
export struct LoginPage {
  @Consume('stack') stack: NavPathStack;
  @StorageLink('bottomInset') bottomInset: number = 20;
  @StorageLink('hdsOn') hdsOn: boolean = true;
  @StorageLink('themeDark') themeDark: boolean = false;
  @StorageLink('motionMode') motionMode: string = MOTION_VIVID;

  @State private mode: string = 'qr';

  // 扫码登录状态
  @State private qrState: string = 'loading'; // 'loading' | 'waiting' | 'scanned' | 'success' | 'expired' | 'error'
  @State private qrImageSrc: string = '';
  @State private qrStatusTip: string = '正在获取抖音登录二维码...';
  @State private qrSaving: boolean = false;

  // 手机验证码登录状态
  @State private phone: string = '';
  @State private smsCode: string = '';
  @State private smsCountdown: number = 0;
  @State private smsSending: boolean = false;
  @State private smsLoggingIn: boolean = false;
  @State private webReady: boolean = false;
  @State private smsTip: string = '输入中国大陆手机号，直接发送官方短信验证码';
  @State private showVerifyWeb: boolean = false;
  @State private verifyWebReason: string = '';

  // 多账号 / Cookie 抽屉
  @State private moreSheetOpen: boolean = false;
  @State private savedAccounts: SavedAccountEntry[] = [];
  @State private cookieInput: string = '';

  private loginCtrl: webview.WebviewController = new webview.WebviewController();
  private qrPollTimer: number = -1;
  private cookiePollTimer: number = -1;
  private countdownTimer: number = -1;
  private captchaWatchTimer: number = -1;
  private qrWaitTicks: number = 0;
  private captured: boolean = false;
  private disposed: boolean = false;

  aboutToAppear(): void {
    SafeArea.syncSystemBar(Tokens.isDark, Tokens.bg);
    this.savedAccounts = PrefsStore.loadSavedAccounts();
    this.startCookiePolling();
    this.startQrObserver();
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.clearAllTimers();
    const tab: number = AppStorage.get<number>('shellTab') ?? 0;
    if (tab === 0) {
      SafeArea.syncSystemBar(true, '#050608');
    }
  }

  private clearAllTimers(): void {
    if (this.qrPollTimer >= 0) {
      clearInterval(this.qrPollTimer);
      this.qrPollTimer = -1;
    }
    if (this.cookiePollTimer >= 0) {
      clearInterval(this.cookiePollTimer);
      this.cookiePollTimer = -1;
    }
    if (this.countdownTimer >= 0) {
      clearInterval(this.countdownTimer);
      this.countdownTimer = -1;
    }
    if (this.captchaWatchTimer >= 0) {
      clearInterval(this.captchaWatchTimer);
      this.captchaWatchTimer = -1;
    }
  }

  private startCookiePolling(): void {
    if (this.cookiePollTimer >= 0) {
      clearInterval(this.cookiePollTimer);
    }
    this.cookiePollTimer = setInterval(() => {
      void this.checkWebLogin(false);
    }, 1500);
  }

  private startQrObserver(): void {
    if (this.qrPollTimer >= 0) {
      clearInterval(this.qrPollTimer);
    }
    this.qrWaitTicks = 0;
    this.qrPollTimer = setInterval(() => {
      void this.pollOfficialQrFromDom();
    }, 1100);
  }

  private unwrapJs(raw: string): string {
    if (raw === '' || raw === 'null' || raw === 'undefined' || raw === '""') {
      return '';
    }
    if (raw.startsWith('"') && raw.endsWith('"')) {
      try {
        const parsed: Object = JSON.parse(raw) as Object;
        return typeof parsed === 'string' ? parsed : raw;
      } catch (_e) {
        return raw;
      }
    }
    return raw;
  }

  private refreshQr(): void {
    Haptics.tap();
    this.qrImageSrc = '';
    this.qrState = 'loading';
    this.qrWaitTicks = 0;
    this.qrStatusTip = '正在刷新抖音登录二维码...';
    try {
      this.loginCtrl.loadUrl(DOUYIN_LOGIN_URL + '?_r=' + Date.now());
    } catch (_e) {
    }
    this.startQrObserver();
  }

  private injectQrInterceptor(): void {
    const hookJs: string =
      '(function(){' +
      'if (window.__dfQrHooked) return "1";' +
      'window.__dfQrHooked = true;' +
      'window.__dfCapturedQr = "";' +
      'window.__dfCapturedSt = "";' +
      'var inspect = function(url, text){' +
      '  if (!url || !text || text.charAt(0) !== "{") return;' +
      '  if (url.indexOf("get_qrcode") >= 0) {' +
      '    try {' +
      '      var j = JSON.parse(text);' +
      '      var d = j && j.data ? j.data : j;' +
      '      if (d && typeof d.qrcode === "string" && d.qrcode.length > 500) {' +
      '        window.__dfCapturedQr = d.qrcode.indexOf("data:image/") === 0 ? d.qrcode : ("data:image/png;base64," + d.qrcode);' +
      '        window.__dfCapturedSt = "wait";' +
      '      }' +
      '    } catch(e) {}' +
      '  } else if (url.indexOf("check_qrconnect") >= 0) {' +
      '    try {' +
      '      var j2 = JSON.parse(text);' +
      '      var d2 = j2 && j2.data ? j2.data : j2;' +
      '      if (d2 && d2.status !== undefined) {' +
      '        var s = String(d2.status).toLowerCase();' +
      '        if (s === "2" || s === "scanned") window.__dfCapturedSt = "scanned";' +
      '        else if (s === "3" || s === "confirmed") window.__dfCapturedSt = "success";' +
      '        else if (s === "4" || s === "5" || s === "expired") window.__dfCapturedSt = "expired";' +
      '      }' +
      '    } catch(e) {}' +
      '  }' +
      '};' +
      'var origOpen = XMLHttpRequest.prototype.open;' +
      'XMLHttpRequest.prototype.open = function(m, u){ this.__dfUrl = String(u || ""); return origOpen.apply(this, arguments); };' +
      'var origSend = XMLHttpRequest.prototype.send;' +
      'XMLHttpRequest.prototype.send = function(){' +
      '  this.addEventListener("load", function(){ try { inspect(this.__dfUrl, this.responseText); } catch(e){} });' +
      '  return origSend.apply(this, arguments);' +
      '};' +
      'if (window.fetch) {' +
      '  var origFetch = window.fetch;' +
      '  window.fetch = function(input, init){' +
      '    var u = typeof input === "string" ? input : (input && input.url ? input.url : "");' +
      '    return origFetch.apply(this, arguments).then(function(resp){' +
      '      if (u.indexOf("get_qrcode") >= 0 || u.indexOf("check_qrconnect") >= 0) {' +
      '        try { resp.clone().text().then(function(t){ inspect(u, t); }); } catch(e){}' +
      '      }' +
      '      return resp;' +
      '    });' +
      '  };' +
      '}' +
      'return "ok";' +
      '})()';
    try {
      void this.loginCtrl.runJavaScript(hookJs);
    } catch (_e) {
    }
  }

  /**
   * 精准获取抖音官方登录二维码：
   * 1. 首选 XHR/fetch 拦截到的官方 get_qrcode 原生 Base64 PNG（零误抓、毫秒级秒出）；
   * 2. 兜底严格匹配登录窗内 data:image/png;base64 正方形二维码图片（naturalWidth >= 140 且排除静态 CDN 图标）。
   */
  private async pollOfficialQrFromDom(): Promise<void> {
    if (this.disposed || this.captured) {
      return;
    }
    this.qrWaitTicks += 1;
    this.injectQrInterceptor();

    const script: string =
      '(function(){' +
      'try {' +
      '  var bodyText = document.body ? (document.body.innerText || "") : "";' +
      '  var st = window.__dfCapturedSt || "wait";' +
      '  if (bodyText.indexOf("已扫码") >= 0 || bodyText.indexOf("请在手机上确认") >= 0) st = "scanned";' +
      '  else if (bodyText.indexOf("二维码已失效") >= 0 || bodyText.indexOf("已过期") >= 0) st = "expired";' +
      '  if (window.__dfCapturedQr && window.__dfCapturedQr.length > 500) {' +
      '    return JSON.stringify({ st: st, src: window.__dfCapturedQr, via: "hook" });' +
      '  }' +
      '  var bestSrc = "";' +
      '  var bestScore = -1;' +
      '  var dbg = [];' +
      '  var imgs = document.querySelectorAll("img");' +
      '  for (var i = 0; i < imgs.length; i++) {' +
      '    var img = imgs[i];' +
      '    var s = img.currentSrc || img.src || "";' +
      '    if (s.indexOf("data:image/") !== 0) continue;' +
      '    var w = img.naturalWidth || 0;' +
      '    var h = img.naturalHeight || 0;' +
      '    var alt = ((img.alt || "") + " " + (img.className || "")).toLowerCase();' +
      '    dbg.push(w + "x" + h + ":len=" + s.length + ":" + alt.slice(0, 28));' +
      '    if (w < 140 || h < 140 || Math.abs(w - h) > 16 || s.length < 3000) continue;' +
      '    var score = s.length + w * 10;' +
      '    if (alt.indexOf("二维码") >= 0 || alt.indexOf("qr") >= 0) score += 50000;' +
      '    if (score > bestScore) { bestScore = score; bestSrc = s; }' +
      '  }' +
      '  if (!bestSrc) {' +
      '    var cvs = document.querySelectorAll("canvas");' +
      '    for (var j = 0; j < cvs.length; j++) {' +
      '      var cv = cvs[j];' +
      '      if (cv.width >= 140 && cv.height >= 140 && Math.abs(cv.width - cv.height) <= 16) {' +
      '        try { var data = cv.toDataURL("image/png"); if (data.length > 3000) { bestSrc = data; break; } } catch(e) {}' +
      '      }' +
      '    }' +
      '  }' +
      '  return JSON.stringify({ st: st, src: bestSrc, via: bestSrc ? "dom" : "none", dbg: dbg.slice(0, 6) });' +
      '} catch(e) { return ""; }' +
      '})()';

    try {
      const raw: string = await this.loginCtrl.runJavaScript(script);
      const txt: string = this.unwrapJs(raw);
      if (txt === '' || !txt.startsWith('{')) {
        if (this.qrWaitTicks >= 28 && this.qrImageSrc === '') {
          this.qrState = 'error';
          this.qrStatusTip = '二维码加载超时，请点击刷新或切换「手机验证码」登录';
        }
        return;
      }
      const parsed: Record<string, Object> = JSON.parse(txt) as Record<string, Object>;
      const st: string = typeof parsed['st'] === 'string' ? (parsed['st'] as string) : 'wait';
      const src: string = typeof parsed['src'] === 'string' ? (parsed['src'] as string) : '';
      const via: string = typeof parsed['via'] === 'string' ? (parsed['via'] as string) : '';
      if (this.qrWaitTicks === 4 || this.qrWaitTicks === 10 || (src.length > 500 && this.qrImageSrc === '')) {
        hilog.info(0x0000, 'LoginPage', 'qr tick=%{public}d via=%{public}s len=%{public}d dbg=%{public}s',
          this.qrWaitTicks, via, src.length, JSON.stringify(parsed['dbg'] ?? []));
      }

      if (src.startsWith('data:image/') && src.length > 1000) {
        if (this.qrImageSrc !== src) {
          this.qrImageSrc = src;
        }
        if (st === 'scanned') {
          if (this.qrState !== 'scanned') {
            this.qrState = 'scanned';
            this.qrStatusTip = '已扫码！请在抖音 App 中点击「确认登录」';
            Haptics.confirm();
          }
        } else if (st === 'success') {
          this.qrState = 'success';
          this.qrStatusTip = '已确认授权，正在同步凭证...';
          void this.checkWebLogin(false);
        } else if (st === 'expired') {
          this.qrState = 'expired';
          this.qrStatusTip = '二维码已过期，点击刷新重新生成';
        } else if (this.qrState !== 'waiting') {
          this.qrState = 'waiting';
          this.qrStatusTip = '请使用抖音 App 扫一扫，或保存相册后识别登录';
        }
      } else if (this.qrWaitTicks >= 28 && this.qrImageSrc === '') {
        this.qrState = 'error';
        this.qrStatusTip = '二维码加载较慢，请点击刷新或切换「手机验证码」';
      }
    } catch (_e) {
    }
  }

  private async saveQrToAlbum(allowAlbum: boolean): Promise<void> {
    if (this.qrSaving || this.qrImageSrc === '') {
      return;
    }
    this.qrSaving = true;
    Haptics.tap();
    const ok: boolean = await DouMediaSaver.savePngBase64ToAlbum(this.qrImageSrc, allowAlbum);
    this.qrSaving = false;
    if (ok) {
      Haptics.success();
      Toast.ok('二维码已存入相册，打开抖音扫一扫选相册即可登录');
    } else {
      Toast.err('二维码保存失败，请截图后在抖音扫码');
    }
  }

  // ==================== 手机验证码原生驱动 ====================

  private async ensureChinaDialCode(): Promise<void> {
    const dialJs: string =
      '(function(){' +
      'try {' +
      '  var all = document.querySelectorAll("span,div,button");' +
      '  var cur = null;' +
      '  for (var i = 0; i < all.length; i++) {' +
      '    var t = (all[i].innerText || "").trim();' +
      '    if (/^\\+\\d{1,4}$/.test(t) && t !== "+86") { cur = all[i]; break; }' +
      '  }' +
      '  if (!cur) return "OK_86";' +
      '  cur.click();' +
      '  return "OPENED";' +
      '} catch(e) { return "ERR"; }' +
      '})()';
    try {
      const r: string = this.unwrapJs(await this.loginCtrl.runJavaScript(dialJs));
      if (r === 'OPENED') {
        await this.sleep(320);
        const pick86Js: string =
          '(function(){' +
          'var items = document.querySelectorAll("li,div,span,p");' +
          'for (var i = 0; i < items.length; i++) {' +
          '  var t = (items[i].innerText || "").trim();' +
          '  if (t.indexOf("+86") >= 0 && t.length <= 24) { items[i].click(); return "PICKED"; }' +
          '}' +
          'return "MISS";' +
          '})()';
        await this.loginCtrl.runJavaScript(pick86Js);
        await this.sleep(220);
      }
    } catch (_e) {
    }
  }

  private async sendSmsCode(): Promise<void> {
    const cleanPhone: string = this.phone.replace(/\D/g, '');
    if (cleanPhone.length !== 11 || !cleanPhone.startsWith('1')) {
      Haptics.warn();
      Toast.err('请输入正确的 11 位中国大陆手机号');
      return;
    }
    if (this.smsSending || this.smsCountdown > 0) {
      return;
    }
    Haptics.tap();
    this.smsSending = true;
    this.smsTip = '正在请求抖音发送短信验证码...';

    let waited: number = 0;
    while (!this.webReady && waited < 4000) {
      await this.sleep(250);
      waited += 250;
    }

    // 先自动把海外默认区号（如 +1）切回 +86
    await this.ensureChinaDialCode();

    const driverJs: string =
      '(function(phone){' +
      'try {' +
      '  var setVal = function(el, val){' +
      '    var setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value").set;' +
      '    el.focus(); setter.call(el, val);' +
      '    el.dispatchEvent(new Event("input", {bubbles:true}));' +
      '    el.dispatchEvent(new Event("change", {bubbles:true}));' +
      '  };' +
      '  var tabs = document.querySelectorAll("div,span,li,button,a,p");' +
      '  for (var i = 0; i < tabs.length; i++) {' +
      '    var tx = (tabs[i].innerText || "").trim();' +
      '    if (tx === "验证码登录") { tabs[i].click(); break; }' +
      '  }' +
      '  var inputs = document.querySelectorAll("input");' +
      '  var phoneInput = null;' +
      '  for (var j = 0; j < inputs.length; j++) {' +
      '    var ph = (inputs[j].placeholder || "") + " " + (inputs[j].name || "");' +
      '    if (ph.indexOf("手机") >= 0 || ph.indexOf("mobile") >= 0) { phoneInput = inputs[j]; break; }' +
      '  }' +
      '  if (!phoneInput) return "NO_INPUT";' +
      '  setVal(phoneInput, phone);' +
      '  var btns = document.querySelectorAll("button,span,div,a");' +
      '  for (var k = 0; k < btns.length; k++) {' +
      '    var bt = (btns[k].innerText || "").trim();' +
      '    if (bt === "获取验证码" || bt === "重新发送" || bt === "发送验证码") { btns[k].click(); return "CLICKED"; }' +
      '  }' +
      '  return "NO_BTN";' +
      '} catch(e) { return "ERR:" + String(e); }' +
      '})(' + JSON.stringify(cleanPhone) + ')';

    let actionRes: string = '';
    try {
      actionRes = this.unwrapJs(await this.loginCtrl.runJavaScript(driverJs));
    } catch (_e) {
      actionRes = 'ERR';
    }

    if (actionRes !== 'CLICKED') {
      this.smsSending = false;
      this.showVerifyWeb = true;
      this.verifyWebReason = '请在下方官方登录框内输入手机号并点击获取验证码';
      this.smsTip = '已为你展开官方验证框，登录成功后会自动同步';
      return;
    }

    for (let i: number = 0; i < 6; i++) {
      await this.sleep(450);
      if (this.disposed) {
        return;
      }
      const probe: string = await this.probeSmsDomState();
      if (probe === 'SENT') {
        this.smsSending = false;
        this.startSmsCountdown();
        Haptics.success();
        Toast.ok('短信验证码已发送，请查收');
        this.smsTip = '验证码已发送至 +86 ' + cleanPhone.substring(0, 3) + '****' + cleanPhone.substring(7);
        return;
      }
      if (probe === 'CAPTCHA') {
        this.smsSending = false;
        this.showVerifyWeb = true;
        this.verifyWebReason = '抖音触发安全滑块验证，请手动滑动完成后自动发送验证码';
        this.smsTip = '请在下方完成安全验证，通过后自动发码';
        this.startCaptchaWatch();
        return;
      }
    }

    this.smsSending = false;
    this.startSmsCountdown();
    this.smsTip = '已提交发码请求；若未收到可点右侧「安全验证窗」查看滑块验证';
  }

  private async probeSmsDomState(): Promise<string> {
    const probeJs: string =
      '(function(){' +
      'var hasCap = !!(document.querySelector(".captcha_verify_container,#captcha_container,[class*=secsdk-captcha],[id*=bdturing],iframe[src*=verify],iframe[src*=captcha]"));' +
      'if (hasCap) return "CAPTCHA";' +
      'var txt = (document.body ? document.body.innerText : "") || "";' +
      'if (/\\d+\\s*[sS秒]/.test(txt) || txt.indexOf("重新获取") >= 0 || txt.indexOf("已发送") >= 0) return "SENT";' +
      'return "WAIT";' +
      '})()';
    try {
      return this.unwrapJs(await this.loginCtrl.runJavaScript(probeJs));
    } catch (_e) {
      return 'WAIT';
    }
  }

  private startCaptchaWatch(): void {
    if (this.captchaWatchTimer >= 0) {
      clearInterval(this.captchaWatchTimer);
    }
    let ticks: number = 0;
    this.captchaWatchTimer = setInterval(() => {
      ticks += 1;
      if (ticks > 90 || this.disposed) {
        clearInterval(this.captchaWatchTimer);
        this.captchaWatchTimer = -1;
        return;
      }
      void this.pollCaptchaDone();
    }, 800);
  }

  private async pollCaptchaDone(): Promise<void> {
    const st: string = await this.probeSmsDomState();
    if (st === 'SENT') {
      if (this.captchaWatchTimer >= 0) {
        clearInterval(this.captchaWatchTimer);
        this.captchaWatchTimer = -1;
      }
      this.showVerifyWeb = false;
      this.startSmsCountdown();
      Haptics.success();
      Toast.ok('验证通过，短信验证码已发送');
      this.smsTip = '验证已通过，请输入收到的短信验证码';
    }
  }

  private startSmsCountdown(): void {
    this.smsCountdown = 60;
    if (this.countdownTimer >= 0) {
      clearInterval(this.countdownTimer);
    }
    this.countdownTimer = setInterval(() => {
      if (this.smsCountdown <= 1) {
        this.smsCountdown = 0;
        clearInterval(this.countdownTimer);
        this.countdownTimer = -1;
      } else {
        this.smsCountdown -= 1;
      }
    }, 1000);
  }

  private async submitSmsLogin(): Promise<void> {
    const cleanPhone: string = this.phone.replace(/\D/g, '');
    const cleanCode: string = this.smsCode.replace(/\D/g, '');
    if (cleanPhone.length !== 11) {
      Haptics.warn();
      Toast.err('请先输入 11 位手机号');
      return;
    }
    if (cleanCode.length < 4) {
      Haptics.warn();
      Toast.err('请输入完整的短信验证码');
      return;
    }
    if (this.smsLoggingIn) {
      return;
    }
    Haptics.confirm();
    this.smsLoggingIn = true;
    this.smsTip = '正在验证并登录抖音...';

    const submitJs: string =
      '(function(code){' +
      'try {' +
      '  var setVal = function(el, val){' +
      '    var setter = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value").set;' +
      '    el.focus(); setter.call(el, val);' +
      '    el.dispatchEvent(new Event("input", {bubbles:true}));' +
      '    el.dispatchEvent(new Event("change", {bubbles:true}));' +
      '  };' +
      '  var inputs = document.querySelectorAll("input");' +
      '  var codeInput = null;' +
      '  for (var i = 0; i < inputs.length; i++) {' +
      '    var ph = (inputs[i].placeholder || "") + " " + (inputs[i].name || "");' +
      '    if (ph.indexOf("验证码") >= 0 || ph.indexOf("code") >= 0) { codeInput = inputs[i]; break; }' +
      '  }' +
      '  if (!codeInput) return "NO_CODE_INPUT";' +
      '  setVal(codeInput, code);' +
      '  var btns = document.querySelectorAll("button,div,span");' +
      '  for (var k = 0; k < btns.length; k++) {' +
      '    var tx = (btns[k].innerText || "").trim();' +
      '    if (tx === "登录" || tx === "登录/注册" || tx === "立即登录") { btns[k].click(); return "SUBMITTED"; }' +
      '  }' +
      '  return "NO_SUBMIT";' +
      '} catch(e) { return "ERR:" + String(e); }' +
      '})(' + JSON.stringify(cleanCode) + ')';

    try {
      const res: string = this.unwrapJs(await this.loginCtrl.runJavaScript(submitJs));
      if (res !== 'SUBMITTED') {
        this.smsLoggingIn = false;
        this.showVerifyWeb = true;
        this.verifyWebReason = '请在下方官方确认按钮点击登录';
        return;
      }
    } catch (_e) {
      this.smsLoggingIn = false;
      return;
    }

    for (let i: number = 0; i < 8; i++) {
      await this.sleep(500);
      if (this.disposed || this.captured) {
        return;
      }
      await this.checkWebLogin(false);
      if (this.captured) {
        return;
      }
      const st: string = await this.probeSmsDomState();
      if (st === 'CAPTCHA') {
        this.smsLoggingIn = false;
        this.showVerifyWeb = true;
        this.verifyWebReason = '请完成安全验证以继续登录';
        return;
      }
    }

    this.smsLoggingIn = false;
    this.smsTip = '如验证码有误请重新核对，或点「安全验证窗」查看提示';
  }

  private sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  // ==================== 凭证收割与多账号管理 ====================

  private async checkWebLogin(manual: boolean): Promise<void> {
    if (this.captured && !manual) {
      return;
    }
    const ck: string = DouWebBridge.harvestCookiesFromJar();
    if (ck === '') {
      if (manual) {
        Toast.info('尚未检测到登录凭证，请先扫码或完成验证码登录');
      }
      return;
    }
    const hasSession: boolean = ck.indexOf('sessionid=') >= 0 ||
      ck.indexOf('sessionid_ss=') >= 0 ||
      ck.indexOf('sid_tt=') >= 0;

    if (!hasSession) {
      if (manual) {
        DouHttp.mergeCookieString(ck, true);
        Haptics.success();
        Toast.ok('已同步访客风控凭证（UIFID）');
      }
      return;
    }

    this.captured = true;
    this.clearAllTimers();
    DouHttp.mergeCookieString(ck, true);
    this.qrState = 'success';
    this.qrStatusTip = '登录成功，正在同步账号资料...';
    this.smsTip = '登录成功，正在同步账号资料...';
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
    this.moreSheetOpen = false;
    DouHttp.setUserCookie(raw);
    await this.saveCurrentAccount(raw);
    Haptics.success();
    Toast.ok('Cookie 已应用并同步');
    this.stack.pop();
  }

  private switchAccount(acc: SavedAccountEntry): void {
    this.moreSheetOpen = false;
    DouHttp.setUserCookie(acc.cookie);
    AppStorage.setOrCreate('currentUserNick', acc.nickname);
    AppStorage.setOrCreate('currentUserAvatar', acc.avatar);
    AppStorage.setOrCreate('currentUserSecUid', acc.secUid);
    Haptics.success();
    Toast.ok('已切换账号：' + acc.nickname);
    this.stack.pop();
  }

  @Builder
  private moreSheetBuilder() {
    Scroll() {
      Column({ space: 14 }) {
        Text('多账号与高级登录')
          .fontSize(Tokens.fsTitle)
          .fontWeight(FontWeight.Bold)
          .fontColor(Tokens.fg)
          .width('100%')

        if (this.savedAccounts.length > 0) {
          Column({ space: 8 }) {
            Text('已保存账号（本机一键切换）')
              .fontSize(Tokens.fsCaption)
              .fontColor(Tokens.dim2)
              .width('100%')
            ForEach(this.savedAccounts, (acc: SavedAccountEntry) => {
              Row({ space: 12 }) {
                if (acc.avatar !== '') {
                  Image(acc.avatar)
                    .width(38)
                    .height(38)
                    .borderRadius(19)
                    .objectFit(ImageFit.Cover)
                    .backgroundColor(Tokens.surface2)
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    SymbolGlyph($r('sys.symbol.person_fill')).fontSize(18).fontColor([Tokens.accent])
                  }
                  .width(38)
                  .height(38)
                  .borderRadius(19)
                  .backgroundColor(Tokens.accentSoft)
                }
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

        Column({ space: 8 }) {
          Text('手动粘贴 Cookie')
            .fontSize(Tokens.fsSub)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.fg)
            .width('100%')
          TextArea({ text: this.cookieInput, placeholder: '粘贴包含 sessionid / ttwid 的 Cookie...' })
            .width('100%')
            .height(100)
            .fontSize(Tokens.fsFoot)
            .fontColor(Tokens.fg)
            .backgroundColor(Tokens.surface2)
            .borderRadius(Tokens.rMd)
            .padding(10)
            .onChange((v: string) => {
              this.cookieInput = v;
            })
          Text('应用并登录')
            .fontSize(Tokens.fsBody)
            .fontWeight(FontWeight.Bold)
            .fontColor(Tokens.accentInk)
            .width('100%')
            .textAlign(TextAlign.Center)
            .padding({ top: 11, bottom: 11 })
            .borderRadius(Tokens.rPill)
            .backgroundColor(Tokens.accent)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
            .onClick(() => {
              void this.applyManualCookie();
            })
        }
        .width('100%')

        Row().width('100%').height(this.bottomInset + 12)
      }
      .width('100%')
      .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 8 })
    }
    .width('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.Center }) {
        // 1. 完整视口官方 Passport WebView（保持真实 100% x 500 视口以便抖音登录框与二维码立即渲染；
        //    未展开安全验证时藏在不透明原生界面底层零触控拦截，展开时直接前置显示，零重载零闪烁）
        Column() {
          if (this.showVerifyWeb) {
            Column({ space: 8 }) {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.bolt_fill')).fontSize(15).fontColor([Tokens.accent])
                Text(this.verifyWebReason !== '' ? this.verifyWebReason : '安全验证窗口')
                  .fontSize(Tokens.fsCaption)
                  .fontColor('#F2FFFFFF')
                  .layoutWeight(1)
                  .maxLines(2)
                Text('同步凭证')
                  .fontSize(Tokens.fsCaption)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(Tokens.accent)
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(Tokens.rPill)
                  .backgroundColor('#29FE2C55')
                  .onClick(() => {
                    void this.checkWebLogin(true);
                  })
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(16)
                  .fontColor(['#CCFFFFFF'])
                  .padding(6)
                  .onClick(() => {
                    Haptics.soft();
                    this.showVerifyWeb = false;
                  })
              }
              .width('100%')
              .padding({ left: 12, right: 10, top: 10, bottom: 4 })
              .alignItems(VerticalAlign.Center)
            }
            .width('100%')
          }

          Web({ src: DOUYIN_LOGIN_URL, controller: this.loginCtrl })
            .width('100%')
            .height(500)
            .javaScriptAccess(true)
            .domStorageAccess(true)
            .databaseAccess(true)
            .mixedMode(MixedMode.Compatible)
            .onControllerAttached(() => {
              try {
                this.loginCtrl.setCustomUserAgent(DOUYIN_WEB_UA);
              } catch (_e) {
              }
            })
            .onPageBegin(() => {
              this.injectQrInterceptor();
            })
            .onPageEnd(() => {
              this.webReady = true;
              this.injectQrInterceptor();
              void this.pollOfficialQrFromDom();
              void this.checkWebLogin(false);
            })
        }
        .width(this.showVerifyWeb ? '94%' : '100%')
        .borderRadius(this.showVerifyWeb ? Tokens.rLg : 0)
        .clip(this.showVerifyWeb)
        .backgroundColor('#141720')
        .zIndex(this.showVerifyWeb ? 10 : 0)
        .opacity(this.showVerifyWeb ? 1 : 0.01)
        .hitTestBehavior(this.showVerifyWeb ? HitTestMode.Default : HitTestMode.None)

        // 验证窗展开时的半透明暗幕
        if (this.showVerifyWeb) {
          Row()
            .width('100%')
            .height('100%')
            .backgroundColor('#A6000000')
            .zIndex(9)
            .onClick(() => {
              Haptics.soft();
              this.showVerifyWeb = false;
            })
        }

        // 2. 纯原生登录主界面（覆盖在 zIndex(1)，常态 100% 遮挡底层驱动 WebView）
        Column() {
          SubPageHeader({
            title: '登录抖音',
            subtitle: '凭证仅存本机 · 零中转服务器',
            rightLabel: '多账号',
            onBack: () => {
              this.stack.pop();
            },
            onRight: () => {
              this.moreSheetOpen = true;
            }
          })

          // 顶部居中双模式切换胶囊
          Row() {
            SlidingSegment({
              options: LOGIN_MODES,
              selected: this.mode,
              onSelect: (id: string) => {
                this.mode = id;
                if (id === 'qr' && this.qrImageSrc === '' && this.qrState !== 'loading') {
                  this.refreshQr();
                }
              }
            })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ left: Tokens.pagePad, right: Tokens.pagePad, top: 4, bottom: 12 })

          Scroll() {
            Column({ space: 14 }) {
              if (this.mode === 'qr') {
                // ==================== 扫码登录原生卡片 ====================
                Column({ space: 16 }) {
                  // 高清白底二维码相框
                  Stack({ alignContent: Alignment.Center }) {
                    if (this.qrImageSrc !== '') {
                      Image(this.qrImageSrc)
                        .width(196)
                        .height(196)
                        .objectFit(ImageFit.Contain)
                        .borderRadius(8)
                    } else if (this.qrState === 'loading') {
                      Column({ space: 10 }) {
                        LoadingProgress().width(34).height(34).color(Tokens.accent)
                        Text('正在生成二维码').fontSize(Tokens.fsCaption).fontColor('#666B75')
                      }
                      .alignItems(HorizontalAlign.Center)
                    }

                    if (this.qrState === 'expired' || this.qrState === 'error') {
                      Column({ space: 8 }) {
                        SymbolGlyph($r('sys.symbol.arrow_clockwise')).fontSize(28).fontColor(['#FFFFFF'])
                        Text(this.qrState === 'expired' ? '二维码已过期，点击刷新' : '点击重新获取')
                          .fontSize(Tokens.fsCaption)
                          .fontWeight(FontWeight.Medium)
                          .fontColor('#FFFFFF')
                      }
                      .width(214)
                      .height(214)
                      .borderRadius(18)
                      .backgroundColor('#C810131C')
                      .justifyContent(FlexAlign.Center)
                      .onClick(() => {
                        this.refreshQr();
                      })
                    } else if (this.qrState === 'scanned' || this.qrState === 'success') {
                      Column({ space: 8 }) {
                        SymbolGlyph($r('sys.symbol.checkmark_circle_fill')).fontSize(38).fontColor([Tokens.ok])
                        Text(this.qrState === 'success' ? '登录成功' : '已扫码，请确认')
                          .fontSize(Tokens.fsFoot)
                          .fontWeight(FontWeight.Bold)
                          .fontColor('#FFFFFF')
                      }
                      .width(214)
                      .height(214)
                      .borderRadius(18)
                      .backgroundColor('#CC10131C')
                      .justifyContent(FlexAlign.Center)
                    }
                  }
                  .width(214)
                  .height(214)
                  .borderRadius(18)
                  .backgroundColor('#FFFFFF')
                  .border({ width: 1, color: '#1A000000' })
                  .shadow({ radius: 18, color: '#18000000', offsetY: 6 })

                  Text(this.qrStatusTip)
                    .fontSize(Tokens.fsFoot)
                    .fontWeight(this.qrState === 'scanned' ? FontWeight.Bold : FontWeight.Normal)
                    .fontColor(this.qrState === 'scanned' ? Tokens.accent : Tokens.dim)
                    .textAlign(TextAlign.Center)
                    .lineHeight(20)

                  // 快捷操作行：一键保存相册 + 刷新二维码
                  Row({ space: 10 }) {
                    if (this.qrImageSrc !== '') {
                      Row() {
                        SaveButton({
                          icon: SaveIconStyle.FULL_FILLED,
                          text: SaveDescription.SAVE_IMAGE,
                          buttonType: ButtonType.Capsule
                        })
                          .width('100%')
                          .height(42)
                          .fontColor(Tokens.accentInk)
                          .iconColor(Tokens.accentInk)
                          .backgroundColor(Tokens.accent)
                          .onClick((_event: ClickEvent, result: SaveButtonOnClickResult) => {
                            void this.saveQrToAlbum(result === SaveButtonOnClickResult.SUCCESS);
                          })
                      }
                      .layoutWeight(1)
                    }

                    Row({ space: 6 }) {
                      SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                        .fontSize(15)
                        .fontColor([Tokens.fg])
                      Text('刷新二维码')
                        .fontSize(Tokens.fsBody)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(Tokens.fg)
                    }
                    .height(42)
                    .padding({ left: 18, right: 18 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.surface2)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                    .onClick(() => {
                      this.refreshQr();
                    })
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                }
                .width('100%')
                .padding(20)
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
                .alignItems(HorizontalAlign.Center)

                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.info_circle_fill')).fontSize(15).fontColor([Tokens.accent])
                  Text('同一部手机登录：点「保存图片」-> 打开抖音「扫一扫」选相册 -> 点确认后切回本软件即自动登录。')
                    .fontSize(Tokens.fsCaption)
                    .fontColor(Tokens.dim2)
                    .lineHeight(18)
                    .layoutWeight(1)
                }
                .width('100%')
                .padding({ left: 12, right: 12, top: 10, bottom: 10 })
                .borderRadius(Tokens.rCard)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
              } else {
                // ==================== 手机验证码原生表单 ====================
                Column({ space: 14 }) {
                  Row({ space: 10 }) {
                    Text('+86')
                      .fontSize(Tokens.fsSub)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(Tokens.fg)
                      .padding({ left: 4, right: 6 })
                    Row().width(1).height(18).backgroundColor(Tokens.line)
                    TextInput({ text: this.phone, placeholder: '请输入 11 位手机号' })
                      .type(InputType.PhoneNumber)
                      .maxLength(11)
                      .fontSize(Tokens.fsSub)
                      .fontColor(Tokens.fg)
                      .placeholderColor(Tokens.dim2)
                      .backgroundColor(Color.Transparent)
                      .layoutWeight(1)
                      .onChange((v: string) => {
                        this.phone = v;
                      })
                    if (this.phone !== '') {
                      SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
                        .fontSize(17)
                        .fontColor([Tokens.dim2])
                        .onClick(() => {
                          this.phone = '';
                        })
                    }
                  }
                  .width('100%')
                  .height(48)
                  .padding({ left: 14, right: 12 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.surface2)
                  .alignItems(VerticalAlign.Center)

                  Row({ space: 8 }) {
                    TextInput({ text: this.smsCode, placeholder: '输入短信验证码' })
                      .type(InputType.Number)
                      .maxLength(6)
                      .fontSize(Tokens.fsSub)
                      .fontColor(Tokens.fg)
                      .placeholderColor(Tokens.dim2)
                      .backgroundColor(Color.Transparent)
                      .layoutWeight(1)
                      .onChange((v: string) => {
                        this.smsCode = v;
                      })
                      .onSubmit(() => {
                        void this.submitSmsLogin();
                      })

                    Text(this.smsSending
                      ? '发送中...'
                      : (this.smsCountdown > 0 ? (this.smsCountdown + 's 后重发') : '获取验证码'))
                      .fontSize(Tokens.fsFoot)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.smsCountdown > 0 || this.smsSending ? Tokens.dim2 : Tokens.accent)
                      .padding({ left: 12, right: 12, top: 8, bottom: 8 })
                      .borderRadius(Tokens.rPill)
                      .backgroundColor(this.smsCountdown > 0 || this.smsSending ? Tokens.surface3 : Tokens.accentSoft)
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.95 })
                      .onClick(() => {
                        void this.sendSmsCode();
                      })
                  }
                  .width('100%')
                  .height(48)
                  .padding({ left: 14, right: 8 })
                  .borderRadius(Tokens.rMd)
                  .backgroundColor(Tokens.surface2)
                  .alignItems(VerticalAlign.Center)

                  Text(this.smsLoggingIn ? '正在验证登录...' : '立即登录')
                    .fontSize(Tokens.fsSub)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(Tokens.accentInk)
                    .width('100%')
                    .textAlign(TextAlign.Center)
                    .padding({ top: 13, bottom: 13 })
                    .borderRadius(Tokens.rPill)
                    .backgroundColor(Tokens.accent)
                    .opacity(this.smsLoggingIn ? 0.72 : 1)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
                    .onClick(() => {
                      void this.submitSmsLogin();
                    })

                  Row({ space: 6 }) {
                    Text(this.smsTip)
                      .fontSize(Tokens.fsCaption)
                      .fontColor(Tokens.dim2)
                      .layoutWeight(1)
                      .lineHeight(18)
                    Text('安全验证窗')
                      .fontSize(Tokens.fsCaption)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(Tokens.accent)
                      .onClick(() => {
                        Haptics.tap();
                        this.verifyWebReason = '若触发滑块或风控验证，可直接在下方操作';
                        this.showVerifyWeb = true;
                      })
                  }
                  .width('100%')
                  .alignItems(VerticalAlign.Center)
                }
                .width('100%')
                .padding(18)
                .borderRadius(Tokens.rLg)
                .backgroundColor(Mat.cardBg(this.hdsOn))
                .border(Mat.cardBorder(this.hdsOn))
                .shadow(Mat.cardShadow(this.hdsOn))
              }

              Row().width('100%').height(this.bottomInset + 20)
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
        .zIndex(1)

        // 独立 0x0 锚点绑定多账号/Cookie 抽屉
        Row()
          .width(0)
          .height(0)
          .bindSheet($$this.moreSheetOpen, this.moreSheetBuilder(),
            Mat.sheetOpts(this.hdsOn, '64%', () => {
              this.moreSheetOpen = false;
            }, false, true))
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Tokens.bg)
    }
    .hideTitleBar(true)
  }
}
