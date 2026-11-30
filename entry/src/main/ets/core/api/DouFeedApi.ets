import { Format } from '../../common/Format';
import {
  DouAuthor,
  DouBitrateTrack,
  DouLiveRoom,
  DouMixInfo,
  DouMusic,
  DouVideoItem
} from '../../common/Types';
import { DouHttp, J } from '../net/DouHttp';
import { FeedFilterEngine, FilterResult } from '../net/FeedFilterEngine';
import { PrefsStore } from '../storage/PrefsStore';

export interface VideoFeedPage {
  items: DouVideoItem[];
  filteredCount: number;
  hasMore: boolean;
  cursor: string;
  errorMsg: string;
}

/**
 * 抖音视频流、作品详情、直播流与统一 Aweme 实体解析中心。
 * 实测关键策略：
 * - 优先排序 www.douyin.com/aweme/v1/play/ 播放链接（实测 206 Partial Content 直通），
 *   避开 v3-web-prime.douyinvod.com 对原生端侧返回 403 的问题，同时保留全链路备选降级；
 * - 兼容 module/feed 中 card.aweme 为 JSON 字符串的结构。
 */
export class DouFeedApi {
  /** 按实测可用性重排播放地址：优先 www.douyin.com/aweme/v1/play/，其次普通非 prime CDN */
  static rankPlayUrls(raw: string[]): string[] {
    const playApi: string[] = [];
    const regularCdn: string[] = [];
    const primeCdn: string[] = [];
    const seen: Set<string> = new Set<string>();

    for (let i: number = 0; i < raw.length; i++) {
      const u: string = Format.imgUrl(raw[i]);
      if (u === '' || seen.has(u)) {
        continue;
      }
      seen.add(u);
      if (u.indexOf('/aweme/v1/play/') >= 0) {
        playApi.push(u);
      } else if (u.indexOf('-prime.douyinvod.com') >= 0) {
        primeCdn.push(u);
      } else {
        regularCdn.push(u);
      }
    }
    const merged: string[] = [];
    for (let i: number = 0; i < playApi.length; i++) {
      merged.push(playApi[i]);
    }
    for (let i: number = 0; i < regularCdn.length; i++) {
      merged.push(regularCdn[i]);
    }
    for (let i: number = 0; i < primeCdn.length; i++) {
      merged.push(primeCdn[i]);
    }
    return merged;
  }

  private static firstImageUrl(obj: Record<string, Object> | null): string {
    const urls: string[] = J.strList(obj, 'url_list');
    for (let i: number = 0; i < urls.length; i++) {
      const u: string = Format.imgUrl(urls[i]);
      if (u !== '') {
        return u;
      }
    }
    return '';
  }

  private static qualityLabelOf(gearName: string, height: number): string {
    const lower: string = gearName.toLowerCase();
    if (lower.indexOf('1080') >= 0 || height >= 1000) {
      return '1080P';
    }
    if (lower.indexOf('720') >= 0 || height >= 700) {
      return '720P';
    }
    if (lower.indexOf('540') >= 0 || height >= 500) {
      return '540P';
    }
    return '标清';
  }

  static parseAuthor(o: Record<string, Object> | null): DouAuthor {
    const avatarThumb: Record<string, Object> | null = J.subObj(o, 'avatar_thumb');
    const avatarLarger: Record<string, Object> | null = J.subObj(o, 'avatar_larger');
    const avatar: string = DouFeedApi.firstImageUrl(avatarThumb) !== ''
      ? DouFeedApi.firstImageUrl(avatarThumb)
      : DouFeedApi.firstImageUrl(avatarLarger);
    const secUid: string = J.str(o, 'sec_uid');
    const localFollowed: string[] = PrefsStore.loadFollowedSecUids();
    const followStatus: number = J.num(o, 'follow_status', 0);
    return {
      uid: J.str(o, 'uid'),
      secUid: secUid,
      nickname: J.str(o, 'nickname', '抖音用户'),
      uniqueId: J.str(o, 'unique_id') !== '' ? J.str(o, 'unique_id') : J.str(o, 'short_id'),
      avatar: avatar,
      signature: J.str(o, 'signature'),
      followerCount: J.num(o, 'follower_count', 0),
      followingCount: J.num(o, 'following_count', 0),
      favoritedCount: J.num(o, 'total_favorited', 0),
      awemeCount: J.num(o, 'aweme_count', 0),
      ipLocation: J.str(o, 'ip_location'),
      verifiedReason: J.str(o, 'custom_verify') !== '' ? J.str(o, 'custom_verify') : J.str(o, 'enterprise_verify_reason'),
      isFollowed: followStatus > 0 || (secUid !== '' && localFollowed.indexOf(secUid) >= 0)
    };
  }

