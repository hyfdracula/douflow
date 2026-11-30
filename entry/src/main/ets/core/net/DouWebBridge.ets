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
 * 端侧 ArkWeb 真内核护航引擎（身份铸造 + 官方 bdms 自动签名兜底）：
 * - 在后台 1x1 不可见节点静默加载轻量页 https://www.douyin.com/discover（禁图、禁自动播放音频）；
 * - 自动从 WebCookieManager 同步最新 UIFID / ttwid / msToken / sessionid；
 * - 当纯算 Fast-Path 遇到 403 / 空体或写操作（点赞/关注/收藏/发评论）时，
 *   直接在同源 Chromium 页面内发起 XMLHttpRequest，由抖音官方线上 bdms.js 自动补齐签名。
 */
export class DouWebBridge {
  private static controller: webview.WebviewController | null = null;
  private static pageReady: boolean = false;
  private static reqSeq: number = 0;
  private static cookieSyncListeners: Array<(cookie: string) => void> = [];
  private static lastSyncedCookie: string = '';

  static bindController(ctrl: webview.WebviewController): void {
    DouWebBridge.controller = ctrl;
  }

  static unbindController(): void {
    DouWebBridge.controller = null;
    DouWebBridge.pageReady = false;
  }

  static markReady(ready: boolean): void {
    DouWebBridge.pageReady = ready;
    AppStorage.setOrCreate('webBridgeReady', ready);
    if (ready) {
      DouWebBridge.harvestCookiesFromJar();
    }
  }

  static isReady(): boolean {
    return DouWebBridge.controller !== null && DouWebBridge.pageReady;
  }

  static addCookieListener(fn: (cookie: string) => void): void {
    DouWebBridge.cookieSyncListeners.push(fn);
  }

  static reloadBridge(): void {
    if (DouWebBridge.controller !== null) {
      try {
        DouWebBridge.pageReady = false;
        AppStorage.setOrCreate('webBridgeReady', false);
        DouWebBridge.controller.loadUrl('https://www.douyin.com/discover');
      } catch (_e) {
      }
    }
  }

  /** 将用户粘贴或已保存的 Cookie 注入 ArkWeb 全局 CookieJar，实现双引擎同一身份 */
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
   * 在同源 https://www.douyin.com 上下文中发起 XMLHttpRequest（由官方 bdms 自动签名），
   * 返回完整 JSON 字符串，零阻塞主线程。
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
    if (DouWebBridge.controller === null) {
      return { ok: false, status: 0, body: '', needVerify: false };
    }
    // 若桥接页仍在初始化，最多温和等待 2.4 秒
    let waitMs: number = 0;
    while (!DouWebBridge.pageReady && waitMs < 2400) {
      await DouWebBridge.sleep(150);
      waitMs += 150;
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
      '  xhr.timeout = 9000;' +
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

    for (let i: number = 0; i < 60; i++) {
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
  }
}

/**
 * 挂载在 Index 根节点的 1x1 隐形 ArkWeb 身份铸造宿主（零触控拦截、零图片加载、零音频自动播）。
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
        // 延迟再采一次异步写入的 UIFID / msToken
        setTimeout(() => {
          DouWebBridge.harvestCookiesFromJar();
        }, 1200);
      })
  }
}
