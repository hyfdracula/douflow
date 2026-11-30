import { webview } from '@kit.ArkWeb';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { PrefsStore } from '../storage/PrefsStore';

const TAG: string = 'DouWebBridge';
export const DOUYIN_WEB_UA: string =
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/146.0.0.0 Safari/537.36';

export interface WebFetchResult {
  ok: boolean;
  status: number;
  body: string;
  needVerify: boolean;
}

/**
 * 按需唤醒 / 空闲自动卸载的端侧 ArkWeb 护航引擎：
 * - 日常刷视频时完全不挂载 Chromium，零后台内存与 CPU 占用，确保 120Hz 极致流畅；
 * - 仅在 Fast-Path 遇到 403/空体或需要官方 bdms 签名的写接口（点赞/关注/评论）时按需拉起；
 * - 请求完成并空闲 12 秒后自动卸载 WebView 节点，释放系统渲染进程。
 */
export class DouWebBridge {
  private static controller: webview.WebviewController | null = null;
  private static pageReady: boolean = false;
  private static reqSeq: number = 0;
  private static inFlightCount: number = 0;
  private static idleTimer: number = -1;
  private static cookieSyncListeners: Array<(cookie: string) => void> = [];
  private static lastSyncedCookie: string = '';

  static bindController(ctrl: webview.WebviewController): void {
    DouWebBridge.controller = ctrl;
  }

  static unbindController(): void {
    DouWebBridge.controller = null;
    DouWebBridge.pageReady = false;
    AppStorage.setOrCreate('webBridgeReady', false);
  }

  static ensureMounted(holdMs: number = 14000): void {
    if (!PrefsStore.settings().arkWebFallbackOn) {
      return;
    }
    AppStorage.setOrCreate('webBridgeActive', true);
    DouWebBridge.scheduleIdleUnmount(holdMs);
  }

  private static scheduleIdleUnmount(delayMs: number): void {
    if (DouWebBridge.idleTimer >= 0) {
      clearTimeout(DouWebBridge.idleTimer);
      DouWebBridge.idleTimer = -1;
    }
    DouWebBridge.idleTimer = setTimeout(() => {
      DouWebBridge.idleTimer = -1;
      if (DouWebBridge.inFlightCount <= 0) {
        AppStorage.setOrCreate('webBridgeActive', false);
      } else {
        DouWebBridge.scheduleIdleUnmount(8000);
      }
    }, delayMs);
  }

  static markReady(ready: boolean): void {
    DouWebBridge.pageReady = ready;
    AppStorage.setOrCreate('webBridgeReady', ready);
    if (ready) {
      DouWebBridge.harvestCookiesFromJar();
      DouWebBridge.scheduleIdleUnmount(10000);
    }
  }

  static isReady(): boolean {
    return DouWebBridge.controller !== null && DouWebBridge.pageReady;
  }

  static addCookieListener(fn: (cookie: string) => void): void {
    DouWebBridge.cookieSyncListeners.push(fn);
  }

  static reloadBridge(): void {
    DouWebBridge.ensureMounted(16000);
    if (DouWebBridge.controller !== null) {
      try {
        DouWebBridge.pageReady = false;
        AppStorage.setOrCreate('webBridgeReady', false);
        DouWebBridge.controller.loadUrl('https://www.douyin.com/discover');
      } catch (_e) {
      }
    }
  }

  /** 将用户登录或粘贴的 Cookie 注入 ArkWeb 全局 CookieJar，实现双引擎同一身份 */
  static injectCookieString(cookieStr: string): void {
    const clean: string = cookieStr.trim();
    if (clean === '') {
      return;
    }
    const parts: string[] = clean.split(';');
    for (let i: number = 0; i < parts.length; i++) {
      const seg: string = parts[i].trim();
      const eq: number = seg.indexOf('=');
      if (eq <= 0) {
        continue;
      }
      const k: string = seg.substring(0, eq).trim();
      const v: string = seg.substring(eq + 1).trim();
      if (k === '' || v === '') {
        continue;
      }
      try {
        webview.WebCookieManager.configCookieSync(
          'https://www.douyin.com',
          k + '=' + v + '; Path=/; Domain=.douyin.com'
        );
      } catch (_e) {
      }
    }
    try {
      void webview.WebCookieManager.saveCookieAsync();
    } catch (_e) {
    }
  }