  static parseAweme(rawObj: Record<string, Object> | null): DouVideoItem | null {
    if (rawObj === null) {
      return null;
    }
    const awemeId: string = J.str(rawObj, 'aweme_id');
    if (awemeId === '') {
      return null;
    }
    const author: DouAuthor = DouFeedApi.parseAuthor(J.subObj(rawObj, 'author'));
    const statsObj: Record<string, Object> | null = J.subObj(rawObj, 'statistics');
    const videoObj: Record<string, Object> | null = J.subObj(rawObj, 'video');
    const musicObj: Record<string, Object> | null = J.subObj(rawObj, 'music');
    const mixObj: Record<string, Object> | null = J.subObj(rawObj, 'mix_info');

    const awemeType: number = J.num(rawObj, 'aweme_type', 0);
    const imagesArr: Object[] = J.subArr(rawObj, 'images');
    const imageUrls: string[] = [];
    for (let i: number = 0; i < imagesArr.length; i++) {
      const imgObj: Record<string, Object> | null = J.obj(imagesArr[i]);
      const url: string = DouFeedApi.firstImageUrl(imgObj);
      if (url !== '') {
        imageUrls.push(url);
      }
    }
    const isPhotoSlide: boolean = awemeType === 68 || imageUrls.length > 0;
    const isAd: boolean = J.bool(rawObj, 'is_ads', false) || J.num(rawObj, 'ad_aweme_source', 0) > 0;
    const cellRoom: Record<string, Object> | null = J.subObj(rawObj, 'cell_room');
    const rawRoom: Record<string, Object> | null = J.subObj(rawObj, 'raw_ad_data');
    const isLiveCard: boolean = cellRoom !== null || awemeType === 101;
    let liveWebRid: string = '';
    if (cellRoom !== null) {
      const rawDataStr: string = J.str(cellRoom, 'rawdata');
      if (rawDataStr !== '') {
        try {
          const roomJson: Record<string, Object> | null = J.obj(JSON.parse(rawDataStr) as Object);
          const ownerObj: Record<string, Object> | null = J.subObj(roomJson, 'owner');
          liveWebRid = J.str(ownerObj, 'web_rid');
        } catch (_e) {
        }
      }
    }
    const isAdFinal: boolean = isAd || rawRoom !== null;

    // 封面提取
    let cover: string = DouFeedApi.firstImageUrl(J.subObj(videoObj, 'origin_cover'));
    if (cover === '') {
      cover = DouFeedApi.firstImageUrl(J.subObj(videoObj, 'cover'));
    }
    if (cover === '' && imageUrls.length > 0) {
      cover = imageUrls[0];
    }
    const dynamicCover: string = DouFeedApi.firstImageUrl(J.subObj(videoObj, 'dynamic_cover'));

    // 视频多码率轨解析
    const bitrates: DouBitrateTrack[] = [];
    const brArr: Object[] = J.subArr(videoObj, 'bit_rate');
    for (let i: number = 0; i < brArr.length; i++) {
      const brObj: Record<string, Object> | null = J.obj(brArr[i]);
      const pa: Record<string, Object> | null = J.subObj(brObj, 'play_addr');
      const ranked: string[] = DouFeedApi.rankPlayUrls(J.strList(pa, 'url_list'));
      if (ranked.length === 0) {
        continue;
      }
      const gearName: string = J.str(brObj, 'gear_name');
      const h: number = J.num(pa, 'height', J.num(videoObj, 'height', 1280));
      const w: number = J.num(pa, 'width', J.num(videoObj, 'width', 720));
      bitrates.push({
        gearName: gearName,
        qualityLabel: DouFeedApi.qualityLabelOf(gearName, h),
        bitRate: J.num(brObj, 'bit_rate', 0),
        isH265: J.num(brObj, 'is_h265', 0) === 1,
        width: w,
        height: h,
        urls: ranked
      });
    }

    // 综合最优直链列表：优先 H.264 高码率（除非用户开启 preferH265）
    const preferH265: boolean = PrefsStore.settings().preferH265;
    const preferHigh: boolean = PrefsStore.settings().preferHighQuality;
    const playCandidates: string[] = [];
    if (bitrates.length > 0) {
      const sorted: DouBitrateTrack[] = [];
      for (let i: number = 0; i < bitrates.length; i++) {
        sorted.push(bitrates[i]);
      }
      sorted.sort((a: DouBitrateTrack, b: DouBitrateTrack) => {
        const aCodec: number = (a.isH265 === preferH265) ? 1 : 0;
        const bCodec: number = (b.isH265 === preferH265) ? 1 : 0;
        if (aCodec !== bCodec) {
          return bCodec - aCodec;
        }
        return preferHigh ? (b.bitRate - a.bitRate) : (a.bitRate - b.bitRate);
      });
      for (let i: number = 0; i < sorted.length && i < 3; i++) {
        for (let j: number = 0; j < sorted[i].urls.length; j++) {
          playCandidates.push(sorted[i].urls[j]);
        }
      }
    }
    const basePlayUrls: string[] = J.strList(J.subObj(videoObj, 'play_addr'), 'url_list');
    for (let i: number = 0; i < basePlayUrls.length; i++) {
      playCandidates.push(basePlayUrls[i]);
    }
    const finalPlayUrls: string[] = DouFeedApi.rankPlayUrls(playCandidates);

    // 音乐解析
    const music: DouMusic = {
      id: J.str(musicObj, 'id_str') !== '' ? J.str(musicObj, 'id_str') : J.str(musicObj, 'id'),
      title: J.str(musicObj, 'title', author.nickname + '创作的原声'),
      author: J.str(musicObj, 'author', author.nickname),
      cover: DouFeedApi.firstImageUrl(J.subObj(musicObj, 'cover_thumb')),
      playUrl: DouFeedApi.firstImageUrl(J.subObj(musicObj, 'play_url')),
      durationSec: J.num(musicObj, 'duration', 0)
    };

    // 合集解析
    const mixStat: Record<string, Object> | null = J.subObj(mixObj, 'statis');
    const mix: DouMixInfo = {
      mixId: J.str(mixObj, 'mix_id'),
      mixName: J.str(mixObj, 'mix_name'),
      cover: DouFeedApi.firstImageUrl(J.subObj(mixObj, 'cover_url')),
      currentEpisode: J.num(mixStat, 'current_episode', 0),
      totalEpisodes: J.num(mixStat, 'updated_to_episode', 0),
      desc: J.str(mixObj, 'desc')
    };

    // 话题标签
    const tags: string[] = [];
    const textExtra: Object[] = J.subArr(rawObj, 'text_extra');
    for (let i: number = 0; i < textExtra.length; i++) {
      const te: Record<string, Object> | null = J.obj(textExtra[i]);
      const hName: string = J.str(te, 'hashtag_name');
      if (hName !== '' && tags.indexOf(hName) < 0) {
        tags.push(hName);
      }
    }

    const likedIds: string[] = PrefsStore.loadLikedIds();
    const isDigged: boolean = J.num(rawObj, 'user_digged', 0) === 1 || likedIds.indexOf(awemeId) >= 0;
    const isCollected: boolean = J.num(rawObj, 'collect_stat', 0) === 1 || PrefsStore.isLocallyFav(awemeId);

    let durMs: number = J.num(videoObj, 'duration', 0);
    if (durMs <= 0) {
      durMs = J.num(rawObj, 'duration', 0);
    }

    return {
      awemeId: awemeId,
      desc: J.str(rawObj, 'desc'),
      createTime: J.num(rawObj, 'create_time', 0),
      awemeType: awemeType,
      isPhotoSlide: isPhotoSlide,
      isAd: isAdFinal,
      isLiveCard: isLiveCard,
      cover: cover,
      dynamicCover: dynamicCover,
      playUrls: finalPlayUrls,
      bitrates: bitrates,
      imageUrls: imageUrls,
      width: J.num(videoObj, 'width', 720),
      height: J.num(videoObj, 'height', 1280),
      durationMs: durMs,
      diggCount: J.num(statsObj, 'digg_count', 0),
      commentCount: J.num(statsObj, 'comment_count', 0),
      collectCount: J.num(statsObj, 'collect_count', 0),
      shareCount: J.num(statsObj, 'share_count', 0),
      isDigged: isDigged,
      isCollected: isCollected,
      author: author,
      music: music,
      mix: mix,
      tags: tags,
      shareUrl: J.str(rawObj, 'share_url') !== ''
        ? J.str(rawObj, 'share_url')
        : ('https://www.douyin.com/video/' + awemeId),
      liveWebRid: liveWebRid
    };
  }

