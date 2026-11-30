/**
 * DouFlow 核心强类型数据契约（严格模式，禁用 any / unknown）。
 */

export interface DouAuthor {
  uid: string;
  secUid: string;
  nickname: string;
  uniqueId: string;
  avatar: string;
  signature: string;
  followerCount: number;
  followingCount: number;
  favoritedCount: number;
  awemeCount: number;
  ipLocation: string;
  verifiedReason: string;
  isFollowed: boolean;
}

export interface DouMusic {
  id: string;
  title: string;
  author: string;
  cover: string;
  playUrl: string;
  durationSec: number;
}

export interface DouMixInfo {
  mixId: string;
  mixName: string;
  cover: string;
  currentEpisode: number;
  totalEpisodes: number;
  desc: string;
}

export interface DouBitrateTrack {
  gearName: string;
  qualityLabel: string;
  bitRate: number;
  isH265: boolean;
  width: number;
  height: number;
  urls: string[];
}

export interface DouVideoItem {
  awemeId: string;
  desc: string;
  createTime: number;
  awemeType: number;
  isPhotoSlide: boolean;
  isAd: boolean;
  isLiveCard: boolean;
  cover: string;
  dynamicCover: string;
  playUrls: string[];
  bitrates: DouBitrateTrack[];
  imageUrls: string[];
  width: number;
  height: number;
  durationMs: number;
  diggCount: number;
  commentCount: number;
  collectCount: number;
  shareCount: number;
  isDigged: boolean;
  isCollected: boolean;
  author: DouAuthor;
  music: DouMusic;
  mix: DouMixInfo;
  tags: string[];
  shareUrl: string;
  liveWebRid: string;
}

export interface DouCommentItem {
  cid: string;
  awemeId: string;
  text: string;
  createTime: number;
  diggCount: number;
  isDigged: boolean;
  replyCount: number;
  ipLabel: string;
  authorName: string;
  authorAvatar: string;
  authorSecUid: string;
  replyToName: string;
  isAuthorDigged: boolean;
  replies: DouCommentItem[];
  repliesLoaded: boolean;
  repliesLoading: boolean;
  repliesCursor: number;
  repliesHasMore: boolean;
}

export interface DouHotWordItem {
  position: number;
  word: string;
  hotValue: number;
  label: number;
  videoCount: number;
  cover: string;
  sentenceId: string;
}

export interface DouLiveRoom {
  webRid: string;
  roomId: string;
  title: string;
  ownerName: string;
  ownerAvatar: string;
  ownerSecUid: string;
  cover: string;
  viewerCount: number;
  status: number; // 2 = live
  hlsUrls: string[];
  flvUrls: string[];
}

export interface SavedAccountEntry {
  uid: string;
  secUid: string;
  nickname: string;
  avatar: string;
  cookie: string;
  savedAt: number;
}

export interface HistoryRecord {
  awemeId: string;
  desc: string;
  cover: string;
  authorName: string;
  authorSecUid: string;
  durationMs: number;
  isPhotoSlide: boolean;
  watchedAt: number;
}

export interface SavedMediaRecord {
  id: string;
  awemeId: string;
  title: string;
  authorName: string;
  cover: string;
  kind: string; // 'video' | 'image' | 'audio'
  localPath: string;
  savedAt: number;
  sizeBytes: number;
}

export interface VideoDetailRouteParam {
  items: DouVideoItem[];
  startIndex: number;
  title?: string;
  awemeId?: string;
}

export interface UserProfileRouteParam {
  secUid: string;
  nickname?: string;
  avatar?: string;
}

export interface SearchRouteParam {
  initialKeyword?: string;
}

export interface LiveRoomRouteParam {
  webRid: string;
  title?: string;
}

export interface MixRouteParam {
  mixId: string;
  mixName: string;
  authorName?: string;
}