  static clearWebCookies(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync();
      void webview.WebCookieManager.saveCookieAsync();
    } catch (_e) {
    }
  }

  /** 从系统 ArkWeb CookieJar 提取全部 douyin.com 域 Cookie（含 HttpOnly sessionid 与 UIFID） */
  static harvestCookiesFromJar(): string {
    const urls: string[] = [
      'https://www.douyin.com',
      'https://sso.douyin.com',
      'https://live.douyin.com',
      'https://m.douyin.com'
    ];
    const map: Map<string, string> = new Map<string, string>();
    for (let i: number = 0; i < urls.length; i++) {
      try {
        const raw: string = webview.WebCookieManager.fetchCookieSync(urls[i]);
        if (raw === undefined || raw === null || raw === '') {
          continue;
        }
        const parts: string[] = raw.split(';');
        for (let j: number = 0; j < parts.length; j++) {
          const p: string = parts[j].trim();
          const eq: number = p.indexOf('=');
          if (eq <= 0) {
            continue;
          }
          const key: string = p.substring(0, eq).trim();
          const val: string = p.substring(eq + 1).trim();
          if (key !== '' && val !== '') {
            map.set(key, val);
          }
        }
      } catch (_e) {
      }
    }
    const merged: string[] = [];
    map.forEach((v: string, k: string) => {
      merged.push(k + '=' + v);
    });
    const full: string = merged.join('; ');
    if (full !== '' && full !== DouWebBridge.lastSyncedCookie) {
      DouWebBridge.lastSyncedCookie = full;
      for (let i: number = 0; i < DouWebBridge.cookieSyncListeners.length; i++) {
        try {
          DouWebBridge.cookieSyncListeners[i](full);
        } catch (_e) {
        }
      }
    }
    return full;
  }

  private static sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private static unwrapJsString(raw: string): string {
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

  /**
   * 按需拉起同源 https://www.douyin.com 上下文发起 XMLHttpRequest（由官方 bdms 自动签名），
   * 完成并空闲后自动释放 WebView 内存。
   */
  static async fetchSameOrigin(
    urlOrPath: string,
    method: string = 'GET',
    body: string = '',
    contentType: string = 'application/x-www-form-urlencoded; charset=UTF-8'
  ): Promise<WebFetchResult> {
    if (!PrefsStore.settings().arkWebFallbackOn) {
      return { ok: false, status: 0, body: '', needVerify: false };
    }
    DouWebBridge.inFlightCount += 1;
    DouWebBridge.ensureMounted(16000);

    try {
      let waitMs: number = 0;
      while ((!DouWebBridge.pageReady || DouWebBridge.controller === null) && waitMs < 4800) {
        await DouWebBridge.sleep(160);
        waitMs += 160;
      }
      if (!DouWebBridge.pageReady || DouWebBridge.controller === null) {
        return { ok: false, status: 0, body: '', needVerify: false };
      }

      DouWebBridge.reqSeq += 1;
      const reqId: string = 'df_' + DouWebBridge.reqSeq;
      const urlLiteral: string = JSON.stringify(urlOrPath);
      const methodLiteral: string = JSON.stringify(method);
      const bodyLiteral: string = JSON.stringify(body);
      const ctLiteral: string = JSON.stringify(contentType);

      const script: string =
        '(function(){' +
        'window.__dfRes = window.__dfRes || {};' +
        'var id = ' + JSON.stringify(reqId) + ';' +
        'try {' +
        '  var xhr = new XMLHttpRequest();' +
        '  xhr.open(' + methodLiteral + ', ' + urlLiteral + ', true);' +
        '  xhr.withCredentials = true;' +
        '  if (' + methodLiteral + ' === "POST") { xhr.setRequestHeader("Content-Type", ' + ctLiteral + '); }' +
        '  xhr.onreadystatechange = function(){' +
        '    if (xhr.readyState === 4) {' +
        '      window.__dfRes[id] = JSON.stringify({s: xhr.status || 0, b: xhr.responseText || ""});' +
        '    }' +
        '  };' +
        '  xhr.onerror = function(){ window.__dfRes[id] = JSON.stringify({s: -1, b: ""}); };' +
        '  xhr.ontimeout = function(){ window.__dfRes[id] = JSON.stringify({s: -2, b: ""}); };' +
        '  xhr.timeout = 8000;' +
        '  xhr.send(' + methodLiteral + ' === "POST" ? ' + bodyLiteral + ' : null);' +
        '} catch(err) {' +
        '  window.__dfRes[id] = JSON.stringify({s: -3, b: String(err)});' +
        '}' +
        'return "started";' +
        '})();';

      try {
        await DouWebBridge.controller.runJavaScript(script);
      } catch (e) {
        hilog.warn(0x0000, TAG, 'runJavaScript start err: %{public}s', String(e));
        return { ok: false, status: 0, body: '', needVerify: false };
      }

      const pollScript: string =
        '(function(){' +
        'var m = window.__dfRes; if (!m) return "";' +
        'var v = m[' + JSON.stringify(reqId) + '];' +
        'if (v !== undefined) { delete m[' + JSON.stringify(reqId) + ']; return v; }' +
        'return "";' +
        '})();';

      for (let i: number = 0; i < 55; i++) {
        await DouWebBridge.sleep(100);
        if (DouWebBridge.controller === null) {
          return { ok: false, status: 0, body: '', needVerify: false };
        }
        try {
          const raw: string = await DouWebBridge.controller.runJavaScript(pollScript);
          const payload: string = DouWebBridge.unwrapJsString(raw);
          if (payload !== '') {
            const parsed: Record<string, Object> = JSON.parse(payload) as Record<string, Object>;
            const status: number = typeof parsed['s'] === 'number' ? (parsed['s'] as number) : 0;
            const respBody: string = typeof parsed['b'] === 'string' ? (parsed['b'] as string) : '';
            const needVerify: boolean = respBody.indexOf('verify_check') >= 0 ||
              respBody.indexOf('middle-page') >= 0 ||
              respBody.indexOf('verify_data') >= 0;
            DouWebBridge.harvestCookiesFromJar();
            return {
              ok: status >= 200 && status < 300 && respBody.length > 2 && !needVerify,
              status: status,
              body: respBody,
              needVerify: needVerify
            };
          }
        } catch (_e) {
        }
      }
      return { ok: false, status: 0, body: '', needVerify: false };
    } finally {
      DouWebBridge.inFlightCount = Math.max(0, DouWebBridge.inFlightCount - 1);
      DouWebBridge.scheduleIdleUnmount(12000);
    }
  }
}