  private static parseAwemeList(arr: Object[]): DouVideoItem[] {
    const out: DouVideoItem[] = [];
    for (let i: number = 0; i < arr.length; i++) {
      const item: DouVideoItem | null = DouFeedApi.parseAweme(J.obj(arr[i]));
      if (item !== null && (item.playUrls.length > 0 || item.imageUrls.length > 0)) {
        out.push(item);
      }
    }
    return out;
  }

  /**
   * 推荐竖屏流：聚合 tab/feed + channel/feed，保证游客和登录用户均首屏一次拿满 10+ 条高质量视频！
   */
  static async fetchRecommendFeed(refreshIndex: number, tagId: string = ''): Promise<VideoFeedPage> {
    const rawItems: DouVideoItem[] = [];
    const seenIds: Set<string> = new Set<string>();

    const appendUnique = (list: DouVideoItem[]): void => {
      for (let i: number = 0; i < list.length; i++) {
        if (!seenIds.has(list[i].awemeId)) {
          seenIds.add(list[i].awemeId);
          rawItems.push(list[i]);
        }
      }
    };

    if (tagId === '') {
      const p1: Map<string, string> = new Map<string, string>();
      p1.set('count', '10');
      p1.set('refresh_index', String(refreshIndex));
      p1.set('video_type_select', '1');
      p1.set('aweme_pc_rec_raw_data', '{"is_client":false}');
      const tabRes: Record<string, Object> | null = await DouHttp.getJson(
        '/aweme/v1/web/tab/feed/',
        p1,
        { referer: 'https://www.douyin.com/?recommend=1', needWebSign: false }
      );
      if (tabRes !== null) {
        appendUnique(DouFeedApi.parseAwemeList(J.subArr(tabRes, 'aweme_list')));
      }
    }

    // 补充高密度 channel/feed（实测单次稳定返回 10 条 1080P 精品视频）
    if (rawItems.length < 8) {
      const p2: Map<string, string> = new Map<string, string>();
      p2.set('tag_id', tagId);
      p2.set('share_type', 'link');
      p2.set('count', '12');
      p2.set('refresh_index', String(refreshIndex));
      const chRes: Record<string, Object> | null = await DouHttp.getJson(
        '/aweme/v1/web/channel/feed/',
        p2,
        { referer: 'https://www.douyin.com/discover', needWebSign: false }
      );
      if (chRes !== null) {
        appendUnique(DouFeedApi.parseAwemeList(J.subArr(chRes, 'aweme_list')));
      }
    }

    if (rawItems.length === 0) {
      return { items: [], filteredCount: 0, hasMore: false, cursor: '', errorMsg: '推荐流加载失败，请下拉刷新或检查网络' };
    }
    const filtered: FilterResult = FeedFilterEngine.apply(rawItems);
    return {
      items: filtered.items,
      filteredCount: filtered.filteredCount,
      hasMore: true,
      cursor: String(refreshIndex + 1),
      errorMsg: ''
    };
  }

