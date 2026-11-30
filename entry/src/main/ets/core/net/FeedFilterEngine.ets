import { DouVideoItem } from '../../common/Types';
import { AppSettings, PrefsStore } from '../storage/PrefsStore';

export interface FilterResult {
  items: DouVideoItem[];
  filteredCount: number;
}

/**
 * 纯净信息流内容筛选引擎：
 * 自动过滤广告（is_ads）、直播带货强制插卡、低赞内容、超长视频及自定义关键词/作者黑名单。
 */
export class FeedFilterEngine {
  static apply(raw: DouVideoItem[]): FilterResult {
    const cfg: AppSettings = PrefsStore.settings();
    const out: DouVideoItem[] = [];
    let dropped: number = 0;

    for (let i: number = 0; i < raw.length; i++) {
      const item: DouVideoItem = raw[i];
      if (FeedFilterEngine.shouldDrop(item, cfg)) {
        dropped += 1;
      } else {
        out.push(item);
      }
    }
    return { items: out, filteredCount: dropped };
  }

  private static shouldDrop(item: DouVideoItem, cfg: AppSettings): boolean {
    if (cfg.filterAds && item.isAd) {
      return true;
    }
    if (cfg.filterLiveCards && item.isLiveCard) {
      return true;
    }
    if (cfg.minDiggFilter > 0 && item.diggCount < cfg.minDiggFilter) {
      return true;
    }
    if (cfg.maxDurationSec > 0 && !item.isPhotoSlide && item.durationMs > cfg.maxDurationSec * 1000) {
      return true;
    }
    const lowerDesc: string = item.desc.toLowerCase();
    const lowerAuthor: string = item.author.nickname.toLowerCase();
    for (let i: number = 0; i < cfg.blockedKeywords.length; i++) {
      const kw: string = cfg.blockedKeywords[i].toLowerCase();
      if (kw !== '' && (lowerDesc.indexOf(kw) >= 0 || lowerAuthor.indexOf(kw) >= 0)) {
        return true;
      }
    }
    for (let i: number = 0; i < cfg.blockedAuthors.length; i++) {
      const a: string = cfg.blockedAuthors[i].toLowerCase();
      if (a !== '' && (lowerAuthor === a || item.author.secUid === cfg.blockedAuthors[i])) {
        return true;
      }
    }
    return false;
  }
}
