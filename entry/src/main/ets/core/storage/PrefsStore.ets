import preferences from '@ohos.data.preferences';
import { common } from '@kit.AbilityKit';
import { Haptics } from '../../common/Haptics';
import { MOTION_VIVID, Motion } from '../../common/Motion';
import { normalizeThemeMode, THEME_AUTO } from '../../common/Theme';
import { DouVideoItem, HistoryRecord, SavedAccountEntry, SavedMediaRecord } from '../../common/Types';

const PREF_NAME: string = 'douflow_cfg';
const KEY_SETTINGS: string = 'settings_v1';
const KEY_COOKIE: string = 'dy_cookie';
const KEY_TTWID: string = 'dy_ttwid';
const KEY_WEBID: string = 'dy_webid';
const KEY_UIFID: string = 'dy_uifid';
const KEY_ACCOUNTS: string = 'saved_accounts';
const KEY_HISTORY: string = 'watch_history';
const KEY_LOCAL_FAVS: string = 'local_favs';
const KEY_LIKED_IDS: string = 'local_liked_ids';
const KEY_FOLLOWED_UIDS: string = 'local_followed_uids';
const KEY_SEARCH_HIST: string = 'search_history';
const KEY_SAVED_MEDIA: string = 'saved_media';

export interface AppSettings {
  themeMode: string;
  accentId: string;
  hdsOn: boolean;
  materialQuality: string; // 'exquisite' | 'soft' | 'smooth'
  motionMode: string;      // 'vivid' | 'classic'
  hapticsOn: boolean;
  appIcon: string;         // 'default' | 'neon_pulse'
  dockWidth: string;       // 'auto' | 'standard' | 'compact'
  dockAutoHide: boolean;
  autoPlayNext: boolean;
  loopSingle: boolean;
  preferHighQuality: boolean;
  preferH265: boolean;
  filterAds: boolean;
  filterLiveCards: boolean;
  showHotSearch: boolean;
  minDiggFilter: number;
  maxDurationSec: number;
  blockedKeywords: string[];
  blockedAuthors: string[];
  clipboardAutoDetect: boolean;
  incognitoMode: boolean;
  arkWebFallbackOn: boolean;
  gridCols: number;
  defaultSpeed: number;
}

export function defaultSettings(): AppSettings {
  return {
    themeMode: THEME_AUTO,
    accentId: 'rose',
    hdsOn: true,
    materialQuality: 'exquisite',
    motionMode: MOTION_VIVID,
    hapticsOn: true,
    appIcon: 'default',
    dockWidth: 'auto',
    dockAutoHide: false,
    autoPlayNext: true,
    loopSingle: false,
    preferHighQuality: true,
    preferH265: false,
    filterAds: true,
    filterLiveCards: true,
    showHotSearch: true,
    minDiggFilter: 0,
    maxDurationSec: 0,
    blockedKeywords: [],
    blockedAuthors: [],
    clipboardAutoDetect: true,
    incognitoMode: false,
    arkWebFallbackOn: true,
    gridCols: 2,
    defaultSpeed: 1.0
  };
}

export class PrefsStore {
  private static store: preferences.Preferences | null = null;
  private static cachedSettings: AppSettings = defaultSettings();

  static init(ctx: common.UIAbilityContext): void {
    try {
      PrefsStore.store = preferences.getPreferencesSync(ctx, { name: PREF_NAME });
      PrefsStore.cachedSettings = PrefsStore.readSettings();
    } catch (_e) {
      PrefsStore.cachedSettings = defaultSettings();
    }
  }

  private static getStr(key: string, defVal: string = ''): string {
    if (PrefsStore.store === null) {
      return defVal;
    }
    try {
      const v: preferences.ValueType = PrefsStore.store.getSync(key, defVal);
      return typeof v === 'string' ? v : defVal;
    } catch (_e) {
      return defVal;
    }
  }

  private static putStr(key: string, val: string): void {
    if (PrefsStore.store === null) {
      return;
    }
    try {
      PrefsStore.store.putSync(key, val);
      void PrefsStore.store.flush();
    } catch (_e) {
    }
  }