  /** 精选瀑布流（module/feed，兼容 card.aweme JSON 字符串格式，支持多分类） */
  static async fetchCuratedModuleFeed(moduleId: string, refreshIndex: number): Promise<VideoFeedPage> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('module_id', moduleId !== '' ? moduleId : '3003101');
    p.set('count', '16');
    p.set('filterGids', '');
    p.set('presented_ids', '');
    p.set('refer_type', '10');
    p.set('refer_id', '');
    p.set('refresh_index', String(refreshIndex));
    p.set('awemePcRecRawData', '{"is_client":false}');

    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/module/feed/',
      p,
      { referer: 'https://www.douyin.com/jingxuan', needWebSign: false }
    );
    const rawItems: DouVideoItem[] = [];
    if (res !== null) {
      const cards: Object[] = J.subArr(res, 'cards');
      for (let i: number = 0; i < cards.length; i++) {
        const cardObj: Record<string, Object> | null = J.obj(cards[i]);
        if (cardObj === null) {
          continue;
        }
        const awemeField: Object | undefined = cardObj['aweme'];
        let awemeObj: Record<string, Object> | null = null;
        if (typeof awemeField === 'string' && awemeField.length > 2) {
          try {
            awemeObj = J.obj(JSON.parse(awemeField) as Object);
          } catch (_e) {
          }
        } else {
          awemeObj = J.obj(awemeField);
        }
        const parsed: DouVideoItem | null = DouFeedApi.parseAweme(awemeObj);
        if (parsed !== null && (parsed.playUrls.length > 0 || parsed.imageUrls.length > 0)) {
          rawItems.push(parsed);
        }
      }
    }
    if (rawItems.length === 0) {
      return await DouFeedApi.fetchRecommendFeed(refreshIndex, '');
    }
    const filtered: FilterResult = FeedFilterEngine.apply(rawItems);
    return {
      items: filtered.items,
      filteredCount: filtered.filteredCount,
      hasMore: J.num(res, 'has_more', 1) !== 0,
      cursor: String(refreshIndex + 1),
      errorMsg: ''
    };
  }

  /** 关注流（需登录；未登录时友好引导） */
  static async fetchFollowFeed(cursor: string): Promise<VideoFeedPage> {
    if (!DouHttp.isLoggedIn()) {
      return { items: [], filteredCount: 0, hasMore: false, cursor: '', errorMsg: '登录抖音账号后即可同步关注动态' };
    }
    const p: Map<string, string> = new Map<string, string>();
    p.set('cursor', cursor !== '' ? cursor : '0');
    p.set('level', '1');
    p.set('count', '12');
    p.set('pull_type', cursor === '' || cursor === '0' ? '2' : '1');
    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/follow/feed/',
      p,
      { referer: 'https://www.douyin.com/follow', preferWebBridge: true }
    );
    if (res === null) {
      return { items: [], filteredCount: 0, hasMore: false, cursor: '', errorMsg: '关注流暂时不可用，请稍后重试' };
    }
    const dataList: Object[] = J.subArr(res, 'data');
    const rawItems: DouVideoItem[] = [];
    for (let i: number = 0; i < dataList.length; i++) {
      const entry: Record<string, Object> | null = J.obj(dataList[i]);
      const aweme: Record<string, Object> | null = J.subObj(entry, 'aweme');
      const item: DouVideoItem | null = DouFeedApi.parseAweme(aweme !== null ? aweme : entry);
      if (item !== null && (item.playUrls.length > 0 || item.imageUrls.length > 0)) {
        rawItems.push(item);
      }
    }
    const filtered: FilterResult = FeedFilterEngine.apply(rawItems);
    return {
      items: filtered.items,
      filteredCount: filtered.filteredCount,
      hasMore: J.num(res, 'has_more', 0) === 1,
      cursor: J.str(res, 'cursor', ''),
      errorMsg: ''
    };
  }

  /** 单条作品详情（支持粘贴链接/口令/aweme_id 直达播放） */
  static async fetchAwemeDetail(awemeId: string): Promise<DouVideoItem | null> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('aweme_id', awemeId);
    p.set('version_code', '190500');
    p.set('version_name', '19.5.0');
    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/aweme/detail/',
      p,
      { referer: 'https://www.douyin.com/video/' + awemeId }
    );
    if (res === null) {
      return null;
    }
    return DouFeedApi.parseAweme(J.subObj(res, 'aweme_detail'));
  }

  /** 相关推荐视频（单条播放结束后无缝续播） */
  static async fetchRelatedVideos(awemeId: string): Promise<DouVideoItem[]> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('aweme_id', awemeId);
    p.set('count', '10');
    p.set('filterGids', '');
    p.set('refresh_index', '1');
    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/aweme/related/',
      p,
      { referer: 'https://www.douyin.com/video/' + awemeId }
    );
    if (res === null) {
      return [];
    }
    return FeedFilterEngine.apply(DouFeedApi.parseAwemeList(J.subArr(res, 'aweme_list'))).items;
  }

  /** 抖音直播间拉流信息（live.douyin.com/webcast/room/web/enter/） */
  static async fetchLiveRoom(webRid: string): Promise<DouLiveRoom | null> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('app_name', 'douyin_web');
    p.set('live_id', '1');
    p.set('language', 'zh-CN');
    p.set('enter_from', 'web_live');
    p.set('web_rid', webRid);
    p.set('enter_source', '');
    p.set('is_need_double_stream', 'false');

    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/webcast/room/web/enter/',
      p,
      {
        customHost: 'https://live.douyin.com',
        referer: 'https://live.douyin.com/',
        origin: 'https://live.douyin.com',
        allowWebFallback: false
      }
    );
    if (res === null) {
      return null;
    }
    const dataObj: Record<string, Object> | null = J.subObj(res, 'data');
    const rooms: Object[] = J.subArr(dataObj, 'data');
    const roomObj: Record<string, Object> | null = rooms.length > 0 ? J.obj(rooms[0]) : null;
    if (roomObj === null) {
      return null;
    }
    const ownerObj: Record<string, Object> | null = J.subObj(roomObj, 'owner');
    const userObj: Record<string, Object> | null = J.subObj(dataObj, 'user');
    const streamUrl: Record<string, Object> | null = J.subObj(roomObj, 'stream_url');
    const hlsMap: Record<string, Object> | null = J.subObj(streamUrl, 'hls_pull_url_map');
    const flvMap: Record<string, Object> | null = J.subObj(streamUrl, 'flv_pull_url');

    const collectStreams = (m: Record<string, Object> | null): string[] => {
      const out: string[] = [];
      if (m === null) {
        return out;
      }
      const order: string[] = ['FULL_HD1', 'HD1', 'SD1', 'SD2', 'ORIGION'];
      for (let i: number = 0; i < order.length; i++) {
        const u: string = Format.imgUrl(J.str(m, order[i]));
        if (u !== '' && out.indexOf(u) < 0) {
          out.push(u);
        }
      }
      const keys: string[] = Object.keys(m);
      for (let i: number = 0; i < keys.length; i++) {
        const u: string = Format.imgUrl(J.str(m, keys[i]));
        if (u !== '' && out.indexOf(u) < 0) {
          out.push(u);
        }
      }
      return out;
    };

    const hlsUrls: string[] = collectStreams(hlsMap);
    const flvUrls: string[] = collectStreams(flvMap);
    const fallbackHls: string = Format.imgUrl(J.str(streamUrl, 'hls_pull_url'));
    if (fallbackHls !== '' && hlsUrls.indexOf(fallbackHls) < 0) {
      hlsUrls.push(fallbackHls);
    }

    const avatarSrc: Record<string, Object> | null = ownerObj !== null
      ? J.subObj(ownerObj, 'avatar_thumb')
      : J.subObj(userObj, 'avatar_thumb');

    return {
      webRid: webRid,
      roomId: J.str(roomObj, 'id_str'),
      title: J.str(roomObj, 'title', '抖音直播间'),
      ownerName: ownerObj !== null ? J.str(ownerObj, 'nickname', '主播') : J.str(userObj, 'nickname', '主播'),
      ownerAvatar: DouFeedApi.firstImageUrl(avatarSrc),
      ownerSecUid: ownerObj !== null ? J.str(ownerObj, 'sec_uid') : J.str(userObj, 'sec_uid'),
      cover: DouFeedApi.firstImageUrl(J.subObj(roomObj, 'cover')),
      viewerCount: J.num(roomObj, 'user_count', 0),
      status: J.num(roomObj, 'status', 4),
      hlsUrls: hlsUrls,
      flvUrls: flvUrls
    };
  }
}
