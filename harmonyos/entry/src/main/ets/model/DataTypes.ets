// Core data types for Kotolia

import { DownloadStatus } from '../common/Theme';



// Video item in the media library
export interface VideoItem {
  id: string;
  title: string;
  uri: string;
  kind?: string;
  durationMs: number;
  sizeBytes: number;
  width: number;
  height: number;
  thumbnailUri?: string;
  coverUri?: string;
  seriesId?: string;
  episodeNumber?: number;
  folderId?: string;
  isFavorite: boolean;
  lastPlayedPositionMs: number;
  lastPlayedTimestamp: number;
  hasSubtitles: boolean;
  subtitleVersionCount: number;
  sourceTrackCount: number;
  importTimestamp: number;
  captionPolicy?: string;
}

// Series (collection of related videos)
export interface Series {
  id: string;
  name: string;
  coverUri?: string;
  videoCount: number;
  isFavorite: boolean;
  autoPlayNext: boolean;
  createdAt: number;
}

// Folder for organizing videos
export interface Folder {
  id: string;
  name: string;
  videoCount: number;
}

// Subtitle cue (single line)
export interface SubtitleCue {
  id: string;
  startMs: number;
  endMs: number;
  text: string;
  translatedText?: string;
  speaker?: string;
  versionId: string;
  isEdited: boolean;
}

// Subtitle version
export interface SubtitleVersion {
  id: string;
  videoId: string;
  name: string;
  language: string;
  isGenerated: boolean;
  isImported: boolean;
  isManualEdit: boolean;
  cueCount: number;
  createdAt: number;
}

// Source track (embedded subtitle track)
export interface SourceTrack {
  id: string;
  videoId: string;
  language: string;
  type: 'text' | 'image';
  isDefault: boolean;
  isSelected: boolean;
}

// Model info
export interface ModelInfo {
  id: string;
  name: string;
  category: 'asr' | 'vad' | 'translation' | 'separation';
  sizeBytes: number;
  version: string;
  isInstalled: boolean;
  isActive: boolean;
  downloadProgress: number;
  description: string;
  license: string;
}

// Model pack (preset combination)
export interface ModelPack {
  id: string;
  name: string;
  description: string;
  models: string[];
  totalSizeBytes: number;
  isInstalled: boolean;
  isRecommended: boolean;
}

// Cloud translation service profile
export interface CloudProfile {
  id: string;
  name: string;
  address: string;
  modelName: string;
  apiKey: string;
  concurrentRequests: number;
  retryCount: number;
  contextLines: number;
  customPrompt: string;
  thinkingMode: boolean;
  extraParams: string;
  isEnabled: boolean;
  isPaused: boolean;
}

// Download task
export interface DownloadTask {
  id: string;
  videoId?: string;
  url: string;
  title: string;
  status: DownloadStatus;
  progress: number;
  totalBytes: number;
  downloadedBytes: number;
  speedBytesPerSec: number;
  remainingSeconds: number;
  isHls: boolean;
  segmentTotal: number;
  segmentCompleted: number;
  startedAt: number;
  completedAt?: number;
  savedToLibrary: boolean;
}

// Browser tab
export interface BrowserTab {
  id: string;
  url: string;
  title: string;
  favicon?: string;
  isLoading: boolean;
  canGoBack: boolean;
  canGoForward: boolean;
  scrollPosition: number;
  isIncognito: boolean;
  createdAt: number;
}

// Bookmark
export interface Bookmark {
  id: string;
  url: string;
  title: string;
  favicon?: string;
  folderId?: string;
  createdAt: number;
}

// Bookmark folder
export interface BookmarkFolder {
  id: string;
  name: string;
  parentId?: string;
  bookmarkCount: number;
  subFolderCount: number;
}

// Play history entry
export interface PlayHistoryEntry {
  id: string;
  videoId: string;
  videoTitle: string;
  thumbnailUri?: string;
  positionMs: number;
  durationMs: number;
  playedAt: number;
}

// Browse history entry
export interface BrowseHistoryEntry {
  id: string;
  url: string;
  title: string;
  favicon?: string;
  visitedAt: number;
}

// Web video detected on a page
export interface WebVideo {
  id: string;
  url: string;
  title: string;
  quality: string;
  format: string;
  source: string;
  isCurrent: boolean;
  canPlayDirectly: boolean;
  canDownload: boolean;
}

// Web subtitle detected on a page
export interface WebSubtitle {
  id: string;
  url: string;
  language: string;
  format: string;
  fileName: string;
  source: string;
}

// User script for web video detection
export interface UserScript {
  id: string;
  name: string;
  domain: string;
  code: string;
  isEnabled: boolean;
  isTrusted: boolean;
  createdAt: number;
}

// Remote media server (NAS) profile
export interface ServerProfile {
  id: string;
  name: string;
  address: string;
  username: string;
  token: string;
}

// Diagnostic event
export interface DiagnosticEvent {
  timestamp: number;
  severity: 'info' | 'warning' | 'error';
  eventName: string;
  duration?: number;
  outcome?: string;
  details?: string;
}

// App preferences
export interface AppPreferences {
  themeMode: string;
  appLanguage: string;
  autoGenerateSubtitles: boolean;
  translationTarget: string;
  speakerSeparation: boolean;
  subtitleMode: string;
  subtitleFontSize: number;
  subtitleBoxPosition: string;
  translationStyle: string;
  contextLines: number;
  customPrompt: string;
  onlyTranslateForeign: boolean;
  translationBackend: string;
  idleUnloadMinutes: number;
  promptCacheLimit: number;
  autoRotateFullscreen: boolean;
  screenOrientation: string;
  playbackSpeed: number;
  longPressSpeed: number;
  doubleTapSeek: boolean;
  swipeSeek: boolean;
  autoPlayNext: boolean;
  adBlockEnabled: boolean;
  inlinePlayerDefault: boolean;
  defaultSearchEngine: string;
  playHistoryEnabled: boolean;
  playHistoryDurationDays: number;
  videoFitMode: string;
  perVideoSubtitleSetting: string;
  librarySort: string;
}

// Task info (for active tasks display)
export interface TaskInfo {
  id: string;
  type: 'download' | 'generation' | 'translation';
  title: string;
  progress: number;
  status: string;
}

// Import status
export interface ImportStatus {
  videoId: string;
  status: 'importing' | 'copying' | 'completed' | 'failed';
  progress: number;
  message: string;
}

// Notification toast
export interface ToastMessage {
  id: string;
  text: string;
  type: 'info' | 'error' | 'success';
  durationMs: number;
}

// Core error
export interface CoreError {
  code: string;
  message: string;
  isUserFacing: boolean;
}

// Caption generation status
export interface CaptionStatus {
  isGenerating: boolean;
  isTranslating: boolean;
  generationProgress: number;
  translationProgress: number;
  windowReady: boolean;
  statusText: string;
}

// Film-specific subtitle settings
export interface FilmSettings {
  videoId: string;
  autoGenerate: 'inherit' | 'always_on' | 'always_off';
  translationTarget?: string;
  speakerSeparation?: boolean;
}