  private static readSettings(): AppSettings {
    const base: AppSettings = defaultSettings();
    const raw: string = PrefsStore.getStr(KEY_SETTINGS, '');
    if (raw === '') {
      return base;
    }
    try {
      const obj: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      if (typeof obj['themeMode'] === 'string') {
        base.themeMode = normalizeThemeMode(obj['themeMode'] as string);
      }
      if (typeof obj['accentId'] === 'string') {
        base.accentId = obj['accentId'] as string;
      }
      if (typeof obj['hdsOn'] === 'boolean') {
        base.hdsOn = obj['hdsOn'] as boolean;
      }
      if (typeof obj['materialQuality'] === 'string') {
        base.materialQuality = obj['materialQuality'] as string;
      }
      if (typeof obj['motionMode'] === 'string') {
        base.motionMode = Motion.normalize(obj['motionMode'] as string);
      }
      if (typeof obj['hapticsOn'] === 'boolean') {
        base.hapticsOn = obj['hapticsOn'] as boolean;
      }
      if (typeof obj['appIcon'] === 'string') {
        base.appIcon = obj['appIcon'] as string;
      }
      if (typeof obj['dockWidth'] === 'string') {
        base.dockWidth = obj['dockWidth'] as string;
      }
      if (typeof obj['dockAutoHide'] === 'boolean') {
        base.dockAutoHide = obj['dockAutoHide'] as boolean;
      }
      if (typeof obj['autoPlayNext'] === 'boolean') {
        base.autoPlayNext = obj['autoPlayNext'] as boolean;
      }
      if (typeof obj['loopSingle'] === 'boolean') {
        base.loopSingle = obj['loopSingle'] as boolean;
      }
      if (typeof obj['preferHighQuality'] === 'boolean') {
        base.preferHighQuality = obj['preferHighQuality'] as boolean;
      }
      if (typeof obj['preferH265'] === 'boolean') {
        base.preferH265 = obj['preferH265'] as boolean;
      }
      if (typeof obj['filterAds'] === 'boolean') {
        base.filterAds = obj['filterAds'] as boolean;
      }
      if (typeof obj['filterLiveCards'] === 'boolean') {
        base.filterLiveCards = obj['filterLiveCards'] as boolean;
      }
      if (typeof obj['showHotSearch'] === 'boolean') {
        base.showHotSearch = obj['showHotSearch'] as boolean;
      }
      if (typeof obj['minDiggFilter'] === 'number') {
        base.minDiggFilter = obj['minDiggFilter'] as number;
      }
      if (typeof obj['maxDurationSec'] === 'number') {
        base.maxDurationSec = obj['maxDurationSec'] as number;
      }
      if (Array.isArray(obj['blockedKeywords'])) {
        const arr: Object[] = obj['blockedKeywords'] as Object[];
        const clean: string[] = [];
        for (let i: number = 0; i < arr.length; i++) {
          if (typeof arr[i] === 'string' && (arr[i] as string).trim() !== '') {
            clean.push((arr[i] as string).trim());
          }
        }
        base.blockedKeywords = clean;
      }
      if (Array.isArray(obj['blockedAuthors'])) {
        const arr: Object[] = obj['blockedAuthors'] as Object[];
        const clean: string[] = [];
        for (let i: number = 0; i < arr.length; i++) {
          if (typeof arr[i] === 'string' && (arr[i] as string).trim() !== '') {
            clean.push((arr[i] as string).trim());
          }
        }
        base.blockedAuthors = clean;
      }
      if (typeof obj['clipboardAutoDetect'] === 'boolean') {
        base.clipboardAutoDetect = obj['clipboardAutoDetect'] as boolean;
      }
      if (typeof obj['incognitoMode'] === 'boolean') {
        base.incognitoMode = obj['incognitoMode'] as boolean;
      }
      if (typeof obj['arkWebFallbackOn'] === 'boolean') {
        base.arkWebFallbackOn = obj['arkWebFallbackOn'] as boolean;
      }
      if (typeof obj['gridCols'] === 'number') {
        const cols: number = obj['gridCols'] as number;
        base.gridCols = cols === 1 || cols === 3 ? cols : 2;
      }
      if (typeof obj['defaultSpeed'] === 'number') {
        const spd: number = obj['defaultSpeed'] as number;
        if (spd >= 0.5 && spd <= 3.0) {
          base.defaultSpeed = spd;
        }
      }
    } catch (_e) {
    }
    return base;
  }

  static settings(): AppSettings {
    return PrefsStore.cachedSettings;
  }

  static saveSettings(next: AppSettings): void {
    PrefsStore.cachedSettings = next;
    PrefsStore.putStr(KEY_SETTINGS, JSON.stringify(next));
    PrefsStore.syncRuntimeAppStorage(next);
  }

