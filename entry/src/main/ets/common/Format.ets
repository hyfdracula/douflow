import { pasteboard } from '@kit.BasicServicesKit';

export interface ParsedDouyinLink {
  kind: string; // 'aweme' | 'short' | 'live' | 'user' | 'none'
  value: string;
  rawUrl: string;
}

/**
 * 常用格式化、剪贴板读写与抖音分享口令/短链/直播间链接解析工具。
 */
export class Format {
  static count(n: number): string {
    if (!Number.isFinite(n) || n <= 0) {
      return '0';
    }
    if (n >= 100000000) {
      return (n / 100000000).toFixed(1) + '亿';
    }
    if (n >= 10000) {
      return (n / 10000).toFixed(1) + '万';
    }
    return String(Math.floor(n));
  }

  static countOrLabel(n: number, zeroLabel: string): string {
    if (!Number.isFinite(n) || n <= 0) {
      return zeroLabel;
    }
    return Format.count(n);
  }

  static duration(sec: number): string {
    if (!Number.isFinite(sec) || sec <= 0) {
      return '0:00';
    }
    const total: number = Math.floor(sec);
    const h: number = Math.floor(total / 3600);
    const m: number = Math.floor((total % 3600) / 60);
    const s: number = total % 60;
    const ss: string = s < 10 ? '0' + s : String(s);
    if (h > 0) {
      const mm: string = m < 10 ? '0' + m : String(m);
      return h + ':' + mm + ':' + ss;
    }
    return m + ':' + ss;
  }

  static durationMs(ms: number): string {
    return Format.duration(Math.floor(ms / 1000));
  }

  static relativeTime(unixSec: number): string {
    if (!Number.isFinite(unixSec) || unixSec <= 0) {
      return '';
    }
    const nowSec: number = Math.floor(Date.now() / 1000);
    const diff: number = nowSec - unixSec;
    if (diff < 60) {
      return '刚刚';
    }
    if (diff < 3600) {
      return Math.floor(diff / 60) + '分钟前';
    }
    if (diff < 86400) {
      return Math.floor(diff / 3600) + '小时前';
    }
    if (diff < 86400 * 7) {
      return Math.floor(diff / 86400) + '天前';
    }
    const d: Date = new Date(unixSec * 1000);
    const now: Date = new Date();
    const mon: number = d.getMonth() + 1;
    const day: number = d.getDate();
    if (d.getFullYear() === now.getFullYear()) {
      return mon + '-' + day;
    }
    return d.getFullYear() + '-' + mon + '-' + day;
  }

  static bytes(bytes: number): string {
    if (!Number.isFinite(bytes) || bytes <= 0) {
      return '0 B';
    }
    if (bytes >= 1073741824) {
      return (bytes / 1073741824).toFixed(2) + ' GB';
    }
    if (bytes >= 1048576) {
      return (bytes / 1048576).toFixed(1) + ' MB';
    }
    if (bytes >= 1024) {
      return (bytes / 1024).toFixed(0) + ' KB';
    }
    return Math.floor(bytes) + ' B';
  }

  static imgUrl(raw: string): string {
    if (raw === undefined || raw === null) {
      return '';
    }
    let u: string = raw.trim();
    if (u === '') {
      return '';
    }
    if (u.startsWith('//')) {
      u = 'https:' + u;
    } else if (u.startsWith('http://')) {
      u = 'https://' + u.substring(7);
    }
    return u;
  }

  static copyText(text: string): boolean {
    if (text === '') {
      return false;
    }
    try {
      const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
      pasteboard.getSystemPasteboard().setDataSync(data);
      return true;
    } catch (_e) {
      return false;
    }
  }

  static readClipboardText(): string {
    try {
      const pb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      if (!pb.hasDataSync()) {
        return '';
      }
      const data: pasteboard.PasteData = pb.getDataSync();
      const text: string = data.getPrimaryText();
      return text !== undefined && text !== null ? text.trim() : '';
    } catch (_e) {
      return '';
    }
  }

  /** 解析剪贴板口令或任意抖音链接（短链 / 视频 / 图文 / 直播间 / 用户主页 / 纯 19 位作品 ID） */
  static parseDouyinInput(raw: string): ParsedDouyinLink {
    const text: string = raw.trim();
    if (text === '') {
      return { kind: 'none', value: '', rawUrl: '' };
    }
    const shortMatch = text.match(/https?:\/\/v\.douyin\.com\/[0-9A-Za-z_\-]+\/?/);
    if (shortMatch !== null && shortMatch.length > 0) {
      return { kind: 'short', value: shortMatch[0], rawUrl: shortMatch[0] };
    }
    const liveMatch = text.match(/https?:\/\/live\.douyin\.com\/(\d+)/);
    if (liveMatch !== null && liveMatch.length > 1) {
      return { kind: 'live', value: liveMatch[1], rawUrl: liveMatch[0] };
    }
    const videoMatch = text.match(/(?:video|note|slides)\/(\d{15,22})/);
    if (videoMatch !== null && videoMatch.length > 1) {
      return { kind: 'aweme', value: videoMatch[1], rawUrl: text };
    }
    const modalMatch = text.match(/modal_id=(\d{15,22})/);
    if (modalMatch !== null && modalMatch.length > 1) {
      return { kind: 'aweme', value: modalMatch[1], rawUrl: text };
    }
    const userMatch = text.match(/douyin\.com\/user\/([0-9A-Za-z_\-]+)/);
    if (userMatch !== null && userMatch.length > 1) {
      return { kind: 'user', value: userMatch[1], rawUrl: text };
    }
    const pureId = text.match(/^(\d{18,20})$/);
    if (pureId !== null && pureId.length > 1) {
      return { kind: 'aweme', value: pureId[1], rawUrl: 'https://www.douyin.com/video/' + pureId[1] };
    }
    return { kind: 'none', value: '', rawUrl: '' };
  }
}
