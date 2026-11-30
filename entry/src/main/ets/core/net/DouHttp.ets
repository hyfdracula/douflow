import { http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ABogus } from '../sign/ABogus';
import { webSignQuery } from '../sign/WebSign';
import { PrefsStore } from '../storage/PrefsStore';
import { DOUYIN_WEB_UA, DouWebBridge, WebFetchResult } from './DouWebBridge';

const TAG: string = 'DouHttp';
export const DOUYIN_ORIGIN: string = 'https://www.douyin.com';
export const DOUYIN_REFERER: string = 'https://www.douyin.com/?recommend=1';
const MS_ALPHABET: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+-';

export interface EngineStats {
  fastPathHits: number;
  webBridgeHits: number;
  hasTtwid: boolean;
  hasWebid: boolean;
  hasUifid: boolean;
  isLoggedIn: boolean;
  webBridgeReady: boolean;
}

/** 严格模式 JSON 安全解析助手（零 any / unknown） */
export class J {
  static obj(v: Object | undefined | null): Record<string, Object> | null {
    if (v === undefined || v === null || typeof v !== 'object' || Array.isArray(v)) {
      return null;
    }
    return v as Record<string, Object>;
  }

  static arr(v: Object | undefined | null): Object[] {
    if (v === undefined || v === null || !Array.isArray(v)) {
      return [];
    }
    return v as Object[];
  }

  static field(o: Record<string, Object> | null, key: string): Object | undefined {
    if (o === null) {
      return undefined;
    }
    return o[key];
  }

  static str(o: Record<string, Object> | null, key: string, fallback: string = ''): string {
    const v: Object | undefined = J.field(o, key);
    if (typeof v === 'string') {
      return v;
    }
    if (typeof v === 'number' && Number.isFinite(v)) {
      return String(v);
    }
    return fallback;
  }

  static num(o: Record<string, Object> | null, key: string, fallback: number = 0): number {
    const v: Object | undefined = J.field(o, key);
    if (typeof v === 'number' && Number.isFinite(v)) {
      return v;
    }
    if (typeof v === 'string' && v.trim() !== '') {
      const n: number = Number(v);
      if (Number.isFinite(n)) {
        return n;
      }
    }
    return fallback;
  }

  static bool(o: Record<string, Object> | null, key: string, fallback: boolean = false): boolean {
    const v: Object | undefined = J.field(o, key);
    if (typeof v === 'boolean') {
      return v;
    }
    if (typeof v === 'number') {
      return v !== 0;
    }
    return fallback;
  }

  static subObj(o: Record<string, Object> | null, key: string): Record<string, Object> | null {
    return J.obj(J.field(o, key));
  }

  static subArr(o: Record<string, Object> | null, key: string): Object[] {
    return J.arr(J.field(o, key));
  }

  static strList(o: Record<string, Object> | null, key: string): string[] {
    const list: Object[] = J.subArr(o, key);
    const out: string[] = [];
    for (let i: number = 0; i < list.length; i++) {
      if (typeof list[i] === 'string' && (list[i] as string).trim() !== '') {
        out.push((list[i] as string).trim());
      }
    }
    return out;
  }
}

export interface DouRequestOptions {
  referer?: string;
  origin?: string;
  needWebSign?: boolean;
  preferWebBridge?: boolean;
  allowWebFallback?: boolean;
  customHost?: string;
}

/**
 * 抖音双引擎端侧协议客户端：
 * - 通道 1（Fast-Path 纯算）：纯 ArkTS ABogus + WebSign + @kit.NetworkKit 直连，毫秒级响应；
 * - 通道 2（ArkWeb 护航）：自动从 ArkWeb CookieJar 同步 UIFID / sessionid，遇 403/空体或写接口时无缝切换官方 bdms 同源请求。
 */
export class DouHttp {
  private static signer: ABogus = new ABogus(DOUYIN_WEB_UA);
  private static cookieMap: Map<string, string> = new Map<string, string>();
  private static webid: string = '';
  private static msToken: string = '';
  private static bootstrapped: boolean = false;
  private static bootstrapPromise: Promise<void> | null = null;
  private static fastHits: number = 0;
  private static webHits: number = 0;
  private static listenerBound: boolean = false;