  static syncRuntimeAppStorage(cfg: AppSettings): void {
    Haptics.enabled = cfg.hapticsOn;
    AppStorage.setOrCreate('hdsOn', cfg.hdsOn);
    AppStorage.setOrCreate('materialQuality', cfg.materialQuality);
    AppStorage.setOrCreate('motionMode', cfg.motionMode);
    AppStorage.setOrCreate('hapticsOn', cfg.hapticsOn);
    AppStorage.setOrCreate('dockWidth', cfg.dockWidth);
    AppStorage.setOrCreate('dockAutoHide', cfg.dockAutoHide);
    AppStorage.setOrCreate('gridCols', cfg.gridCols);
    AppStorage.setOrCreate('incognitoMode', cfg.incognitoMode);
    AppStorage.setOrCreate('filterAds', cfg.filterAds);
    AppStorage.setOrCreate('filterLiveCards', cfg.filterLiveCards);
    AppStorage.setOrCreate('showHotSearch', cfg.showHotSearch);
  }

  static getCookie(): string {
    return PrefsStore.getStr(KEY_COOKIE, '');
  }

  static saveCookie(cookie: string): void {
    PrefsStore.putStr(KEY_COOKIE, cookie);
  }

  static getTtwid(): string {
    return PrefsStore.getStr(KEY_TTWID, '');
  }

  static saveTtwid(v: string): void {
    PrefsStore.putStr(KEY_TTWID, v);
  }

  static getWebid(): string {
    return PrefsStore.getStr(KEY_WEBID, '');
  }

  static saveWebid(v: string): void {
    PrefsStore.putStr(KEY_WEBID, v);
  }

  static getUifid(): string {
    return PrefsStore.getStr(KEY_UIFID, '');
  }

  static saveUifid(v: string): void {
    PrefsStore.putStr(KEY_UIFID, v);
  }