/**
 * 按需挂载的 1x1 隐形 ArkWeb 身份铸造宿主（空闲时完全卸载，零后台内存占用）。
 */
@Component
export struct DouWebBridgeHost {
  private ctrl: webview.WebviewController = new webview.WebviewController();

  aboutToAppear(): void {
    DouWebBridge.bindController(this.ctrl);
  }

  aboutToDisappear(): void {
    DouWebBridge.unbindController();
  }

  build() {
    Web({ src: 'https://www.douyin.com/discover', controller: this.ctrl })
      .width(1)
      .height(1)
      .opacity(0.01)
      .hitTestBehavior(HitTestMode.None)
      .javaScriptAccess(true)
      .domStorageAccess(true)
      .databaseAccess(true)
      .imageAccess(false)
      .mediaPlayGestureAccess(true)
      .mixedMode(MixedMode.Compatible)
      .onControllerAttached(() => {
        try {
          this.ctrl.setCustomUserAgent(DOUYIN_WEB_UA);
          const savedCookie: string = PrefsStore.getCookie();
          if (savedCookie !== '') {
            DouWebBridge.injectCookieString(savedCookie);
          }
        } catch (_e) {
        }
      })
      .onPageEnd(() => {
        DouWebBridge.markReady(true);
        setTimeout(() => {
          DouWebBridge.harvestCookiesFromJar();
        }, 1000);
      })
  }
}