  static init(): void {
    DouHttp.cookieMap.clear();
    const savedCookie: string = PrefsStore.getCookie();
    if (savedCookie !== '') {
      DouHttp.mergeCookieString(savedCookie, false);
    }
    const savedTtwid: string = PrefsStore.getTtwid();
    if (savedTtwid !== '' && !DouHttp.cookieMap.has('ttwid')) {
      DouHttp.cookieMap.set('ttwid', savedTtwid);
    }
    const savedUifid: string = PrefsStore.getUifid();
    if (savedUifid !== '' && !DouHttp.cookieMap.has('UIFID')) {
      DouHttp.cookieMap.set('UIFID', savedUifid);
    }
    DouHttp.webid = PrefsStore.getWebid();
    if (!DouHttp.cookieMap.has('msToken')) {
      DouHttp.msToken = DouHttp.generateFakeMsToken();
      DouHttp.cookieMap.set('msToken', DouHttp.msToken);
    } else {
      DouHttp.msToken = DouHttp.cookieMap.get('msToken') ?? DouHttp.generateFakeMsToken();
    }
    if (!DouHttp.listenerBound) {
      DouHttp.listenerBound = true;
      DouWebBridge.addCookieListener((jarCookie: string) => {
        DouHttp.mergeCookieString(jarCookie, true);
      });
    }
    DouHttp.publishAuthState();
  }

  private static generateFakeMsToken(): string {
    let out: string = '';
    for (let i: number = 0; i < 126; i++) {
      const idx: number = Math.floor(Math.random() * MS_ALPHABET.length);
      out += MS_ALPHABET.charAt(idx);
    }
    return out + '==';
  }