  static loadSavedAccounts(): SavedAccountEntry[] {
    const raw: string = PrefsStore.getStr(KEY_ACCOUNTS, '');
    if (raw === '') {
      return [];
    }
    try {
      const parsed: SavedAccountEntry[] = JSON.parse(raw) as SavedAccountEntry[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return [];
    }
  }

  static saveAccounts(list: SavedAccountEntry[]): void {
    PrefsStore.putStr(KEY_ACCOUNTS, JSON.stringify(list.slice(0, 8)));
  }

  static loadHistory(): HistoryRecord[] {
    const raw: string = PrefsStore.getStr(KEY_HISTORY, '');
    if (raw === '') {
      return [];
    }
    try {
      const parsed: HistoryRecord[] = JSON.parse(raw) as HistoryRecord[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return [];
    }
  }

  static pushHistory(item: DouVideoItem): void {
    if (PrefsStore.cachedSettings.incognitoMode || item.awemeId === '') {
      return;
    }
    const list: HistoryRecord[] = PrefsStore.loadHistory();
    const next: HistoryRecord[] = [{
      awemeId: item.awemeId,
      desc: item.desc !== '' ? item.desc : '无标题作品',
      cover: item.cover,
      authorName: item.author.nickname,
      authorSecUid: item.author.secUid,
      durationMs: item.durationMs,
      isPhotoSlide: item.isPhotoSlide,
      watchedAt: Date.now()
    }];
    for (let i: number = 0; i < list.length && next.length < 150; i++) {
      if (list[i].awemeId !== item.awemeId) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr(KEY_HISTORY, JSON.stringify(next));
  }

  static clearHistory(): void {
    PrefsStore.putStr(KEY_HISTORY, '[]');
  }

  static removeHistory(awemeId: string): void {
    const list: HistoryRecord[] = PrefsStore.loadHistory();
    const next: HistoryRecord[] = [];
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].awemeId !== awemeId) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr(KEY_HISTORY, JSON.stringify(next));
  }

  static loadLocalFavs(): DouVideoItem[] {
    const raw: string = PrefsStore.getStr(KEY_LOCAL_FAVS, '');
    if (raw === '') {
      return [];
    }
    try {
      const parsed: DouVideoItem[] = JSON.parse(raw) as DouVideoItem[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return [];
    }
  }

  static isLocallyFav(awemeId: string): boolean {
    const list: DouVideoItem[] = PrefsStore.loadLocalFavs();
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].awemeId === awemeId) {
        return true;
      }
    }
    return false;
  }

  static toggleLocalFav(item: DouVideoItem): boolean {
    const list: DouVideoItem[] = PrefsStore.loadLocalFavs();
    const next: DouVideoItem[] = [];
    let existed: boolean = false;
    for (let i: number = 0; i < list.length; i++) {
      if (list[i].awemeId === item.awemeId) {
        existed = true;
      } else {
        next.push(list[i]);
      }
    }
    if (!existed) {
      const copy: DouVideoItem[] = [item];
      for (let i: number = 0; i < next.length && copy.length < 200; i++) {
        copy.push(next[i]);
      }
      PrefsStore.putStr(KEY_LOCAL_FAVS, JSON.stringify(copy));
      return true;
    }
    PrefsStore.putStr(KEY_LOCAL_FAVS, JSON.stringify(next));
    return false;
  }

  static loadLikedIds(): string[] {
    const raw: string = PrefsStore.getStr(KEY_LIKED_IDS, '');
    if (raw === '') {
      return [];
    }
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return [];
    }
  }

  static toggleLikedId(awemeId: string): boolean {
    const list: string[] = PrefsStore.loadLikedIds();
    const idx: number = list.indexOf(awemeId);
    if (idx >= 0) {
      list.splice(idx, 1);
      PrefsStore.putStr(KEY_LIKED_IDS, JSON.stringify(list));
      return false;
    }
    list.unshift(awemeId);
    if (list.length > 500) {
      list.length = 500;
    }
    PrefsStore.putStr(KEY_LIKED_IDS, JSON.stringify(list));
    return true;
  }

  static loadFollowedSecUids(): string[] {
    const raw: string = PrefsStore.getStr(KEY_FOLLOWED_UIDS, '');
    if (raw === '') {
      return [];
    }
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return [];
    }
  }

  static toggleFollowedSecUid(secUid: string): boolean {
    if (secUid === '') {
      return false;
    }
    const list: string[] = PrefsStore.loadFollowedSecUids();
    const idx: number = list.indexOf(secUid);
    if (idx >= 0) {
      list.splice(idx, 1);
      PrefsStore.putStr(KEY_FOLLOWED_UIDS, JSON.stringify(list));
      return false;
    }
    list.unshift(secUid);
    if (list.length > 500) {
      list.length = 500;
    }
    PrefsStore.putStr(KEY_FOLLOWED_UIDS, JSON.stringify(list));
    return true;
  }

  static loadSearchHistory(): string[] {
    const raw: string = PrefsStore.getStr(KEY_SEARCH_HIST, '');
    if (raw === '') {
      return [];
    }
    try {
      const parsed: string[] = JSON.parse(raw) as string[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return [];
    }
  }

  static pushSearchHistory(kw: string): void {
    const clean: string = kw.trim();
    if (clean === '') {
      return;
    }
    const list: string[] = PrefsStore.loadSearchHistory();
    const next: string[] = [clean];
    for (let i: number = 0; i < list.length && next.length < 24; i++) {
      if (list[i] !== clean) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr(KEY_SEARCH_HIST, JSON.stringify(next));
  }

  static clearSearchHistory(): void {
    PrefsStore.putStr(KEY_SEARCH_HIST, '[]');
  }

  static loadSavedMedia(): SavedMediaRecord[] {
    const raw: string = PrefsStore.getStr(KEY_SAVED_MEDIA, '');
    if (raw === '') {
      return [];
    }
    try {
      const parsed: SavedMediaRecord[] = JSON.parse(raw) as SavedMediaRecord[];
      return Array.isArray(parsed) ? parsed : [];
    } catch (_e) {
      return [];
    }
  }

  static pushSavedMedia(rec: SavedMediaRecord): void {
    const list: SavedMediaRecord[] = PrefsStore.loadSavedMedia();
    const next: SavedMediaRecord[] = [rec];
    for (let i: number = 0; i < list.length && next.length < 100; i++) {
      if (list[i].id !== rec.id) {
        next.push(list[i]);
      }
    }
    PrefsStore.putStr(KEY_SAVED_MEDIA, JSON.stringify(next));
  }

  static exportBackupJson(): string {
    return JSON.stringify(PrefsStore.cachedSettings, null, 2);
  }

  static importBackupJson(raw: string): boolean {
    try {
      const parsed: Record<string, Object> = JSON.parse(raw) as Record<string, Object>;
      if (parsed === null || typeof parsed !== 'object') {
        return false;
      }
      PrefsStore.putStr(KEY_SETTINGS, JSON.stringify(parsed));
      const next: AppSettings = PrefsStore.readSettings();
      PrefsStore.saveSettings(next);
      return true;
    } catch (_e) {
      return false;
    }
  }
}
