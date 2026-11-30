import { Format } from '../../common/Format';
import {
  DouAuthor,
  DouCommentItem,
  DouHotWordItem,
  DouMixInfo,
  DouVideoItem
} from '../../common/Types';
import { DouHttp, J } from '../net/DouHttp';
import { DouFeedApi } from './DouFeedApi';

export interface CommentPageResult {
  items: DouCommentItem[];
  total: number;
  cursor: number;
  hasMore: boolean;
  errorMsg: string;
}

export interface SearchPageResult {
  videos: DouVideoItem[];
  users: DouAuthor[];
  cursor: number;
  hasMore: boolean;
  errorMsg: string;
}

export interface AuthorPostsResult {
  items: DouVideoItem[];
  cursor: string;
  hasMore: boolean;
}

/**
 * 抖音互动与发现接口层：
 * 热榜（4 榜单）、全局搜索、评论/二级回复/发表评论、点赞/收藏/关注、作者主页/作品/喜欢/合集、登录态核验。
 */
export class DouInteractApi {
  /** 抖音热榜（hot / entertainment / society / challenge） */
  static async fetchHotBoard(board: string = 'hot'): Promise<DouHotWordItem[]> {
    let boardType: string = '0';
    let subType: string = '';
    if (board === 'entertainment') {
      boardType = '2';
      subType = '2';
    } else if (board === 'society') {
      boardType = '2';
      subType = '4';
    } else if (board === 'challenge') {
      boardType = '2';
      subType = 'hotspot_challenge';
    }
    const p: Map<string, string> = new Map<string, string>();
    p.set('detail_list', '1');
    p.set('source', '6');
    p.set('board_type', boardType);
    p.set('board_sub_type', subType);
    p.set('version_code', '170400');
    p.set('version_name', '17.4.0');

    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/hot/search/list/',
      p,
      { referer: 'https://www.douyin.com/discover', needWebSign: false }
    );
    if (res === null) {
      return [];
    }
    const dataObj: Record<string, Object> | null = J.subObj(res, 'data');
    const words: Object[] = J.subArr(dataObj, 'word_list');
    const out: DouHotWordItem[] = [];
    for (let i: number = 0; i < words.length; i++) {
      const w: Record<string, Object> | null = J.obj(words[i]);
      if (w === null) {
        continue;
      }
      const coverObj: Record<string, Object> | null = J.subObj(w, 'word_cover');
      const coverUrls: string[] = J.strList(coverObj, 'url_list');
      out.push({
        position: J.num(w, 'position', i + 1),
        word: J.str(w, 'word'),
        hotValue: J.num(w, 'hot_value', 0),
        label: J.num(w, 'label', 0),
        videoCount: J.num(w, 'video_count', 0),
        cover: coverUrls.length > 0 ? Format.imgUrl(coverUrls[0]) : '',
        sentenceId: J.str(w, 'sentence_id')
      });
    }
    return out;
  }

  /** 全局视频/综合搜索 */
  static async searchVideos(keyword: string, offset: number = 0, sortType: number = 0): Promise<SearchPageResult> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('search_channel', 'aweme_video_web');
    p.set('enable_history', '1');
    p.set('keyword', keyword);
    p.set('search_source', 'normal_search');
    p.set('query_correct_type', '1');
    p.set('is_filter_search', sortType > 0 ? '1' : '0');
    p.set('sort_type', String(sortType));
    p.set('publish_time', '0');
    p.set('offset', String(offset));
    p.set('count', '15');

    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/search/item/',
      p,
      {
        referer: 'https://www.douyin.com/search/' + encodeURIComponent(keyword)
      }
    );
    const videos: DouVideoItem[] = [];
    const users: DouAuthor[] = [];
    if (res !== null) {
      const dataArr: Object[] = J.subArr(res, 'data');
      for (let i: number = 0; i < dataArr.length; i++) {
        const entry: Record<string, Object> | null = J.obj(dataArr[i]);
        const awemeObj: Record<string, Object> | null = J.subObj(entry, 'aweme_info');
        const v: DouVideoItem | null = DouFeedApi.parseAweme(awemeObj);
        if (v !== null && (v.playUrls.length > 0 || v.imageUrls.length > 0)) {
          videos.push(v);
        }
        const userList: Object[] = J.subArr(entry, 'user_list');
        for (let u: number = 0; u < userList.length; u++) {
          const uEntry: Record<string, Object> | null = J.obj(userList[u]);
          const uInfo: Record<string, Object> | null = J.subObj(uEntry, 'user_info');
          if (uInfo !== null) {
            users.push(DouFeedApi.parseAuthor(uInfo));
          }
        }
      }
    }
    return {
      videos: videos,
      users: users,
      cursor: J.num(res, 'cursor', offset + videos.length),
      hasMore: J.num(res, 'has_more', 0) === 1,
      errorMsg: videos.length === 0 && users.length === 0 ? '未搜到匹配作品，可尝试登录账号解锁完整搜索' : ''
    };
  }

  private static parseComment(raw: Record<string, Object> | null, awemeId: string): DouCommentItem | null {
    if (raw === null) {
      return null;
    }
    const cid: string = J.str(raw, 'cid');
    if (cid === '') {
      return null;
    }
    const userObj: Record<string, Object> | null = J.subObj(raw, 'user');
    const avatarObj: Record<string, Object> | null = J.subObj(userObj, 'avatar_thumb');
    const avatarUrls: string[] = J.strList(avatarObj, 'url_list');

    const nested: DouCommentItem[] = [];
    const replyArr: Object[] = J.subArr(raw, 'reply_comment');
    for (let i: number = 0; i < replyArr.length; i++) {
      const sub: DouCommentItem | null = DouInteractApi.parseComment(J.obj(replyArr[i]), awemeId);
      if (sub !== null) {
        nested.push(sub);
      }
    }

    return {
      cid: cid,
      awemeId: awemeId,
      text: J.str(raw, 'text'),
      createTime: J.num(raw, 'create_time', 0),
      diggCount: J.num(raw, 'digg_count', 0),
      isDigged: J.num(raw, 'user_digged', 0) === 1,
      replyCount: J.num(raw, 'reply_comment_total', nested.length),
      ipLabel: J.str(raw, 'ip_label'),
      authorName: J.str(userObj, 'nickname', '抖音网友'),
      authorAvatar: avatarUrls.length > 0 ? Format.imgUrl(avatarUrls[0]) : '',
      authorSecUid: J.str(userObj, 'sec_uid'),
      replyToName: J.str(raw, 'reply_to_username'),
      isAuthorDigged: J.bool(raw, 'is_author_digged', false),
      replies: nested,
      repliesLoaded: nested.length > 0,
      repliesLoading: false,
      repliesCursor: nested.length,
      repliesHasMore: J.num(raw, 'reply_comment_total', 0) > nested.length
    };
  }

  /** 一级评论列表 */
  static async fetchComments(awemeId: string, cursor: number = 0, count: number = 20): Promise<CommentPageResult> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('aweme_id', awemeId);
    p.set('cursor', String(cursor));
    p.set('count', String(count));
    p.set('item_type', '0');
    p.set('insert_ids', '');
    p.set('whale_cut_token', '');
    p.set('cut_version', '1');
    p.set('rcFT', '');

    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/comment/list/',
      p,
      { referer: 'https://www.douyin.com/video/' + awemeId }
    );
    if (res === null) {
      return { items: [], total: 0, cursor: cursor, hasMore: false, errorMsg: '评论区加载失败，请稍后重试或登录' };
    }
    const list: Object[] = J.subArr(res, 'comments');
    const out: DouCommentItem[] = [];
    for (let i: number = 0; i < list.length; i++) {
      const item: DouCommentItem | null = DouInteractApi.parseComment(J.obj(list[i]), awemeId);
      if (item !== null) {
        out.push(item);
      }
    }
    return {
      items: out,
      total: J.num(res, 'total', out.length),
      cursor: J.num(res, 'cursor', cursor + out.length),
      hasMore: J.num(res, 'has_more', 0) === 1,
      errorMsg: ''
    };
  }

  /** 二级楼中楼回复 */
  static async fetchCommentReplies(
    awemeId: string,
    commentId: string,
    cursor: number = 0,
    count: number = 10
  ): Promise<CommentPageResult> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('item_id', awemeId);
    p.set('comment_id', commentId);
    p.set('cursor', String(cursor));
    p.set('count', String(count));
    p.set('item_type', '0');

    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/comment/list/reply/',
      p,
      { referer: 'https://www.douyin.com/video/' + awemeId }
    );
    if (res === null) {
      return { items: [], total: 0, cursor: cursor, hasMore: false, errorMsg: '' };
    }
    const list: Object[] = J.subArr(res, 'comments');
    const out: DouCommentItem[] = [];
    for (let i: number = 0; i < list.length; i++) {
      const item: DouCommentItem | null = DouInteractApi.parseComment(J.obj(list[i]), awemeId);
      if (item !== null) {
        out.push(item);
      }
    }
    return {
      items: out,
      total: J.num(res, 'total', out.length),
      cursor: J.num(res, 'cursor', cursor + out.length),
      hasMore: J.num(res, 'has_more', 0) === 1,
      errorMsg: ''
    };
  }

  /** 发表评论或回复（需登录） */
  static async publishComment(awemeId: string, text: string, replyId: string = ''): Promise<DouCommentItem | null> {
    if (!DouHttp.isLoggedIn()) {
      return null;
    }
    const body: Map<string, string> = new Map<string, string>();
    body.set('aweme_id', awemeId);
    body.set('text', text);
    body.set('text_extra', '[]');
    body.set('one_level_comment_rank', '-1');
    if (replyId !== '') {
      body.set('reply_id', replyId);
    }
    const res: Record<string, Object> | null = await DouHttp.postFormJson(
      '/aweme/v1/web/comment/publish',
      new Map<string, string>(),
      body
    );
    if (res === null || J.num(res, 'status_code', -1) !== 0) {
      return null;
    }
    return DouInteractApi.parseComment(J.subObj(res, 'comment'), awemeId);
  }

  /** 点赞 / 取消点赞作品（已登录时同步到抖音云端） */
  static async diggAweme(awemeId: string, like: boolean): Promise<boolean> {
    if (!DouHttp.isLoggedIn()) {
      return false;
    }
    const body: Map<string, string> = new Map<string, string>();
    body.set('aweme_id', awemeId);
    body.set('item_type', '0');
    body.set('type', like ? '1' : '0');
    const res: Record<string, Object> | null = await DouHttp.postFormJson(
      '/aweme/v1/web/commit/item/digg/',
      new Map<string, string>(),
      body
    );
    return res !== null && J.num(res, 'status_code', -1) === 0;
  }

  /** 收藏 / 取消收藏作品（已登录时同步云端） */
  static async collectAweme(awemeId: string, collect: boolean): Promise<boolean> {
    if (!DouHttp.isLoggedIn()) {
      return false;
    }
    const body: Map<string, string> = new Map<string, string>();
    body.set('aweme_id', awemeId);
    body.set('action', collect ? '1' : '0');
    const res: Record<string, Object> | null = await DouHttp.postFormJson(
      '/aweme/v1/web/aweme/collect/',
      new Map<string, string>(),
      body
    );
    return res !== null && J.num(res, 'status_code', -1) === 0;
  }

  /** 关注 / 取消关注作者（已登录时同步云端） */
  static async followAuthor(secUid: string, follow: boolean): Promise<boolean> {
    if (!DouHttp.isLoggedIn() || secUid === '') {
      return false;
    }
    const body: Map<string, string> = new Map<string, string>();
    body.set('sec_user_id', secUid);
    body.set('type', follow ? '1' : '0');
    body.set('from', '19');
    body.set('from_pre', '0');
    const res: Record<string, Object> | null = await DouHttp.postFormJson(
      '/aweme/v1/web/commit/follow/user/',
      new Map<string, string>(),
      body
    );
    return res !== null && J.num(res, 'status_code', -1) === 0;
  }

  /** 当前登录用户信息核验 */
  static async fetchCurrentUser(): Promise<DouAuthor | null> {
    if (!DouHttp.isLoggedIn()) {
      return null;
    }
    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/query/user/',
      new Map<string, string>(),
      { referer: 'https://www.douyin.com/', preferWebBridge: true }
    );
    if (res === null) {
      return null;
    }
    const userObj: Record<string, Object> | null = J.subObj(res, 'user') !== null ? J.subObj(res, 'user') : res;
    const uid: string = J.str(userObj, 'uid') !== '' ? J.str(userObj, 'uid') : J.str(res, 'user_uid');
    if (uid === '' || uid === '0') {
      return null;
    }
    return DouFeedApi.parseAuthor(userObj);
  }

  /** 作者主页资料 */
  static async fetchAuthorProfile(secUid: string): Promise<DouAuthor | null> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('sec_user_id', secUid);
    p.set('publish_video_strategy_type', '2');
    p.set('personal_center_strategy', '1');
    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/user/profile/other/',
      p,
      { referer: 'https://www.douyin.com/user/' + secUid }
    );
    if (res === null) {
      return null;
    }
    const u: Record<string, Object> | null = J.subObj(res, 'user');
    return u !== null ? DouFeedApi.parseAuthor(u) : null;
  }

  /** 作者发布作品列表 / 喜欢作品列表 */
  static async fetchAuthorPosts(
    secUid: string,
    tab: string = 'post',
    cursor: string = '0'
  ): Promise<AuthorPostsResult> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('sec_user_id', secUid);
    p.set('max_cursor', cursor !== '' ? cursor : '0');
    p.set('count', '18');
    p.set('publish_video_strategy_type', '2');
    if (tab === 'post') {
      p.set('from_user_page', '1');
      p.set('locate_query', 'false');
      p.set('need_time_list', '1');
    }
    const path: string = tab === 'like' ? '/aweme/v1/web/aweme/favorite/' : '/aweme/v1/web/aweme/post/';
    const res: Record<string, Object> | null = await DouHttp.getJson(
      path,
      p,
      { referer: 'https://www.douyin.com/user/' + secUid }
    );
    if (res === null) {
      return { items: [], cursor: '0', hasMore: false };
    }
    const arr: Object[] = J.subArr(res, 'aweme_list');
    const out: DouVideoItem[] = [];
    for (let i: number = 0; i < arr.length; i++) {
      const item: DouVideoItem | null = DouFeedApi.parseAweme(J.obj(arr[i]));
      if (item !== null && (item.playUrls.length > 0 || item.imageUrls.length > 0)) {
        out.push(item);
      }
    }
    return {
      items: out,
      cursor: J.str(res, 'max_cursor', '0'),
      hasMore: J.num(res, 'has_more', 0) === 1
    };
  }

  /** 作者合集列表 */
  static async fetchAuthorMixes(secUid: string): Promise<DouMixInfo[]> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('sec_user_id', secUid);
    p.set('req_from', 'channel_pc_web');
    p.set('cursor', '0');
    p.set('count', '20');
    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/mix/list/',
      p,
      { referer: 'https://www.douyin.com/user/' + secUid }
    );
    const out: DouMixInfo[] = [];
    if (res === null) {
      return out;
    }
    const arr: Object[] = J.subArr(res, 'mix_infos');
    for (let i: number = 0; i < arr.length; i++) {
      const m: Record<string, Object> | null = J.obj(arr[i]);
      if (m === null) {
        continue;
      }
      const stat: Record<string, Object> | null = J.subObj(m, 'statis');
      const coverUrls: string[] = J.strList(J.subObj(m, 'cover_url'), 'url_list');
      out.push({
        mixId: J.str(m, 'mix_id'),
        mixName: J.str(m, 'mix_name'),
        cover: coverUrls.length > 0 ? Format.imgUrl(coverUrls[0]) : '',
        currentEpisode: J.num(stat, 'current_episode', 0),
        totalEpisodes: J.num(stat, 'updated_to_episode', 0),
        desc: J.str(m, 'desc')
      });
    }
    return out;
  }

  /** 合集内视频列表 */
  static async fetchMixPosts(mixId: string, cursor: string = '0'): Promise<AuthorPostsResult> {
    const p: Map<string, string> = new Map<string, string>();
    p.set('mix_id', mixId);
    p.set('cursor', cursor !== '' ? cursor : '0');
    p.set('count', '20');
    const res: Record<string, Object> | null = await DouHttp.getJson(
      '/aweme/v1/web/mix/aweme/',
      p,
      { referer: 'https://www.douyin.com/' }
    );
    if (res === null) {
      return { items: [], cursor: '0', hasMore: false };
    }
    const arr: Object[] = J.subArr(res, 'aweme_list');
    const out: DouVideoItem[] = [];
    for (let i: number = 0; i < arr.length; i++) {
      const item: DouVideoItem | null = DouFeedApi.parseAweme(J.obj(arr[i]));
      if (item !== null && (item.playUrls.length > 0 || item.imageUrls.length > 0)) {
        out.push(item);
      }
    }
    return {
      items: out,
      cursor: J.str(res, 'cursor', '0'),
      hasMore: J.num(res, 'has_more', 0) === 1
    };
  }
}