  static mergeCookieString(raw: string, persist: boolean): void {
    const clean: string = raw.trim();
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
      if (k !== '' && v !== '') {
        DouHttp.cookieMap.set(k, v);
      }
    }
    const ttwid: string = DouHttp.cookieMap.get('ttwid') ?? '';
    if (ttwid !== '') {
      PrefsStore.saveTtwid(ttwid);
    }
    const uifid: string = DouHttp.getUifid();
    if (uifid !== '') {
      PrefsStore.saveUifid(uifid);
    }
    const ms: string = DouHttp.cookieMap.get('msToken') ?? '';
    if (ms !== '') {
      DouHttp.msToken = ms;
    }
    if (persist) {
      PrefsStore.saveCookie(DouHttp.cookieHeader());
    }
    DouHttp.publishAuthState();
  }

  static setUserCookie(raw: string): void {
    DouHttp.cookieMap.clear();
    DouHttp.mergeCookieString(raw, true);
    DouWebBridge.injectCookieString(raw);
    DouWebBridge.reloadBridge();
  }

  static clearLoginSession(): void {
    const keepTtwid: string = DouHttp.cookieMap.get('ttwid') ?? '';
    const keepUifid: string = DouHttp.getUifid();
    DouHttp.cookieMap.clear();
    if (keepTtwid !== '') {
      DouHttp.cookieMap.set('ttwid', keepTtwid);
    }
    if (keepUifid !== '') {
      DouHttp.cookieMap.set('UIFID', keepUifid);
    }
    DouHttp.msToken = DouHttp.generateFakeMsToken();
    DouHttp.cookieMap.set('msToken', DouHttp.msToken);
    PrefsStore.saveCookie('');
    DouWebBridge.clearWebCookies();
    DouWebBridge.reloadBridge();
    DouHttp.publishAuthState();
  }

  static getUifid(): string {
    const u1: string = DouHttp.cookieMap.get('UIFID') ?? '';
    if (u1 !== '') {
      return u1;
    }
    return DouHttp.cookieMap.get('uifid') ?? '';
  }

  static isLoggedIn(): boolean {
    const s1: string = DouHttp.cookieMap.get('sessionid') ?? '';
    const s2: string = DouHttp.cookieMap.get('sessionid_ss') ?? '';
    const s3: string = DouHttp.cookieMap.get('sid_tt') ?? '';
    return s1 !== '' || s2 !== '' || s3 !== '';
  }

  static cookieHeader(): string {
    const out: string[] = [];
    DouHttp.cookieMap.forEach((v: string, k: string) => {
      if (k !== '' && v !== '') {
        out.push(k + '=' + v);
      }
    });
    return out.join('; ');
  }

  static mediaHeaders(): Record<string, string> {
    const hdrs: Record<string, string> = {};
    hdrs['User-Agent'] = DOUYIN_WEB_UA;
    hdrs['Referer'] = 'https://www.douyin.com/';
    const ck: string = DouHttp.cookieHeader();
    if (ck !== '') {
      hdrs['Cookie'] = ck;
    }
    return hdrs;
  }

  static stats(): EngineStats {
    return {
      fastPathHits: DouHttp.fastHits,
      webBridgeHits: DouHttp.webHits,
      hasTtwid: (DouHttp.cookieMap.get('ttwid') ?? '') !== '',
      hasWebid: DouHttp.webid !== '',
      hasUifid: DouHttp.getUifid() !== '',
      isLoggedIn: DouHttp.isLoggedIn(),
      webBridgeReady: DouWebBridge.isReady()
    };
  }

  private static publishAuthState(): void {
    AppStorage.setOrCreate('douLoggedIn', DouHttp.isLoggedIn());
    AppStorage.setOrCreate('douHasUifid', DouHttp.getUifid() !== '');
  }

  static async ensureBootstrapped(): Promise<void> {
    if (DouHttp.bootstrapped && (DouHttp.cookieMap.get('ttwid') ?? '') !== '') {
      return;
    }
    if (DouHttp.bootstrapPromise !== null) {
      await DouHttp.bootstrapPromise;
      return;
    }
    DouHttp.bootstrapPromise = DouHttp.runBootstrap();
    try {
      await DouHttp.bootstrapPromise;
    } finally {
      DouHttp.bootstrapPromise = null;
    }
  }

  private static async runBootstrap(): Promise<void> {
    // 1 & 2. 并行获取 ttwid 与 webid，将首次冷启动握手耗时减半
    const tasks: Promise<void>[] = [];
    if ((DouHttp.cookieMap.get('ttwid') ?? '') === '') {
      tasks.push(DouHttp.fetchTtwidOnce());
    }
    if (DouHttp.webid === '') {
      tasks.push(DouHttp.fetchWebidOnce());
    }
    if (tasks.length > 0) {
      await Promise.all(tasks);
    }
    DouHttp.bootstrapped = true;
    DouHttp.publishAuthState();
  }

  private static async fetchTtwidOnce(): Promise<void> {
    const client: http.HttpRequest = http.createHttp();
    try {
      const res: http.HttpResponse = await client.request(
        'https://ttwid.bytedance.com/ttwid/union/register/',
        {
          method: http.RequestMethod.POST,
          connectTimeout: 6000,
          readTimeout: 6000,
          header: {
            'User-Agent': DOUYIN_WEB_UA,
            'Content-Type': 'application/json'
          },
          extraData: '{"region":"cn","aid":1768,"needFid":false,"service":"www.ixigua.com","migrate_info":{"ticket":"","source":"node"},"cbUrlProtocol":"https","union":true}'
        }
      );
      const hdrObj: Record<string, Object> | null = J.obj(res.header as Object);
      if (hdrObj !== null) {
        DouHttp.extractSetCookie(hdrObj);
      }
    } catch (e) {
      hilog.warn(0x0000, TAG, 'ttwid bootstrap warn: %{public}s', String(e));
    } finally {
      client.destroy();
    }
  }

  private static async fetchWebidOnce(): Promise<void> {
    const client: http.HttpRequest = http.createHttp();
    try {
      const payload: string = JSON.stringify({
        app_id: 6383,
        url: 'https://www.douyin.com/',
        user_agent: DOUYIN_WEB_UA,
        referer: 'https://www.douyin.com/',
        user_unique_id: ''
      });
      const res: http.HttpResponse = await client.request(
        'https://mcs.zijieapi.com/webid?aid=6383&sdk_version=5.1.18_zip&device_platform=web',
        {
          method: http.RequestMethod.POST,
          connectTimeout: 6000,
          readTimeout: 6000,
          header: {
            'User-Agent': DOUYIN_WEB_UA,
            'Content-Type': 'application/json',
            'Referer': 'https://www.douyin.com/'
          },
          extraData: payload
        }
      );
      const txt: string = typeof res.result === 'string' ? res.result : '';
      if (txt !== '') {
        const obj: Record<string, Object> | null = J.obj(JSON.parse(txt) as Object);
        const wid: string = J.str(obj, 'web_id');
        if (wid !== '') {
          DouHttp.webid = wid;
          PrefsStore.saveWebid(wid);
        }
      }
    } catch (e) {
      hilog.warn(0x0000, TAG, 'webid bootstrap warn: %{public}s', String(e));
    } finally {
      client.destroy();
    }
  }

  private static extractSetCookie(hdrObj: Record<string, Object>): void {
    const keys: string[] = Object.keys(hdrObj);
    for (let i: number = 0; i < keys.length; i++) {
      const k: string = keys[i];
      if (k.toLowerCase() !== 'set-cookie') {
        continue;
      }
      const val: Object | undefined = hdrObj[k];
      if (typeof val === 'string') {
        DouHttp.consumeOneSetCookie(val);
      } else if (Array.isArray(val)) {
        const arr: Object[] = val as Object[];
        for (let j: number = 0; j < arr.length; j++) {
          if (typeof arr[j] === 'string') {
            DouHttp.consumeOneSetCookie(arr[j] as string);
          }
        }
      }
    }
  }

  private static consumeOneSetCookie(line: string): void {
    const semi: number = line.indexOf(';');
    const pair: string = semi >= 0 ? line.substring(0, semi).trim() : line.trim();
    const eq: number = pair.indexOf('=');
    if (eq <= 0) {
      return;
    }
    const name: string = pair.substring(0, eq).trim();
    const value: string = pair.substring(eq + 1).trim();
    if (name !== '' && value !== '') {
      DouHttp.cookieMap.set(name, value);
      if (name === 'ttwid') {
        PrefsStore.saveTtwid(value);
      }
      if (name === 'UIFID' || name === 'uifid') {
        PrefsStore.saveUifid(value);
      }
    }
  }

  static buildBaseParams(extra: Map<string, string>): Map<string, string> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('device_platform', 'webapp');
    p.set('aid', '6383');
    p.set('channel', 'channel_pc_web');
    p.set('update_version_code', '170400');
    p.set('pc_client_type', '1');
    p.set('pc_libra_divert', 'Mac');
    p.set('support_h265', '1');
    p.set('support_dash', '0');
    p.set('version_code', '290100');
    p.set('version_name', '29.1.0');
    p.set('cookie_enabled', 'true');
    p.set('screen_width', '1536');
    p.set('screen_height', '864');
    p.set('browser_language', 'zh-CN');
    p.set('browser_platform', 'MacIntel');
    p.set('browser_name', 'Chrome');
    p.set('browser_version', '146.0.0.0');
    p.set('browser_online', 'true');
    p.set('engine_name', 'Blink');
    p.set('engine_version', '146.0.0.0');
    p.set('os_name', 'Mac OS');
    p.set('os_version', '10.15.7');
    p.set('cpu_core_num', '16');
    p.set('device_memory', '8');
    p.set('platform', 'PC');
    p.set('downlink', '10');
    p.set('effective_type', '4g');
    p.set('round_trip_time', '0');
    if (DouHttp.webid !== '') {
      p.set('webid', DouHttp.webid);
    }
    const uifid: string = DouHttp.getUifid();
    if (uifid !== '') {
      p.set('uifid', uifid);
    }
    if (DouHttp.msToken !== '') {
      p.set('msToken', DouHttp.msToken);
    }
    extra.forEach((v: string, k: string) => {
      p.set(k, v);
    });
    return p;
  }

  static encodeQuery(params: Map<string, string>): string {
    const parts: string[] = [];
    params.forEach((v: string, k: string) => {
      parts.push(encodeURIComponent(k) + '=' + encodeURIComponent(v));
    });
    return parts.join('&');
  }

  static async getJson(
    path: string,
    extra: Map<string, string>,
    opts?: DouRequestOptions
  ): Promise<Record<string, Object> | null> {
    await DouHttp.ensureBootstrapped();
    const host: string = (opts !== undefined && opts.customHost !== undefined && opts.customHost !== '')
      ? opts.customHost
      : DOUYIN_ORIGIN;
    const isSameOrigin: boolean = host === DOUYIN_ORIGIN;
    const preferBridge: boolean = opts !== undefined && opts.preferWebBridge === true && isSameOrigin;
    const allowFallback: boolean = (opts === undefined || opts.allowWebFallback !== false) && isSameOrigin;

    const params: Map<string, string> = DouHttp.buildBaseParams(extra);
    const unsignedQuery: string = DouHttp.encodeQuery(params);

    // 若指定优先走 ArkWeb 同源官方 bdms 通道且已就绪
    if (preferBridge && DouWebBridge.isReady()) {
      const bridgeRes: WebFetchResult = await DouWebBridge.fetchSameOrigin(path + '?' + unsignedQuery, 'GET', '');
      if (bridgeRes.ok) {
        DouHttp.webHits += 1;
        return DouHttp.safeParseJson(bridgeRes.body);
      }
      if (bridgeRes.needVerify) {
        AppStorage.setOrCreate('needVerifyNoticeTick', Date.now());
      }
    }

    // 通道 1：Fast-Path 纯算签名（可选叠加 WebSign）
    let signedQuery: string = unsignedQuery;
    const uifid: string = DouHttp.getUifid();
    if (uifid !== '' && (opts === undefined || opts.needWebSign !== false)) {
      signedQuery = webSignQuery(signedQuery, uifid);
    }
    const ab: string = DouHttp.signer.getValue(signedQuery, '');
    const fullUrl: string = host + path + '?' + signedQuery + '&a_bogus=' + encodeURIComponent(ab);

    const ref: string = (opts !== undefined && opts.referer !== undefined && opts.referer !== '')
      ? opts.referer
      : DOUYIN_REFERER;
    const origin: string = (opts !== undefined && opts.origin !== undefined && opts.origin !== '')
      ? opts.origin
      : host;

    const client: http.HttpRequest = http.createHttp();
    let fastBody: string = '';
    let fastStatus: number = 0;
    try {
      const headers: Record<string, string> = {};
      headers['User-Agent'] = DOUYIN_WEB_UA;
      headers['Referer'] = ref;
      headers['Origin'] = origin;
      headers['Accept'] = 'application/json, text/plain, */*';
      headers['Accept-Language'] = 'zh-CN,zh;q=0.9';
      const ck: string = DouHttp.cookieHeader();
      if (ck !== '') {
        headers['Cookie'] = ck;
      }
      const res: http.HttpResponse = await client.request(fullUrl, {
        method: http.RequestMethod.GET,
        connectTimeout: 10000,
        readTimeout: 12000,
        header: headers
      });
      fastStatus = res.responseCode;
      fastBody = typeof res.result === 'string' ? res.result : '';
      const hdrObj: Record<string, Object> | null = J.obj(res.header as Object);
      if (hdrObj !== null) {
        DouHttp.extractSetCookie(hdrObj);
      }
    } catch (e) {
      hilog.warn(0x0000, TAG, 'fast GET err %{public}s: %{public}s', path, String(e));
    } finally {
      client.destroy();
    }

    if (fastStatus >= 200 && fastStatus < 300 && fastBody.length > 2) {
      const parsed: Record<string, Object> | null = DouHttp.safeParseJson(fastBody);
      if (parsed !== null) {
        DouHttp.fastHits += 1;
        return parsed;
      }
    }

    // 通道 2：纯算被拦截（如 Uifid Not Found / 空响应）时自动无缝降级到 ArkWeb 同源官方 bdms 引擎
    if (allowFallback && PrefsStore.settings().arkWebFallbackOn) {
      const bridgeRes: WebFetchResult = await DouWebBridge.fetchSameOrigin(path + '?' + unsignedQuery, 'GET', '');
      if (bridgeRes.ok) {
        DouHttp.webHits += 1;
        return DouHttp.safeParseJson(bridgeRes.body);
      }
      if (bridgeRes.needVerify) {
        AppStorage.setOrCreate('needVerifyNoticeTick', Date.now());
      }
    }
    return null;
  }

  /** POST 写接口（点赞 / 收藏 / 关注 / 发评论）：优先走 ArkWeb 同源官方 bdms 签名，其次纯算兜底 */
  static async postFormJson(
    path: string,
    queryExtra: Map<string, string>,
    formBody: Map<string, string>
  ): Promise<Record<string, Object> | null> {
    await DouHttp.ensureBootstrapped();
    const params: Map<string, string> = DouHttp.buildBaseParams(queryExtra);
    const unsignedQuery: string = DouHttp.encodeQuery(params);
    const encodedBody: string = DouHttp.encodeQuery(formBody);

    if (PrefsStore.settings().arkWebFallbackOn) {
      const bridgeRes: WebFetchResult = await DouWebBridge.fetchSameOrigin(
        path + '?' + unsignedQuery,
        'POST',
        encodedBody,
        'application/x-www-form-urlencoded; charset=UTF-8'
      );
      if (bridgeRes.ok) {
        DouHttp.webHits += 1;
        return DouHttp.safeParseJson(bridgeRes.body);
      }
    }

    let signedQuery: string = unsignedQuery;
    const uifid: string = DouHttp.getUifid();
    if (uifid !== '') {
      signedQuery = webSignQuery(signedQuery, uifid);
    }
    const ab: string = DouHttp.signer.getValue(signedQuery, encodedBody);
    const fullUrl: string = DOUYIN_ORIGIN + path + '?' + signedQuery + '&a_bogus=' + encodeURIComponent(ab);
    const client: http.HttpRequest = http.createHttp();
    try {
      const headers: Record<string, string> = {};
      headers['User-Agent'] = DOUYIN_WEB_UA;
      headers['Referer'] = DOUYIN_REFERER;
      headers['Origin'] = DOUYIN_ORIGIN;
      headers['Content-Type'] = 'application/x-www-form-urlencoded; charset=UTF-8';
      const ck: string = DouHttp.cookieHeader();
      if (ck !== '') {
        headers['Cookie'] = ck;
      }
      const res: http.HttpResponse = await client.request(fullUrl, {
        method: http.RequestMethod.POST,
        connectTimeout: 10000,
        readTimeout: 12000,
        header: headers,
        extraData: encodedBody
      });
      const txt: string = typeof res.result === 'string' ? res.result : '';
      if (res.responseCode >= 200 && res.responseCode < 300 && txt.length > 2) {
        DouHttp.fastHits += 1;
        return DouHttp.safeParseJson(txt);
      }
    } catch (e) {
      hilog.warn(0x0000, TAG, 'fast POST err %{public}s: %{public}s', path, String(e));
    } finally {
      client.destroy();
    }
    return null;
  }

  /** 解析 v.douyin.com 短链重定向后的真实地址 */
  static async resolveShortUrl(shortUrl: string): Promise<string> {
    const client: http.HttpRequest = http.createHttp();
    try {
      const res: http.HttpResponse = await client.request(shortUrl, {
        method: http.RequestMethod.GET,
        connectTimeout: 8000,
        readTimeout: 8000,
        header: { 'User-Agent': DOUYIN_WEB_UA }
      });
      const hdrObj: Record<string, Object> | null = J.obj(res.header as Object);
      if (hdrObj !== null) {
        const keys: string[] = Object.keys(hdrObj);
        for (let i: number = 0; i < keys.length; i++) {
          if (keys[i].toLowerCase() === 'location') {
            const loc: string = J.str(hdrObj, keys[i]);
            if (loc !== '') {
              return loc;
            }
          }
        }
      }
      const body: string = typeof res.result === 'string' ? res.result : '';
      const m = body.match(/https?:\/\/(?:www\.)?(?:douyin|iesdouyin)\.com\/[^\s"'<>]+/);
      if (m !== null && m.length > 0) {
        return m[0];
      }
    } catch (_e) {
    } finally {
      client.destroy();
    }
    return shortUrl;
  }

  private static safeParseJson(raw: string): Record<string, Object> | null {
    try {
      const parsed: Object = JSON.parse(raw) as Object;
      return J.obj(parsed);
    } catch (_e) {
      return null;
    }
  }
}
