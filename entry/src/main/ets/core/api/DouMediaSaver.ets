import { http } from '@kit.NetworkKit';
import { util } from '@kit.ArkTS';
import { fileIo as fs } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppCtx } from '../../common/AppCtx';
import { DouVideoItem, SavedMediaRecord } from '../../common/Types';
import { DouHttp } from '../net/DouHttp';
import { PrefsStore } from '../storage/PrefsStore';

const TAG: string = 'DouMediaSaver';

export interface DownloadResult {
  ok: boolean;
  localPath: string;
  sizeBytes: number;
  message: string;
}

/**
 * 一键无水印媒体下载与系统相册写入引擎：
 * - 先下载至应用沙箱 files/saved/ 目录（带抖音合法 Referer/UA/Cookie，自动轮询候选无水印直链）；
 * - 配合鸿蒙原生 SaveButton 安全控件授权直接将 MP4 / 原图写入系统相册，小白免复杂权限配置。
 */
export class DouMediaSaver {
  private static ensureDir(): string {
    const dir: string = AppCtx.ability().filesDir + '/saved';
    try {
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir);
      }
    } catch (_e) {
    }
    return dir;
  }

  private static async downloadBytes(urls: string[]): Promise<ArrayBuffer | null> {
    const headers: Record<string, string> = DouHttp.mediaHeaders();
    for (let i: number = 0; i < urls.length; i++) {
      const u: string = urls[i];
      if (u === '') {
        continue;
      }
      const client: http.HttpRequest = http.createHttp();
      try {
        const res: http.HttpResponse = await client.request(u, {
          method: http.RequestMethod.GET,
          expectDataType: http.HttpDataType.ARRAY_BUFFER,
          connectTimeout: 12000,
          readTimeout: 45000,
          header: headers
        });
        if (res.responseCode >= 200 && res.responseCode < 300 && res.result instanceof ArrayBuffer) {
          const buf: ArrayBuffer = res.result as ArrayBuffer;
          if (buf.byteLength > 1024) {
            return buf;
          }
        }
      } catch (e) {
        hilog.warn(0x0000, TAG, 'download try %{public}d failed: %{public}s', i, String(e));
      } finally {
        client.destroy();
      }
    }
    return null;
  }

  private static writeSandboxFile(path: string, data: ArrayBuffer): boolean {
    let file: fs.File | null = null;
    try {
      file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, data);
      return true;
    } catch (e) {
      hilog.error(0x0000, TAG, 'writeSandboxFile failed: %{public}s', String(e));
      return false;
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (_e) {
        }
      }
    }
  }

  /** 下载无水印视频或图文首图到沙箱并可选直接写入系统相册（需在 SaveButton onClick 授权内调用 writeToAlbum=true） */
  static async saveWork(item: DouVideoItem, writeToAlbum: boolean): Promise<DownloadResult> {
    const dir: string = DouMediaSaver.ensureDir();
    const isPhoto: boolean = item.isPhotoSlide && item.imageUrls.length > 0;
    const ext: string = isPhoto ? 'jpg' : 'mp4';
    const urls: string[] = isPhoto ? [item.imageUrls[0]] : item.playUrls;
    if (urls.length === 0) {
      return { ok: false, localPath: '', sizeBytes: 0, message: '未找到可用的无水印媒体地址' };
    }

    const buf: ArrayBuffer | null = await DouMediaSaver.downloadBytes(urls);
    if (buf === null) {
      return { ok: false, localPath: '', sizeBytes: 0, message: '媒体下载失败，请稍后重试' };
    }

    const filePath: string = dir + '/douflow_' + item.awemeId + '_' + Date.now() + '.' + ext;
    if (!DouMediaSaver.writeSandboxFile(filePath, buf)) {
      return { ok: false, localPath: '', sizeBytes: 0, message: '本地存储写入失败' };
    }

    let albumSaved: boolean = false;
    if (writeToAlbum) {
      albumSaved = await DouMediaSaver.commitToSystemAlbum(
        buf,
        isPhoto ? photoAccessHelper.PhotoType.IMAGE : photoAccessHelper.PhotoType.VIDEO,
        ext
      );
    }

    const rec: SavedMediaRecord = {
      id: item.awemeId + '_' + Date.now(),
      awemeId: item.awemeId,
      title: item.desc !== '' ? item.desc : (item.author.nickname + '的作品'),
      authorName: item.author.nickname,
      cover: item.cover,
      kind: isPhoto ? 'image' : 'video',
      localPath: filePath,
      savedAt: Date.now(),
      sizeBytes: buf.byteLength
    };
    PrefsStore.pushSavedMedia(rec);

    return {
      ok: true,
      localPath: filePath,
      sizeBytes: buf.byteLength,
      message: albumSaved ? '无水印作品已保存到系统相册' : '无水印作品已保存到「我的 - 下载管理」'
    };
  }

  /** 将登录二维码 Base64 PNG 一键存入系统相册（方便单机在抖音 App 扫一扫相册登录） */
  static async savePngBase64ToAlbum(base64OrDataUri: string, writeToAlbum: boolean): Promise<boolean> {
    if (base64OrDataUri === '') {
      return false;
    }
    try {
      const comma: number = base64OrDataUri.indexOf(',');
      const pure: string = (comma >= 0 ? base64OrDataUri.substring(comma + 1) : base64OrDataUri)
        .replace(/\s+/g, '');
      if (pure.length < 32) {
        return false;
      }
      const helper: util.Base64Helper = new util.Base64Helper();
      const bytes: Uint8Array = helper.decodeSync(pure);
      const buf: ArrayBuffer = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
      if (writeToAlbum) {
        const ok: boolean = await DouMediaSaver.commitToSystemAlbum(
          buf,
          photoAccessHelper.PhotoType.IMAGE,
          'png'
        );
        if (ok) {
          return true;
        }
      }
      const dir: string = DouMediaSaver.ensureDir();
      return DouMediaSaver.writeSandboxFile(dir + '/login_qr_' + Date.now() + '.png', buf);
    } catch (e) {
      hilog.warn(0x0000, TAG, 'savePngBase64ToAlbum err: %{public}s', String(e));
      return false;
    }
  }

  private static async commitToSystemAlbum(
    data: ArrayBuffer,
    photoType: photoAccessHelper.PhotoType,
    ext: string
  ): Promise<boolean> {
    let file: fs.File | null = null;
    try {
      const helper: photoAccessHelper.PhotoAccessHelper = photoAccessHelper.getPhotoAccessHelper(AppCtx.ability());
      const uri: string = await helper.createAsset(photoType, ext);
      file = fs.openSync(uri, fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, data);
      return true;
    } catch (e) {
      hilog.warn(0x0000, TAG, 'commitToSystemAlbum fallback to sandbox: %{public}s', String(e));
      return false;
    } finally {
      if (file !== null) {
        try {
          fs.closeSync(file);
        } catch (_e) {
        }
      }
    }
  }
}
