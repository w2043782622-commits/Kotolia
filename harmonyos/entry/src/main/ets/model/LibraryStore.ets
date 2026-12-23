// LibraryStore - Central state management for Kotolia HarmonyOS
// Matches Android LibraryStore.kt architecture

import {
  VideoItem, Series, Folder, SubtitleCue, SubtitleVersion, SourceTrack,
  ModelInfo, ModelPack, CloudProfile, DownloadTask, BrowserTab,
  Bookmark, BookmarkFolder, PlayHistoryEntry, BrowseHistoryEntry,
  WebVideo, WebSubtitle, UserScript, ServerProfile, AppPreferences, TaskInfo,
  ImportStatus, ToastMessage, CaptionStatus, FilmSettings,
  DiagnosticEvent
} from './DataTypes';
import { MainTab, ThemeMode, AppLanguage, SubtitleMode, VideoFitMode,
  ScreenOrientation, SearchEngine, TranslationStyle, TranslationBackend,
  DownloadStatus, SettingsPage } from '../common/Theme';
import { CoreClient } from '../core/CoreClient';
import { fileIo as fs } from '@kit.CoreFileKit';
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { http } from '@kit.NetworkKit';
import { picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import { media } from '@kit.MediaKit';
import { DownloadPlayback, CoreLike, DownloadPlaybackOptions } from '../playback/DownloadPlayback';

interface CueSaveRow {
  start: number;
  end: number;
  text: string;
  translation: string;
  speaker: string;
  edited: boolean;
}

@ObservedV2
export class LibraryStore {
  // Navigation state
  @Trace currentTab: MainTab = MainTab.Library;
  @Trace isPlaybackVisible: boolean = false;
  @Trace isBrowserVisible: boolean = false;
  @Trace seriesDetailId: string = '';
  @Trace coverEditorVideoId: string = '';
  @Trace coverRevision: number = 0;
  @Trace edgePlayActive: boolean = false;
  private edgeSession: DownloadPlayback | null = null;
  private edgeSource: string = '';
  private edgeEndpoint: string = '';
  private downloadClients: Map<string, http.HttpRequest> = new Map();
  private cancelledDownloads: Set<string> = new Set();
  @Trace currentSettingsPage: string = '';
  @Trace isSettingsVisible: boolean = false;
  @Trace isSubtitlePanelVisible: boolean = false;

  // Media library
  @Trace videos: VideoItem[] = [];
  @Trace series: Series[] = [];
  @Trace folders: Folder[] = [];
  @Trace currentFolderId: string = '';
  @Trace searchQuery: string = '';
  @Trace collectionFilter: string = 'all'; // all, favorites, uncategorized, folder

  // Playback state
  @Trace currentVideoId: string = '';
  @Trace currentVideo: VideoItem | null = null;
  @Trace playbackPositionMs: number = 0;
  @Trace playbackDurationMs: number = 0;
  @Trace isPlaying: boolean = false;
  @Trace playbackSpeed: number = 1.0;
  @Trace isFullscreen: boolean = false;
  @Trace videoFitMode: VideoFitMode = VideoFitMode.Fit;
  @Trace rotateLock: boolean = false;
  @Trace isMuted: boolean = false;
  @Trace subtitleMode: SubtitleMode = SubtitleMode.Bilingual;
  @Trace subtitleFontSize: number = 16;
  @Trace subtitleBoxPosition: string = 'bottom';

  // Subtitle state
  @Trace subtitleCues: SubtitleCue[] = [];
  @Trace currentSubtitleVersionId: string = '';
  @Trace subtitleVersions: SubtitleVersion[] = [];
  @Trace subtitleTranslations: SubtitleVersion[] = [];
  @Trace currentTranslationId: string = '';
  @Trace subtitleOffsetMs: number = 0;
  @Trace subtitleCaptionRanges: number = 0;
  @Trace subtitlePlaybackAction: string = 'none';
  @Trace subtitleNeedsTranslation: boolean = false;
  @Trace sourceTracks: SourceTrack[] = [];
  @Trace currentCueIndex: number = -1;
  @Trace captionStatus: CaptionStatus = {
    isGenerating: false,
    isTranslating: false,
    generationProgress: 0,
    translationProgress: 0,
    windowReady: false,
    statusText: ''
  };
  @Trace subtitleSearchQuery: string = '';

  // Model state
  @Trace models: ModelInfo[] = [];
  @Trace downloadingModelId: string = '';
  @Trace downloadPercent: number = 0;
  @Trace modelPacks: ModelPack[] = [];
  @Trace activeAsrModelId: string = '';
  @Trace activeVadModelId: string = '';
  @Trace activeTranslationModelId: string = '';
  @Trace activeSeparationModelId: string = '';
  @Trace translationBackend: TranslationBackend = TranslationBackend.Auto;

  // Cloud translation
  @Trace cloudProfiles: CloudProfile[] = [];
  @Trace serverProfiles: ServerProfile[] = [];
  @Trace isCloudEnabled: boolean = false;
  @Trace isCloudPaused: boolean = false;

  // Downloads
  @Trace downloadTasks: DownloadTask[] = [];

  // Browser
  @Trace browserTabs: BrowserTab[] = [];
  @Trace currentBrowserTabId: string = '';
  @Trace browserUrl: string = '';
  @Trace isBrowserLoading: boolean = false;
  @Trace browserCanGoBack: boolean = false;
  @Trace browserCanGoForward: boolean = false;
  @Trace isBrowserCompact: boolean = false;
  @Trace webVideos: WebVideo[] = [];
  @Trace webSubtitles: WebSubtitle[] = [];
  @Trace isInlinePlayerActive: boolean = false;
  @Trace bookmarks: Bookmark[] = [];
  @Trace bookmarkFolders: BookmarkFolder[] = [];
  @Trace playHistory: PlayHistoryEntry[] = [];
  @Trace browseHistory: BrowseHistoryEntry[] = [];
  @Trace userScripts: UserScript[] = [];
  @Trace adBlockEnabled: boolean = true;

  // Preferences
  @Trace currentLanguage: string = 'en';
  @Trace preferences: AppPreferences = {
    themeMode: ThemeMode.System,
    appLanguage: AppLanguage.English,
    autoGenerateSubtitles: true,
    translationTarget: 'zh',
    speakerSeparation: false,
    subtitleMode: SubtitleMode.Bilingual,
    subtitleFontSize: 16,
    subtitleBoxPosition: 'bottom',
    translationStyle: TranslationStyle.Natural,
    contextLines: 3,
    customPrompt: '',
    onlyTranslateForeign: true,
    translationBackend: TranslationBackend.Auto,
    idleUnloadMinutes: 10,
    promptCacheLimit: 5,
    autoRotateFullscreen: true,
    screenOrientation: ScreenOrientation.Auto,
    playbackSpeed: 1.0,
    longPressSpeed: 2.0,
    doubleTapSeek: true,
    swipeSeek: true,
    autoPlayNext: true,
    adBlockEnabled: true,
    inlinePlayerDefault: false,
    defaultSearchEngine: SearchEngine.Bing,
    playHistoryEnabled: true,
    playHistoryDurationDays: 30,
    videoFitMode: VideoFitMode.Fit,
    perVideoSubtitleSetting: 'inherit',
    librarySort: 'added'
  };

  // UI state
  @Trace toasts: ToastMessage[] = [];
  @Trace importStatus: ImportStatus | null = null;
  @Trace activeTasks: TaskInfo[] = [];
  @Trace isImporting: boolean = false;
  @Trace isWideScreen: boolean = false;
  @Trace isFoldableDualPanel: boolean = false;
  @Trace diagnosticEvents: DiagnosticEvent[] = [];
  @Trace filmSettings: FilmSettings[] = [];

  // Core client
  private coreClient: CoreClient = CoreClient.getInstance();
  private prefs: preferences.Preferences | null = null;
  private appContext: common.Context | null = null;
  private captionPollTimer: number = -1;
  private captionPollTicks: number = 0;

  initPreferences(context: common.Context): void {
    this.appContext = context;
    preferences.getPreferences(context, 'kotolia_settings')
      .then((store: preferences.Preferences) => {
        this.prefs = store;
        const stored = store.getSync('preferences', '');
        const raw = typeof stored === 'string' ? stored : '';
        if (raw !== '') {
          try {
            this.applyPreferences(JSON.parse(raw) as Record<string, Object>);
          } catch (e) { /* ignore corrupt preferences */ }
        }
        this.applyHistoryPolicy();
        const storedAsr = this.storedString('activeAsrModelId', '');
        const storedVad = this.storedString('activeVadModelId', '');
        const storedTranslation = this.storedString('activeTranslationModelId', '');
        const storedSeparation = this.storedString('activeSeparationModelId', '');
        if (storedAsr !== '') this.activeAsrModelId = storedAsr;
        if (storedVad !== '') this.activeVadModelId = storedVad;
        if (storedTranslation !== '') this.activeTranslationModelId = storedTranslation;
        if (storedSeparation !== '') this.activeSeparationModelId = storedSeparation;
        this.applyActiveModels();
        const scriptsRaw = this.storedString('userScripts', '');
        if (scriptsRaw !== '') {
          try {
            const list = JSON.parse(scriptsRaw) as Record<string, Object>[];
            this.userScripts = list.map((item: Record<string, Object>) => {
              const script: UserScript = {
                id: String(item['id'] ?? ''),
                name: String(item['name'] ?? ''),
                domain: String(item['domain'] ?? ''),
                code: String(item['code'] ?? ''),
                isEnabled: Boolean(item['isEnabled'] ?? false),
                isTrusted: Boolean(item['isTrusted'] ?? false),
                createdAt: Number(item['createdAt'] ?? 0)
              };
              return script;
            });
          } catch (e) { /* ignore corrupt scripts */ }
        }
        this.loadServerProfiles();
        this.loadCloudProfiles();
        this.releaseTranslationModel();
      })
      .catch(() => { /* preferences unavailable */ });
  }

  private storedString(key: string, fallback: string): string {
    if (!this.prefs) return fallback;
    try {
      const value = this.prefs.getSync(key, fallback);
      return typeof value === 'string' ? value : fallback;
    } catch (e) {
      return fallback;
    }
  }

  private storedBoolean(key: string, fallback: boolean): boolean {
    if (!this.prefs) return fallback;
    try {
      const value = this.prefs.getSync(key, fallback);
      return typeof value === 'boolean' ? value : fallback;
    } catch (e) {
      return fallback;
    }
  }

  private applyActiveModels(): void {
    for (let i = 0; i < this.models.length; i++) {
      const m = this.models[i];
      if (m.category === 'asr') m.isActive = m.id === this.activeAsrModelId;
      else if (m.category === 'vad') m.isActive = m.id === this.activeVadModelId;
      else if (m.category === 'translation') m.isActive = m.id === this.activeTranslationModelId;
      else if (m.category === 'separation') m.isActive = m.id === this.activeSeparationModelId;
    }
  }

  persistUserScripts(): void {
    if (!this.prefs) return;
    try {
      this.prefs.putSync('userScripts', JSON.stringify(this.userScripts));
      this.prefs.flush();
    } catch (e) { /* ignore persistence failure */ }
  }

  // ===== Remote media servers =====

  loadServerProfiles(): void {
    const raw = this.storedString('serverProfiles', '');
    if (raw === '') {
      this.serverProfiles = [];
      return;
    }
    try {
      const list = JSON.parse(raw) as Record<string, Object>[];
      this.serverProfiles = list.map((item: Record<string, Object>) => {
        const profile: ServerProfile = {
          id: String(item['id'] ?? ''),
          name: String(item['name'] ?? ''),
          address: String(item['address'] ?? ''),
          username: String(item['username'] ?? ''),
          token: String(item['token'] ?? '')
        };
        return profile;
      });
    } catch (e) {
      this.serverProfiles = [];
    }
  }

  private persistServerProfiles(): void {
    if (!this.prefs) return;
    try {
      this.prefs.putSync('serverProfiles', JSON.stringify(this.serverProfiles));
      this.prefs.flush();
    } catch (e) { /* ignore persistence failure */ }
  }

  addServerProfile(name: string, address: string, username: string, token: string): string {
    if (name.trim() === '' || address.trim() === '') {
      this.showToast('Name and address are required', 'error');
      return '';
    }
    const profile: ServerProfile = {
      id: 'server:' + Date.now().toString(),
      name: name.trim(),
      address: address.trim(),
      username: username.trim(),
      token: token
    };
    this.serverProfiles = this.serverProfiles.concat([profile]);
    this.persistServerProfiles();
    this.showToast('Media server saved', 'success');
    return profile.id;
  }

  updateServerProfile(id: string, name: string, address: string, username: string, token: string): void {
    if (name.trim() === '' || address.trim() === '') {
      this.showToast('Name and address are required', 'error');
      return;
    }
    this.serverProfiles = this.serverProfiles.map((profile: ServerProfile) => {
      if (profile.id !== id) return profile;
      const updated: ServerProfile = {
        id: profile.id,
        name: name.trim(),
        address: address.trim(),
        username: username.trim(),
        token: token
      };
      return updated;
    });
    this.persistServerProfiles();
    this.showToast('Media server updated', 'success');
  }

  removeServerProfile(id: string): void {
    this.serverProfiles = this.serverProfiles.filter((profile: ServerProfile) => profile.id !== id);
    this.persistServerProfiles();
    this.showToast('Media server removed', 'info');
  }

  browseServer(profile: ServerProfile): void {
    let url = profile.address.trim();
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://' + url;
    }
    this.showBrowser(url);
  }

  private validUserScript(name: string, domain: string, code: string): boolean {
    return name.trim() !== '' && domain.trim() !== '' && code.trim() !== '';
  }

  addUserScript(name: string, domain: string, code: string, isTrusted: boolean): string {
    if (!this.validUserScript(name, domain, code)) {
      this.showToast('Name, domain and code are required', 'error');
      return '';
    }
    const now = Date.now();
    let id = 'script:' + now.toString();
    let suffix = 1;
    let exists = true;
    while (exists) {
      exists = false;
      for (let i = 0; i < this.userScripts.length; i++) {
        if (this.userScripts[i].id === id) {
          exists = true;
          break;
        }
      }
      if (exists) {
        id = 'script:' + now.toString() + ':' + suffix.toString();
        suffix++;
      }
    }
    const script: UserScript = {
      id: id,
      name: name.trim(),
      domain: domain.trim(),
      code: code,
      isEnabled: false,
      isTrusted: isTrusted,
      createdAt: now
    };
    this.userScripts = this.userScripts.concat([script]);
    this.persistUserScripts();
    return id;
  }

  updateUserScript(id: string, name: string, domain: string, code: string, isTrusted: boolean): void {
    if (!this.validUserScript(name, domain, code)) {
      this.showToast('Name, domain and code are required', 'error');
      return;
    }
    let found = false;
    this.userScripts = this.userScripts.map((script: UserScript) => {
      if (script.id !== id) return script;
      found = true;
      const updated: UserScript = {
        id: script.id,
        name: name.trim(),
        domain: domain.trim(),
        code: code,
        isEnabled: script.isEnabled,
        isTrusted: isTrusted,
        createdAt: script.createdAt
      };
      return updated;
    });
    if (found) this.persistUserScripts();
  }

  removeUserScript(id: string): void {
    const next = this.userScripts.filter((script: UserScript) => script.id !== id);
    if (next.length === this.userScripts.length) return;
    this.userScripts = next;
    this.persistUserScripts();
  }

  setUserScriptEnabled(id: string, enabled: boolean): void {
    this.userScripts = this.userScripts.map((script: UserScript) => {
      if (script.id !== id) return script;
      const updated: UserScript = {
        id: script.id,
        name: script.name,
        domain: script.domain,
        code: script.code,
        isEnabled: enabled,
        isTrusted: script.isTrusted,
        createdAt: script.createdAt
      };
      return updated;
    });
    this.persistUserScripts();
  }

  toggleUserScriptTrust(id: string): void {
    this.userScripts = this.userScripts.map((script: UserScript) => {
      if (script.id !== id) return script;
      const updated: UserScript = {
        id: script.id,
        name: script.name,
        domain: script.domain,
        code: script.code,
        isEnabled: script.isEnabled,
        isTrusted: !script.isTrusted,
        createdAt: script.createdAt
      };
      return updated;
    });
    this.persistUserScripts();
  }

  private persistActiveModels(): void {
    if (!this.prefs) return;
    try {
      this.prefs.putSync('activeAsrModelId', this.activeAsrModelId);
      this.prefs.putSync('activeVadModelId', this.activeVadModelId);
      this.prefs.putSync('activeTranslationModelId', this.activeTranslationModelId);
      this.prefs.putSync('activeSeparationModelId', this.activeSeparationModelId);
      this.prefs.flush();
    } catch (e) { /* ignore persistence failure */ }
  }

  private prefString(p: Record<string, Object>, key: string, fallback: string): string {
    const value = p[key];
    return typeof value === 'string' ? value : fallback;
  }

  private prefNumber(p: Record<string, Object>, key: string, fallback: number): number {
    const value = p[key];
    return typeof value === 'number' ? value : fallback;
  }

  private prefBoolean(p: Record<string, Object>, key: string, fallback: boolean): boolean {
    const value = p[key];
    return typeof value === 'boolean' ? value : fallback;
  }

  private applyPreferences(p: Record<string, Object>): void {
    this.preferences.themeMode = this.prefString(p, 'themeMode', this.preferences.themeMode);
    this.preferences.appLanguage = this.prefString(p, 'appLanguage', this.preferences.appLanguage);
    this.currentLanguage = this.preferences.appLanguage;
    this.preferences.autoGenerateSubtitles = this.prefBoolean(p, 'autoGenerateSubtitles', this.preferences.autoGenerateSubtitles);
    this.preferences.translationTarget = this.prefString(p, 'translationTarget', this.preferences.translationTarget);
    this.preferences.speakerSeparation = this.prefBoolean(p, 'speakerSeparation', this.preferences.speakerSeparation);
    this.preferences.subtitleMode = this.prefString(p, 'subtitleMode', this.preferences.subtitleMode);
    this.preferences.subtitleFontSize = this.prefNumber(p, 'subtitleFontSize', this.preferences.subtitleFontSize);
    this.preferences.subtitleBoxPosition = this.prefString(p, 'subtitleBoxPosition', this.preferences.subtitleBoxPosition);
    this.preferences.translationStyle = this.prefString(p, 'translationStyle', this.preferences.translationStyle);
    this.preferences.contextLines = this.prefNumber(p, 'contextLines', this.preferences.contextLines);
    this.preferences.customPrompt = this.prefString(p, 'customPrompt', this.preferences.customPrompt);
    this.preferences.onlyTranslateForeign = this.prefBoolean(p, 'onlyTranslateForeign', this.preferences.onlyTranslateForeign);
    this.preferences.translationBackend = this.prefString(p, 'translationBackend', this.preferences.translationBackend);
    this.preferences.idleUnloadMinutes = this.prefNumber(p, 'idleUnloadMinutes', this.preferences.idleUnloadMinutes);
    this.preferences.promptCacheLimit = this.prefNumber(p, 'promptCacheLimit', this.preferences.promptCacheLimit);
    this.preferences.autoRotateFullscreen = this.prefBoolean(p, 'autoRotateFullscreen', this.preferences.autoRotateFullscreen);
    this.preferences.screenOrientation = this.prefString(p, 'screenOrientation', this.preferences.screenOrientation);
    this.preferences.playbackSpeed = this.prefNumber(p, 'playbackSpeed', this.preferences.playbackSpeed);
    this.preferences.longPressSpeed = this.prefNumber(p, 'longPressSpeed', this.preferences.longPressSpeed);
    this.preferences.doubleTapSeek = this.prefBoolean(p, 'doubleTapSeek', this.preferences.doubleTapSeek);
    this.preferences.swipeSeek = this.prefBoolean(p, 'swipeSeek', this.preferences.swipeSeek);
    this.preferences.autoPlayNext = this.prefBoolean(p, 'autoPlayNext', this.preferences.autoPlayNext);
    this.preferences.adBlockEnabled = this.prefBoolean(p, 'adBlockEnabled', this.preferences.adBlockEnabled);
    this.preferences.inlinePlayerDefault = this.prefBoolean(p, 'inlinePlayerDefault', this.preferences.inlinePlayerDefault);
    this.preferences.defaultSearchEngine = this.prefString(p, 'defaultSearchEngine', this.preferences.defaultSearchEngine);
    this.preferences.playHistoryEnabled = this.prefBoolean(p, 'playHistoryEnabled', this.preferences.playHistoryEnabled);
    this.preferences.playHistoryDurationDays = this.prefNumber(p, 'playHistoryDurationDays', this.preferences.playHistoryDurationDays);
    this.preferences.videoFitMode = this.prefString(p, 'videoFitMode', this.preferences.videoFitMode);
    this.preferences.perVideoSubtitleSetting = this.prefString(p, 'perVideoSubtitleSetting', this.preferences.perVideoSubtitleSetting);
    this.preferences.librarySort = this.prefString(p, 'librarySort', this.preferences.librarySort);
  }

  private persistPreferences(): void {
    if (!this.prefs) return;
    try {
      this.prefs.putSync('preferences', JSON.stringify(this.preferences));
      this.prefs.flush();
    } catch (e) { /* ignore persistence failure */ }
  }

  // ===== Navigation =====

  setTab(tab: MainTab): void {
    this.currentTab = tab;
  }

  showPlayback(videoId: string): void {
    this.currentVideoId = videoId;
    this.currentVideo = this.videos.find(v => v.id === videoId) || null;
    const duration = this.currentVideo !== null ? this.currentVideo.durationMs : 0;
    let resume = this.currentVideo !== null ? this.currentVideo.lastPlayedPositionMs : 0;
    if (!Number.isFinite(resume) || resume < 0) resume = 0;
    if (duration > 0 && resume > duration - 1000) resume = 0;
    this.playbackPositionMs = resume;
    this.playbackDurationMs = duration;
    this.updateCurrentCueIndex();
    this.isPlaybackVisible = true;
  }

  hidePlayback(): void {
    this.savePlaybackPosition();
    this.isPlaybackVisible = false;
    this.isPlaying = false;
    this.isFullscreen = false;
  }

  savePlaybackPosition(): void {
    if (this.currentVideoId === '' || this.currentVideo === null) return;
    const position = Math.max(0, this.playbackPositionMs);
    const video = this.videos.find(v => v.id === this.currentVideoId);
    if (video !== undefined) video.lastPlayedPositionMs = position;
    if (this.currentVideo !== null) this.currentVideo.lastPlayedPositionMs = position;
    try {
      this.coreClient.call(this.coreClient.buildRequest('position', {
        'id': this.currentVideoId,
        'position': position,
        'duration': this.playbackDurationMs
      }));
    } catch (e) { /* ignore */ }
  }

  showSeriesDetail(seriesId: string): void {
    if (seriesId === '') return;
    this.seriesDetailId = seriesId;
  }

  hideSeriesDetail(): void {
    this.seriesDetailId = '';
  }

  showCoverEditor(videoId: string): void {
    if (videoId === '') return;
    this.coverEditorVideoId = videoId;
  }

  hideCoverEditor(): void {
    this.coverEditorVideoId = '';
  }

  showBrowser(url?: string): void {
    if (url) this.browserUrl = url;
    this.isBrowserVisible = true;
  }

  hideBrowser(): void {
    this.isBrowserVisible = false;
  }

  updateWebVideos(videos: WebVideo[]): void {
    this.webVideos = videos;
  }

  updateWebSubtitles(subtitles: WebSubtitle[]): void {
    this.webSubtitles = subtitles;
  }

  importWebSubtitle(url: string, language: string): void {
    if (this.currentVideoId === '') {
      this.showToast('Play the web video first', 'info');
      return;
    }
    const client = http.createHttp();
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.STRING
    };
    client.request(url, options).then((response: http.HttpResponse) => {
      const content = String(response.result ?? '');
      if (content === '') {
        this.showToast('Subtitle download failed', 'error');
        return;
      }
      const result = this.coreClient.call(this.coreClient.buildRequest('import', {
        'id': this.currentVideoId,
        'content': content,
        'language': language,
        'target': this.preferences.translationTarget
      }));
      const parsed = this.coreClient.parseResponse(result);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        this.showToast(err ? err.message : 'Subtitle import failed', 'error');
        return;
      }
      this.loadSubtitles(this.currentVideoId);
      this.showToast('Subtitle imported', 'success');
    }).catch(() => {
      this.showToast('Subtitle download failed', 'error');
    }).finally(() => {
      client.destroy();
    });
  }

  playWebVideo(url: string, title: string): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('add', {
        'url': url,
        'title': title,
        'playOnly': true
      }));
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        this.showToast(err ? err.message : 'Unable to play video', 'error');
        return;
      }
      const id = String(parsed['id'] ?? '');
      this.loadLibrary();
      if (id !== '') {
        this.startPlayback(id);
        this.hideBrowser();
      }
    } catch (e) {
      this.showToast('Unable to play video', 'error');
    }
  }

  showSettings(page: string = ''): void {
    this.currentSettingsPage = page;
    this.isSettingsVisible = true;
  }

  hideSettings(): void {
    this.isSettingsVisible = false;
    this.currentSettingsPage = '';
  }

  toggleSubtitlePanel(): void {
    this.isSubtitlePanelVisible = !this.isSubtitlePanelVisible;
  }

  // ===== Toast =====

  showToast(text: string, type: string = 'info'): void {
    const toast: ToastMessage = {
      id: Date.now().toString(),
      text: text,
      type: type as 'info' | 'error' | 'success',
      durationMs: 3000
    };
    this.toasts.push(toast);
    // Auto-remove after duration (simplified - in production use timer)
    setTimeout(() => {
      this.toasts = this.toasts.filter(t => t.id !== toast.id);
    }, toast.durationMs);
  }

  dismissToast(id: string): void {
    this.toasts = this.toasts.filter(t => t.id !== id);
  }

  // ===== Media Library =====

  loadLibrary(): void {
    try {
      const request = this.coreClient.buildRequest('state', { 'preferCN': false });
      const response = this.coreClient.call(request);
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        if (err) this.showToast(err.message, 'error');
        return;
      }
      const media = this.toRecords(parsed['media']);
      const streams = this.toRecords(parsed['streams']);
      this.videos = media.concat(streams)
        .map((v: Record<string, Object>) => this.parseVideoItem(v));
      const seriesList = this.toRecords(parsed['series']);
      this.series = seriesList.map((s: Record<string, Object>) => this.parseSeries(s));
      const folderList = this.toRecords(parsed['folders']);
      this.folders = folderList.map((f: Record<string, Object>) => this.parseFolder(f));
      const modelList = this.toRecords(parsed['models']);
      this.models = modelList.map((m: Record<string, Object>) => this.parseModelInfo(m));
      const defaults = parsed['defaults'];
      if (defaults !== undefined && defaults !== null) {
        const d = defaults as Record<string, Object>;
        if (this.activeAsrModelId === '') this.activeAsrModelId = String(d['offlineAsrId'] ?? '');
        if (this.activeVadModelId === '') this.activeVadModelId = String(d['defaultVadId'] ?? '');
        if (this.activeTranslationModelId === '') this.activeTranslationModelId = String(d['offlineTranslationId'] ?? '');
        if (this.activeSeparationModelId === '') this.activeSeparationModelId = String(d['separationId'] ?? '');
      }
      this.applyActiveModels();
      let modelSummary = '';
      for (let i = 0; i < this.models.length; i++) {
        const mi = this.models[i];
        modelSummary += (i > 0 ? ',' : '') + mi.id + (mi.isInstalled ? ':ready' : ':missing');
      }
      console.info('[Kotolia] models ' + modelSummary +
        ' asr=' + this.activeAsrModelId + ' vad=' + this.activeVadModelId +
        ' tr=' + this.activeTranslationModelId);
      const packList = this.toRecords(parsed['modelPacks']);
      this.modelPacks = packList.map((p: Record<string, Object>) => this.parseModelPack(p));
      const bookmarkList = this.toRecords(parsed['bookmarks']);
      this.bookmarks = bookmarkList.map((b: Record<string, Object>) => this.parseBookmark(b));
      const folderTree = this.toRecords(parsed['bookmarkFolders']);
      this.bookmarkFolders = folderTree.map((b: Record<string, Object>) => this.parseBookmarkFolder(b));
      const historyList = this.toRecords(parsed['history']);
      this.browseHistory = historyList.map((h: Record<string, Object>) => this.parseBrowseHistory(h));
      const taskList = this.toRecords(parsed['tasks']);
      this.downloadTasks = taskList.map((t: Record<string, Object>) => this.parseDownloadTask(t));
      this.activeTasks = this.buildActiveTasks(this.downloadTasks);
      this.playHistory = this.buildPlayHistory(this.videos);
      console.info('[Kotolia] state media=' + this.videos.length +
        ' models=' + this.models.length + ' tasks=' + this.downloadTasks.length);
    } catch (e) {
      this.videos = [];
      this.series = [];
      this.folders = [];
    }
  }

  private toRecords(value: Object | undefined): Record<string, Object>[] {
    if (value === undefined || value === null) return [];
    const list = value as Record<string, Object>[];
    return Array.isArray(list) ? list : [];
  }

  private buildActiveTasks(tasks: DownloadTask[]): TaskInfo[] {
    const result: TaskInfo[] = [];
    for (let i = 0; i < tasks.length; i++) {
      const t = tasks[i];
      if (t.status === DownloadStatus.Active || t.status === DownloadStatus.Paused) {
        result.push({
          id: t.id, type: 'download', title: t.title,
          progress: t.progress, status: t.status
        });
      }
    }
    return result;
  }

  private buildPlayHistory(videos: VideoItem[]): PlayHistoryEntry[] {
    const result: PlayHistoryEntry[] = [];
    for (let i = 0; i < videos.length; i++) {
      const v = videos[i];
      if (v.lastPlayedTimestamp > 0) {
        result.push({
          id: v.id, videoId: v.id, videoTitle: v.title,
          positionMs: v.lastPlayedPositionMs, durationMs: v.durationMs,
          playedAt: v.lastPlayedTimestamp
        });
      }
    }
    return result.sort((a: PlayHistoryEntry, b: PlayHistoryEntry) => b.playedAt - a.playedAt);
  }

  importVideo(uri: string): void {
    this.isImporting = true;
    this.importStatus = {
      videoId: '',
      status: 'importing',
      progress: 0,
      message: 'Importing video...'
    };
    try {
      const support = this.coreClient.getAppSupportDir();
      const importsDir = support + '/imports';
      try {
        if (!fs.accessSync(importsDir)) fs.mkdirSync(importsDir);
      } catch (e) { /* already exists */ }
      const rawName = uri.substring(uri.lastIndexOf('/') + 1);
      const dot = rawName.lastIndexOf('.');
      const ext = dot >= 0 ? rawName.substring(dot) : '.mp4';
      const fileName = 'import-' + Date.now().toString() + ext;
      const relative = 'imports/' + fileName;
      const destination = support + '/' + relative;
      const source = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      try {
        fs.copyFileSync(source.fd, destination);
      } finally {
        fs.closeSync(source);
      }
      const request = this.coreClient.buildRequest('add', {
        'path': relative,
        'title': rawName !== '' ? rawName : fileName
      });
      const response = this.coreClient.call(request);
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        this.importStatus = {
          videoId: '', status: 'failed', progress: 0,
          message: err ? err.message : 'Import failed'
        };
        this.showToast('Import failed', 'error');
      } else {
        this.importStatus = {
          videoId: String(parsed['id'] ?? ''),
          status: 'completed', progress: 100,
          message: 'Import successful'
        };
        this.loadLibrary();
        this.showToast('Video imported', 'success');
      }
    } catch (e) {
      this.importStatus = {
        videoId: '', status: 'failed', progress: 0,
        message: 'Import failed'
      };
      this.showToast('Import failed', 'error');
    }
    this.isImporting = false;
  }

  resolveMediaUri(uri: string): string {
    if (uri.startsWith('http://') || uri.startsWith('https://') ||
        uri.startsWith('file://') || uri.startsWith('data:')) {
      return uri;
    }
    return 'file://' + this.coreClient.getAppSupportDir() + '/' + uri;
  }

  removeVideo(videoId: string): void {
    try {
      const request = this.coreClient.buildRequest('delete', { 'id': videoId });
      this.coreClient.call(request);
      this.loadLibrary();
      this.showToast('Video removed', 'info');
    } catch (e) {
      this.showToast('Failed to remove video', 'error');
    }
  }

  setLibrarySort(value: string): void {
    this.preferences.librarySort = value;
    this.persistPreferences();
  }

  toggleFavorite(videoId: string): void {
    try {
      const request = this.coreClient.buildRequest('favorite', { 'id': videoId });
      this.coreClient.call(request);
      this.loadLibrary();
    } catch (e) {
      this.showToast('Failed to update favorite', 'error');
    }
  }

  // ===== Playback =====

  startPlayback(videoId: string): void {
    this.recordPlayback(videoId);
    this.showPlayback(videoId);
    this.isPlaying = true;
    this.loadSubtitles(videoId);
    this.maybeAutoGenerate(videoId);
  }

  private recordPlayback(videoId: string): void {
    if (videoId === '' || !this.preferences.playHistoryEnabled) return;
    try {
      this.coreClient.call(this.coreClient.buildRequest('played', { 'id': videoId }));
      this.loadLibrary();
    } catch (e) { /* keep playback working without history */ }
  }

  private maybeAutoGenerate(videoId: string): void {
    if (this.subtitleCues.length > 0) return;
    if (this.captionStatus.isGenerating || this.captionStatus.isTranslating) return;
    let policy = 'inherit';
    if (this.currentVideo !== null) policy = this.currentVideo.captionPolicy ?? 'inherit';
    else {
      const found = this.videos.filter((video: VideoItem) => video.id === videoId);
      if (found.length > 0) policy = found[0].captionPolicy ?? 'inherit';
    }
    const enabled = policy === 'on' ||
      (policy === 'inherit' && this.preferences.autoGenerateSubtitles);
    if (!enabled) return;
    this.generateSubtitles(videoId, 'auto', this.preferences.speakerSeparation);
  }

  getEpisodes(): VideoItem[] {
    const video = this.currentVideo;
    if (!video || !video.seriesId) return [];
    return this.videos
      .filter((item: VideoItem) => item.seriesId === video.seriesId)
      .slice()
      .sort((a: VideoItem, b: VideoItem) =>
        (a.episodeNumber ?? 0) - (b.episodeNumber ?? 0));
  }

  autoPlayNext(): boolean {
    const video = this.currentVideo;
    if (!video) return false;
    const current = video.episodeNumber ?? 0;
    const next = this.getEpisodes().find((item: VideoItem) =>
      (item.episodeNumber ?? 0) > current);
    if (!next) return false;
    this.startPlayback(next.id);
    return true;
  }

  renameMedia(videoId: string, name: string): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('renameMedia', {
        'id': videoId, 'name': name
      }));
      if (this.coreClient.hasError(this.coreClient.parseResponse(response))) {
        this.showToast('Failed to rename video', 'error');
        return;
      }
      this.loadLibrary();
      this.showToast('Renamed', 'success');
    } catch (e) {
      this.showToast('Failed to rename video', 'error');
    }
  }

  deleteMedia(videoId: string): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('delete', { 'id': videoId }));
      if (this.coreClient.hasError(this.coreClient.parseResponse(response))) {
        this.showToast('Failed to remove video', 'error');
        return;
      }
      if (this.currentVideoId === videoId) this.hidePlayback();
      this.loadLibrary();
      this.showToast('Video removed', 'info');
    } catch (e) {
      this.showToast('Failed to remove video', 'error');
    }
  }

  moveMedia(videoId: string, folderId: string): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('moveMedia', {
        'id': videoId, 'folder': folderId
      }));
      this.loadLibrary();
      this.showToast('Moved', 'success');
    } catch (e) {
      this.showToast('Failed to move video', 'error');
    }
  }

  detachFromSeries(videoId: string): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('seriesDetach', { 'id': videoId }));
      this.loadLibrary();
      this.showToast('Removed from series', 'info');
    } catch (e) {
      this.showToast('Failed to detach episode', 'error');
    }
  }

  private applyForEach(ids: string[], op: string,
    paramsFor: (id: string) => Record<string, Object>): boolean {
    let failed = 0;
    for (let i = 0; i < ids.length; i++) {
      try {
        const response = this.coreClient.call(
          this.coreClient.buildRequest(op, paramsFor(ids[i])));
        if (this.coreClient.hasError(this.coreClient.parseResponse(response))) failed++;
      } catch (e) {
        failed++;
      }
    }
    return failed === 0;
  }

  deleteMediaBatch(ids: string[]): void {
    const ok = this.applyForEach(ids, 'delete', (id: string) => {
      const params: Record<string, Object> = { 'id': id };
      return params;
    });
    if (this.currentVideoId !== '' && ids.indexOf(this.currentVideoId) >= 0) this.hidePlayback();
    this.loadLibrary();
    this.showToast(ok ? 'Videos removed' : 'Some videos could not be removed',
      ok ? 'info' : 'error');
  }

  moveMediaBatch(ids: string[], folderId: string): void {
    const ok = this.applyForEach(ids, 'moveMedia', (id: string) => {
      const params: Record<string, Object> = { 'id': id, 'folder': folderId };
      return params;
    });
    this.loadLibrary();
    this.showToast(ok ? 'Moved' : 'Some videos could not be moved', ok ? 'success' : 'error');
  }

  favoriteBatch(ids: string[]): void {
    const ok = this.applyForEach(ids, 'favorite', (id: string) => {
      const params: Record<string, Object> = { 'id': id };
      return params;
    });
    this.loadLibrary();
    if (!ok) this.showToast('Some favorites could not be updated', 'error');
  }

  detachFromSeriesBatch(ids: string[]): void {
    const ok = this.applyForEach(ids, 'seriesDetach', (id: string) => {
      const params: Record<string, Object> = { 'id': id };
      return params;
    });
    this.loadLibrary();
    this.showToast(ok ? 'Removed from series' : 'Some episodes could not be detached',
      ok ? 'info' : 'error');
  }

  updatePlaybackPosition(positionMs: number): void {
    this.playbackPositionMs = positionMs;
    this.updateCurrentCueIndex();
    if (this.currentVideo !== null) this.currentVideo.lastPlayedPositionMs = positionMs;
  }

  updatePlaybackDuration(durationMs: number): void {
    this.playbackDurationMs = durationMs;
  }

  setPlaying(playing: boolean): void {
    if (this.isPlaying && !playing) {
      this.savePlaybackPosition();
    }
    this.isPlaying = playing;
  }

  setPlaybackSpeed(speed: number): void {
    this.playbackSpeed = speed;
  }

  toggleFullscreen(): void {
    this.isFullscreen = !this.isFullscreen;
  }

  setVideoFitMode(mode: VideoFitMode): void {
    this.videoFitMode = mode;
  }

  toggleMute(): void {
    this.isMuted = !this.isMuted;
  }

  setSubtitleMode(mode: SubtitleMode): void {
    this.subtitleMode = mode;
  }

  setSubtitleFontSize(size: number): void {
    this.subtitleFontSize = size;
  }

  // ===== Subtitles =====

  loadSubtitles(videoId: string, run: string = '', translation: string = ''): void {
    try {
      const params: Record<string, Object> = {
        'id': videoId,
        'run': run,
        'target': this.preferences.translationTarget
      };
      if (translation !== '') {
        params['translation'] = translation;
      }
      const request = this.coreClient.buildRequest('studio', params);
      const response = this.coreClient.call(request);
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        this.subtitleCues = [];
        this.subtitleVersions = [];
        this.sourceTracks = [];
        return;
      }
      const selectedRun = String(parsed['run'] ?? '');
      this.currentSubtitleVersionId = selectedRun;
      this.currentTranslationId = String(parsed['translation'] ?? '');
      this.subtitleOffsetMs = Number(parsed['offset'] ?? 0);
      this.subtitlePlaybackAction = String(parsed['playbackAction'] ?? 'none');
      this.subtitleNeedsTranslation = Boolean(parsed['needsTranslation'] ?? false);
      const ranges = parsed['captionRanges'];
      this.subtitleCaptionRanges = Array.isArray(ranges) ?
        (ranges as Record<string, Object>[]).length : 0;
      const runs = this.toRecords(parsed['runs']);
      this.subtitleVersions = runs.map((r: Record<string, Object>) => {
        const version: SubtitleVersion = {
          id: String(r['id'] ?? ''),
          videoId: videoId,
          name: String(r['name'] ?? ''),
          language: '',
          isGenerated: true,
          isImported: false,
          isManualEdit: false,
          cueCount: 0,
          createdAt: Number(r['created_at'] ?? 0)
        };
        return version;
      });
      const translations = this.toRecords(parsed['versions']);
      this.subtitleTranslations = translations.map((t: Record<string, Object>) => {
        const version: SubtitleVersion = {
          id: String(t['id'] ?? ''),
          videoId: videoId,
          name: String(t['name'] ?? ''),
          language: String(t['target_lang'] ?? ''),
          isGenerated: true,
          isImported: false,
          isManualEdit: false,
          cueCount: 0,
          createdAt: 0
        };
        return version;
      });
      const rows = this.toRecords(parsed['rows']);
      this.subtitleCues = rows.map((r: Record<string, Object>) => {
        const cue: SubtitleCue = {
          id: String(r['id'] ?? ''),
          startMs: Number(r['start'] ?? 0),
          endMs: Number(r['end'] ?? 0),
          text: String(r['text'] ?? ''),
          translatedText: String(r['translation'] ?? ''),
          speaker: String(r['speaker'] ?? '') !== '' ? String(r['speaker']) : undefined,
          versionId: selectedRun,
          isEdited: Boolean(r['edited'] ?? false)
        };
        return cue;
      });
      this.sourceTracks = [];
      this.updateCurrentCueIndex();
    } catch (e) {
      this.subtitleCues = [];
      this.subtitleVersions = [];
      this.subtitleTranslations = [];
      this.sourceTracks = [];
    }
  }

  selectSubtitleVersion(videoId: string, run: string): void {
    this.currentSubtitleVersionId = run;
    this.loadSubtitles(videoId, run);
  }

  selectSubtitleTranslation(videoId: string, translationId: string): void {
    this.currentTranslationId = translationId;
    this.loadSubtitles(videoId, this.currentSubtitleVersionId, translationId);
  }

  deleteSubtitleRun(): void {
    if (this.currentVideoId === '' || this.currentSubtitleVersionId === '') return;
    const params: Record<string, Object> = {
      'id': this.currentVideoId,
      'run': this.currentSubtitleVersionId,
      'target': this.preferences.translationTarget
    };
    this.runStudioAction('deleteRun', params, 'Subtitle version deleted');
  }

  deleteSubtitleTranslation(): void {
    if (this.currentVideoId === '' || this.currentTranslationId === '') return;
    const params: Record<string, Object> = {
      'id': this.currentVideoId,
      'run': this.currentSubtitleVersionId,
      'translation': this.currentTranslationId,
      'target': this.preferences.translationTarget
    };
    this.runStudioAction('deleteTranslation', params, 'Translation deleted');
  }

  applySubtitleOffset(offsetMs: number): void {
    if (this.currentVideoId === '' || this.currentSubtitleVersionId === '') return;
    const params: Record<string, Object> = {
      'id': this.currentVideoId,
      'run': this.currentSubtitleVersionId,
      'offset': Math.round(offsetMs),
      'target': this.preferences.translationTarget
    };
    this.runStudioAction('offset', params, 'Timing updated');
  }

  clearSubtitleTranslation(): void {
    if (this.currentVideoId === '' || this.currentTranslationId === '') return;
    const params: Record<string, Object> = {
      'id': this.currentVideoId,
      'run': this.currentSubtitleVersionId,
      'translation': this.currentTranslationId,
      'target': this.preferences.translationTarget
    };
    this.runStudioAction('clearTranslation', params, 'Translation cleared');
  }

  private runStudioAction(op: string, params: Record<string, Object>, message: string): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest(op, params));
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        this.showToast(err ? err.message : 'Action failed', 'error');
        return;
      }
      this.loadSubtitles(this.currentVideoId);
      this.showToast(message, 'success');
    } catch (e) {
      this.showToast('Action failed', 'error');
    }
  }

  setCaptionPolicy(videoId: string, mode: string): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('captionPolicy', {
        'id': videoId, 'mode': mode
      }));
      if (this.coreClient.hasError(this.coreClient.parseResponse(response))) {
        this.showToast('Failed to save setting', 'error');
        return;
      }
      const found = this.videos.filter((video: VideoItem) => video.id === videoId);
      if (found.length > 0) found[0].captionPolicy = mode;
      if (this.currentVideo !== null && this.currentVideo.id === videoId) {
        this.currentVideo.captionPolicy = mode;
      }
    } catch (e) {
      this.showToast('Failed to save setting', 'error');
    }
  }

  loadSourceTracks(videoId: string): void {
    this.sourceTracks = [];
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('embeddedTracks', {
        'id': videoId, 'target': this.preferences.translationTarget
      }));
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) return;
      const tracks = this.toRecords(parsed['tracks']);
      this.sourceTracks = tracks.map((t: Record<string, Object>) => {
        const track: SourceTrack = {
          id: String(t['index'] ?? ''),
          videoId: videoId,
          language: String(t['language'] ?? ''),
          type: Number(t['picture'] ?? 0) === 1 ? 'image' : 'text',
          isDefault: false,
          isSelected: false
        };
        return track;
      });
    } catch (e) {
      this.sourceTracks = [];
    }
    const video = this.videos.find(v => v.id === videoId);
    if (video !== undefined) this.discoverHlsTracks(video);
  }

  private async discoverHlsTracks(video: VideoItem): Promise<void> {
    const source = video.uri;
    if (source.indexOf('.m3u8') < 0) return;
    const text = await this.fetchText(source);
    if (text === '') return;
    const parsed = this.coreClient.parseResponse(this.coreClient.call(
      this.coreClient.buildRequest('playlist', { 'content': text, 'inspectLive': false })));
    if (this.coreClient.hasError(parsed)) return;
    const tracks = this.toRecords(parsed['subtitleTracks']);
    const extra: SourceTrack[] = [];
    for (let i = 0; i < tracks.length; i++) {
      const url = this.resolveHlsUrl(source, String(tracks[i]['url'] ?? ''));
      if (url === '') continue;
      extra.push({
        id: 'hls:' + url,
        videoId: video.id,
        language: String(tracks[i]['language'] ?? ''),
        type: 'text',
        isDefault: Boolean(tracks[i]['default'] ?? false),
        isSelected: false
      });
    }
    if (extra.length > 0 && this.currentVideoId === video.id) {
      this.sourceTracks = this.sourceTracks.concat(extra);
    }
  }

  chooseSourceTrack(track: SourceTrack): void {
    if (this.currentVideoId === '') return;
    if (track.id.startsWith('hls:')) {
      const url = track.id.substring(4);
      const videoId = this.currentVideoId;
      this.fetchText(url).then((content: string) => {
        if (content !== '') this.importSubtitleText(videoId, content);
      });
      return;
    }
    if (track.type === 'image') {
      this.showToast('Bitmap subtitle tracks are not supported', 'info');
      return;
    }
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('embeddedTracks', {
        'id': this.currentVideoId,
        'index': Number(track.id),
        'manualTrack': true,
        'target': this.preferences.translationTarget
      }));
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed) || Boolean(parsed['saved']) === false) {
        const err = this.coreClient.getError(parsed);
        this.showToast(err ? err.message : 'Failed to read track', 'error');
        return;
      }
      this.loadSubtitles(this.currentVideoId);
      this.showToast('Subtitle track imported', 'success');
    } catch (e) {
      this.showToast('Failed to read track', 'error');
    }
  }

  importSubtitleText(videoId: string, content: string): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('import', {
        'id': videoId,
        'target': this.preferences.translationTarget,
        'content': content
      }));
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        this.showToast(err ? err.message : 'Import failed', 'error');
        return;
      }
      this.loadSubtitles(videoId);
      this.showToast('Subtitles imported', 'success');
    } catch (e) {
      this.showToast('Import failed', 'error');
    }
  }

  regenerateSubtitles(videoId: string): void {
    this.generateSubtitles(videoId, 'auto', this.preferences.speakerSeparation, true);
  }

  updateCurrentCueIndex(): void {
    if (this.subtitleCues.length === 0) {
      this.currentCueIndex = -1;
      return;
    }
    // Binary search for current cue
    let low = 0, high = this.subtitleCues.length - 1;
    while (low <= high) {
      const mid = Math.floor((low + high) / 2);
      const cue = this.subtitleCues[mid];
      if (this.playbackPositionMs >= cue.startMs &&
          this.playbackPositionMs < cue.endMs) {
        this.currentCueIndex = mid;
        return;
      }
      if (this.playbackPositionMs < cue.startMs) {
        high = mid - 1;
      } else {
        low = mid + 1;
      }
    }
    this.currentCueIndex = -1;
  }

  generateSubtitles(videoId: string, language: string,
                    speakerSeparation: boolean, fresh: boolean = false): void {
    console.info('[Kotolia] asr start id=' + videoId);
    this.captionStatus = {
      isGenerating: true,
      isTranslating: this.captionStatus.isTranslating,
      generationProgress: 0,
      translationProgress: this.captionStatus.translationProgress,
      windowReady: this.captionStatus.windowReady,
      statusText: 'Preparing subtitles...'
    };
    const params: Record<string, Object> = {
      'id': videoId,
      'model': this.activeAsrModelId,
      'vad': this.activeVadModelId,
      'target': this.preferences.translationTarget,
      'language': language,
      'separation': speakerSeparation
    };
    if (fresh) params['edition'] = 'fresh-' + Date.now().toString();
    this.startCaptionPolling();
    this.coreClient.callAsync(this.coreClient.buildRequest('asr', params)).then((response: string) => {
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        console.error('[Kotolia] asr failed: ' + (err ? err.message : 'unknown'));
        this.captionStatus = {
          isGenerating: false,
          isTranslating: this.captionStatus.isTranslating,
          generationProgress: this.captionStatus.generationProgress,
          translationProgress: this.captionStatus.translationProgress,
          windowReady: this.captionStatus.windowReady,
          statusText: 'Generation failed'
        };
        this.showToast(err ? err.message : 'Subtitle generation failed', 'error');
        return;
      }
      this.captionStatus = {
        isGenerating: false,
        isTranslating: this.captionStatus.isTranslating,
        generationProgress: 100,
        translationProgress: this.captionStatus.translationProgress,
        windowReady: true,
        statusText: ''
      };
      this.loadSubtitles(videoId);
    }).catch(() => {
      console.error('[Kotolia] asr call rejected');
      this.captionStatus = {
        isGenerating: false,
        isTranslating: this.captionStatus.isTranslating,
        generationProgress: this.captionStatus.generationProgress,
        translationProgress: this.captionStatus.translationProgress,
        windowReady: this.captionStatus.windowReady,
        statusText: 'Generation failed'
      };
      this.showToast('Subtitle generation failed', 'error');
    });
  }

  translateSubtitles(videoId: string, versionId: string,
                     targetLanguage: string, mode: string): void {
    console.info('[Kotolia] translate start model=' + this.activeTranslationModelId);
    this.captionStatus = {
      isGenerating: this.captionStatus.isGenerating,
      isTranslating: true,
      generationProgress: this.captionStatus.generationProgress,
      translationProgress: 0,
      windowReady: this.captionStatus.windowReady,
      statusText: 'Translating...'
    };
    this.startCaptionPolling();
    this.coreClient.callAsync(this.coreClient.buildRequest('translate', {
      'id': videoId,
      'run': versionId !== '' ? versionId : this.currentSubtitleVersionId,
      'model': this.activeTranslationModelId,
      'target': targetLanguage,
      'style': this.preferences.translationStyle,
      'contextLines': this.preferences.contextLines,
      'idleMinutes': this.preferences.idleUnloadMinutes
    })).then((response: string) => {
      console.info('[Kotolia] translate resolved');
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        console.error('[Kotolia] translate failed: ' + (err ? err.message : 'unknown'));
        this.captionStatus = {
          isGenerating: this.captionStatus.isGenerating,
          isTranslating: false,
          generationProgress: this.captionStatus.generationProgress,
          translationProgress: this.captionStatus.translationProgress,
          windowReady: this.captionStatus.windowReady,
          statusText: 'Translation failed'
        };
        this.showToast(err ? err.message : 'Translation failed', 'error');
        return;
      }
      this.captionStatus = {
        isGenerating: this.captionStatus.isGenerating,
        isTranslating: false,
        generationProgress: this.captionStatus.generationProgress,
        translationProgress: 100,
        windowReady: true,
        statusText: ''
      };
      this.loadSubtitles(videoId);
    }).catch(() => {
      this.captionStatus = {
        isGenerating: this.captionStatus.isGenerating,
        isTranslating: false,
        generationProgress: this.captionStatus.generationProgress,
        translationProgress: this.captionStatus.translationProgress,
        windowReady: this.captionStatus.windowReady,
        statusText: 'Translation failed'
      };
      this.showToast('Translation failed', 'error');
    });
  }

  private startCaptionPolling(): void {
    if (this.captionPollTimer >= 0) return;
    this.captionPollTicks = 0;
    this.captionPollTimer = setInterval(() => {
      this.pollCaptionStatus();
    }, 500);
  }

  private stopCaptionPolling(): void {
    if (this.captionPollTimer >= 0) {
      clearInterval(this.captionPollTimer);
      this.captionPollTimer = -1;
    }
    this.captionPollTicks = 0;
  }

  private pollCaptionStatus(): void {
    let running = false;
    try {
      const parsed = this.coreClient.parseResponse(
        this.coreClient.call(this.coreClient.buildRequest('status', {})));
      running = Boolean(parsed['running'] ?? false);
      if (running) {
        const percent = Number(parsed['percent'] ?? 0);
        const translating = this.captionStatus.isTranslating;
        this.captionStatus = {
          isGenerating: this.captionStatus.isGenerating,
          isTranslating: translating,
          generationProgress: translating ? 100 : percent,
          translationProgress: translating ? percent : this.captionStatus.translationProgress,
          windowReady: Number(parsed['readyWindowEnd'] ?? 0) > 0,
          statusText: (translating ? 'Translating ' : 'Transcribing ') + Math.round(percent) + '%'
        };
        this.captionPollTicks++;
        if (this.captionPollTicks % 4 === 0 && this.currentVideoId !== '') {
          this.loadSubtitles(this.currentVideoId, this.currentSubtitleVersionId,
            this.currentTranslationId);
        }
      }
    } catch (e) {
      running = false;
    }
    if (!running && !this.captionStatus.isGenerating && !this.captionStatus.isTranslating) {
      this.stopCaptionPolling();
    }
  }

  cancelCaptionTask(): void {
    if (!this.captionStatus.isGenerating && !this.captionStatus.isTranslating) {
      return;
    }
    this.stopCaptionPolling();
    try {
      this.coreClient.call(this.coreClient.buildRequest('cancel', {}));
    } catch (e) { /* ignore */ }
    this.captionStatus = {
      isGenerating: false,
      isTranslating: false,
      generationProgress: this.captionStatus.generationProgress,
      translationProgress: this.captionStatus.translationProgress,
      windowReady: this.captionStatus.windowReady,
      statusText: ''
    };
    this.showToast('Cancelled', 'info');
  }

  editCue(cueId: string, text: string, translatedText: string,
          speaker: string, startMs: number, endMs: number): void {
    const cue = this.subtitleCues.find(c => c.id === cueId);
    if (!cue || this.currentVideoId === '') return;
    cue.text = text;
    cue.translatedText = translatedText;
    cue.speaker = speaker;
    cue.startMs = startMs;
    cue.endMs = endMs;
    cue.isEdited = true;
    const rows: CueSaveRow[] = [];
    for (let i = 0; i < this.subtitleCues.length; i++) {
      const item = this.subtitleCues[i];
      rows.push({
        'start': item.startMs,
        'end': item.endMs,
        'text': item.text,
        'translation': item.translatedText ?? '',
        'speaker': item.speaker ?? '',
        'edited': item.isEdited
      });
    }
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('save', {
        'id': this.currentVideoId,
        'run': this.currentSubtitleVersionId,
        'target': this.preferences.translationTarget,
        'rows': rows
      }));
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        this.showToast(err ? err.message : 'Failed to save edit', 'error');
        return;
      }
      this.loadSubtitles(this.currentVideoId);
      this.showToast('Subtitle saved', 'success');
    } catch (e) {
      this.showToast('Failed to save edit', 'error');
    }
  }

  exportSubtitles(videoId: string, format: string, mode: string): string {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('export', {
        'id': videoId,
        'run': this.currentSubtitleVersionId,
        'target': this.preferences.translationTarget,
        'format': format,
        'mode': mode
      }));
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) return '';
      return String(parsed['content'] ?? '');
    } catch (e) {
      return '';
    }
  }

  exportSubtitlesToFile(videoId: string, format: string): void {
    const content = this.exportSubtitles(videoId, format, 'bilingual');
    if (content === '') {
      this.showToast('Nothing to export', 'error');
      return;
    }
    const suffix = format === 'ass' ? '.ass' : '.srt';
    const name = 'Kotolia-' + videoId.substring(0, 8) + suffix;
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = [name];
    options.fileSuffixChoices = [suffix];
    const documentPicker = this.appContext !== null
      ? new picker.DocumentViewPicker(this.appContext)
      : new picker.DocumentViewPicker();
    documentPicker.save(options).then((uris: string[]) => {
      if (uris.length === 0) {
        this.showToast('Export cancelled', 'info');
        return;
      }
      try {
        const file = fs.openSync(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try {
          fs.writeSync(file.fd, content);
        } finally {
          fs.closeSync(file);
        }
        this.showToast('Subtitle exported', 'success');
      } catch (e) {
        this.showToast('Export failed', 'error');
      }
    }).catch((error: BusinessError) => {
      this.showToast('Export failed: ' + error.code, 'error');
    });
  }
  // ===== Models =====

  loadModels(): void {
    this.loadLibrary();
  }

  downloadModel(modelId: string): void {
    const model = this.models.find(m => m.id === modelId);
    if (!model || this.downloadingModelId !== '') return;
    this.downloadingModelId = modelId;
    this.downloadPercent = 1;
    this.installModel(modelId).then(() => {
      this.downloadingModelId = '';
      this.downloadPercent = 0;
    }).catch((error: Error) => {
      console.info('[Kotolia] model install failed: ' + error.message);
      this.downloadingModelId = '';
      this.downloadPercent = 0;
      this.showToast('Model download failed: ' + error.message, 'error');
    });
  }

  private downloadToFile(url: string, path: string): Promise<boolean> {
    return new Promise<boolean>((resolve: (value: boolean) => void) => {
      let settled = false;
      let received = 0;
      let total = 0;
      let fd = -1;
      try {
        fd = fs.openSync(path,
          fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC).fd;
      } catch (e) {
        resolve(false);
        return;
      }
      const client = http.createHttp();
      const finish = (ok: boolean): void => {
        if (settled) return;
        settled = true;
        try { fs.closeSync(fd); } catch (e) { /* already closed */ }
        try { client.destroy(); } catch (e) { /* already destroyed */ }
        if (!ok) {
          try { fs.unlinkSync(path); } catch (e) { /* missing */ }
        }
        resolve(ok);
      };
      client.on('headersReceive', (header: Object) => {
        const record = header as Record<string, Object>;
        const value = Number(record['content-length'] ?? 0);
        if (!isNaN(value) && value > 0) total = value;
      });
      client.on('dataReceive', (chunk: ArrayBuffer) => {
        try {
          fs.writeSync(fd, chunk);
        } catch (e) {
          finish(false);
          return;
        }
        received += chunk.byteLength;
        if (total > 0) {
          this.downloadPercent = Math.min(99, Math.floor(received * 100 / total));
        }
      });
      client.on('dataEnd', () => {
        finish(true);
      });
      client.requestInStream(url, {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 30000,
        readTimeout: 120000
      }, (err: BusinessError, code: number) => {
        if (err) {
          console.error('[Kotolia] download stream error: ' + err.message + ' code=' + code);
          finish(false);
        }
      });
    });
  }
  private async installModel(modelId: string): Promise<void> {
    const state = this.coreClient.parseResponse(
      this.coreClient.call(this.coreClient.buildRequest('state', { 'preferCN': false })));
    if (this.coreClient.hasError(state)) throw new Error('state');
    const models = this.toRecords(state['models']);
    let record: Record<string, Object> | null = null;
    for (let i = 0; i < models.length; i++) {
      if (String(models[i]['id'] ?? '') === modelId) { record = models[i]; break; }
    }
    if (record === null) throw new Error('model');
    const artifacts = this.toRecords(record['artifacts']);
    console.info('[Kotolia] installing ' + modelId + ' artifacts=' + artifacts.length);
    const incoming = this.coreClient.getAppSupportDir() + '/incoming';
    try { fs.mkdirSync(incoming); } catch (e) { /* exists */ }
    for (let i = 0; i < artifacts.length; i++) {
      const artifact = artifacts[i];
      const artifactId = String(artifact['artifactId'] ?? '');
      const expected = Number(artifact['transferSizeBytes'] ?? 0);
      const mirrors = this.toRecords(artifact['mirrors']);
      if (mirrors.length === 0) throw new Error('mirror');
      const path = incoming + '/' + artifactId;
      let downloaded = false;
      const timer = setInterval(() => {
        if (expected <= 0) return;
        try {
          const size = fs.statSync(path).size;
          const percent = Math.min(99, Math.floor(size * 100 / expected));
          if (percent !== this.downloadPercent) {
            this.downloadPercent = percent;
          }
        } catch (e) { /* file not created yet */ }
      }, 1000);
      try {
        for (let m = 0; m < mirrors.length; m++) {
          const url = String(mirrors[m]['url'] ?? '');
          if (url === '') continue;
          console.info('[Kotolia] fetching ' + artifactId + ' mirror=' + m + ' expected=' + expected);
          try { fs.unlinkSync(path); } catch (e) { /* missing */ }
          const ok = await this.downloadToFile(url, path);
          let actual = 0;
          try { actual = fs.statSync(path).size; } catch (e) { actual = 0; }
          console.info('[Kotolia] fetched ' + artifactId + ' mirror=' + m + ' bytes=' + actual);
          if (ok && (expected === 0 || actual === expected)) {
            downloaded = true;
            break;
          }
        }
        if (!downloaded && expected > 0 && expected <= 20 * 1024 * 1024) {
          const url = String(mirrors[0]['url'] ?? '');
          const data = await this.fetchBytes(url);
          if (data.byteLength === expected) {
            const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
            try { fs.writeSync(file.fd, data); } finally { fs.closeSync(file); }
            downloaded = true;
          }
        }
        if (!downloaded) throw new Error('download ' + artifactId);
      } finally {
        clearInterval(timer);
      }
    }    const response = await this.coreClient.callAsync(
      this.coreClient.buildRequest('install', { 'id': modelId }));
    const parsed = this.coreClient.parseResponse(response);
    if (this.coreClient.hasError(parsed)) {
      const err = this.coreClient.getError(parsed);
      throw new Error(err ? err.message : 'install');
    }
    this.loadLibrary();
    this.showToast('Model installed', 'success');
  }
  removeModel(modelId: string): void {
    this.coreClient.callAsync(this.coreClient.buildRequest('removeModel', { 'id': modelId }))
      .then((response: string) => {
        const parsed = this.coreClient.parseResponse(response);
        if (this.coreClient.hasError(parsed)) {
          const err = this.coreClient.getError(parsed);
          this.showToast(err ? err.message : 'Failed to remove model', 'error');
          return;
        }
        this.loadLibrary();
        this.showToast('Model removed', 'success');
      })
      .catch(() => { this.showToast('Failed to remove model', 'error'); });
  }
  isModelActive(modelId: string): boolean {
    if (modelId === '') return false;
    const model = this.models.find(m => m.id === modelId);
    if (!model || !model.isInstalled) return false;
    return modelId === this.activeAsrModelId || modelId === this.activeVadModelId ||
      modelId === this.activeTranslationModelId || modelId === this.activeSeparationModelId;
  }
  activateModel(modelId: string): void {
    const model = this.models.find(m => m.id === modelId);
    if (!model) return;
    if (model.category === 'asr') this.activeAsrModelId = modelId;
    else if (model.category === 'vad') this.activeVadModelId = modelId;
    else if (model.category === 'translation') this.activeTranslationModelId = modelId;
    else if (model.category === 'separation') this.activeSeparationModelId = modelId;
    this.applyActiveModels();
    this.persistActiveModels();
    this.showToast('Model activated', 'success');
  }

  // ===== Cloud Translation =====

  loadCloudProfiles(): void {
    this.isCloudPaused = this.storedBoolean('isCloudPaused', false);
    const raw = this.storedString('cloudProfiles', '');
    if (raw === '') {
      this.cloudProfiles = [];
      return;
    }
    try {
      const list = JSON.parse(raw) as Record<string, Object>[];
      this.cloudProfiles = list.map((item: Record<string, Object>) =>
        this.parseCloudProfile(item));
    } catch (e) {
      this.cloudProfiles = [];
    }
  }

  private persistCloudProfiles(): void {
    if (!this.prefs) return;
    try {
      this.prefs.putSync('cloudProfiles', JSON.stringify(this.cloudProfiles));
      this.prefs.putSync('isCloudPaused', this.isCloudPaused);
      this.prefs.flush();
    } catch (e) { /* ignore persistence failure */ }
  }

  addCloudProfile(profile: CloudProfile): void {
    const exists = this.cloudProfiles.some((p: CloudProfile) => p.id === profile.id);
    if (exists) {
      this.cloudProfiles = this.cloudProfiles.map((p: CloudProfile) =>
        p.id === profile.id ? profile : p);
    } else {
      this.cloudProfiles = this.cloudProfiles.concat([profile]);
    }
    this.persistCloudProfiles();
    this.showToast('Cloud service added', 'success');
  }

  setCloudProfileEnabled(profileId: string, enabled: boolean): void {
    this.cloudProfiles = this.cloudProfiles.map((p: CloudProfile) => {
      if (p.id !== profileId) return p;
      const updated: CloudProfile = {
        id: p.id,
        name: p.name,
        address: p.address,
        modelName: p.modelName,
        apiKey: p.apiKey,
        concurrentRequests: p.concurrentRequests,
        retryCount: p.retryCount,
        contextLines: p.contextLines,
        customPrompt: p.customPrompt,
        thinkingMode: p.thinkingMode,
        extraParams: p.extraParams,
        isEnabled: enabled,
        isPaused: p.isPaused
      };
      return updated;
    });
    this.persistCloudProfiles();
  }

  removeCloudProfile(profileId: string): void {
    this.cloudProfiles = this.cloudProfiles.filter((p: CloudProfile) => p.id !== profileId);
    this.persistCloudProfiles();
    this.showToast('Cloud service removed', 'info');
  }

  pauseCloud(): void {
    this.isCloudPaused = true;
    this.persistCloudProfiles();
  }

  resumeCloud(): void {
    this.isCloudPaused = false;
    this.persistCloudProfiles();
  }

  // ===== Downloads =====

  loadDownloads(): void {
    this.loadLibrary();
  }

  private updateDownloadStatus(taskId: string, status: string): void {
    const task = this.downloadTasks.find(t => t.id === taskId);
    if (!task) return;
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('task', {
        'id': task.id,
        'url': task.url,
        'title': task.title,
        'status': status,
        'kind': task.isHls ? 'hls' : 'direct',
        'bytes': task.downloadedBytes,
        'total': task.totalBytes,
        'segments': task.segmentCompleted,
        'count': task.segmentTotal
      }));
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        this.showToast(err ? err.message : 'Download update failed', 'error');
        return;
      }
      this.loadLibrary();
    } catch (e) {
      this.showToast('Download update failed', 'error');
    }
  }

  private resolveHlsUrl(base: string, reference: string): string {
    if (reference.startsWith('http://') || reference.startsWith('https://')) return reference;
    if (reference.startsWith('/')) {
      const schemeEnd = base.indexOf('://');
      const pathStart = base.indexOf('/', schemeEnd + 3);
      return (pathStart >= 0 ? base.substring(0, pathStart) : base) + reference;
    }
    const cut = base.lastIndexOf('/');
    return base.substring(0, cut + 1) + reference;
  }

  private fetchText(url: string): Promise<string> {
    const client = http.createHttp();
    return client.request(url, {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 60000,
      readTimeout: 60000
    }).then((response: http.HttpResponse) => {
      const result = String(response.result ?? '');
      client.destroy();
      return result;
    }).catch(() => {
      client.destroy();
      return '';
    });
  }

  private fetchBytes(url: string): Promise<ArrayBuffer> {
    const client = http.createHttp();
    return client.request(url, {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      connectTimeout: 60000,
      readTimeout: 0
    }).then((response: http.HttpResponse) => {
      const data = response.result;
      client.destroy();
      return data instanceof ArrayBuffer ? data : new ArrayBuffer(0);
    }).catch(() => {
      client.destroy();
      return new ArrayBuffer(0);
    });
  }

  private async downloadHls(source: string, title: string): Promise<void> {
    const id = 'dl-' + Date.now().toString();
    const support = this.coreClient.getAppSupportDir();
    const incoming = support + '/incoming';
    const partsDir = incoming + '/' + id + '.parts';
    let downloaded = 0;
    this.cancelledDownloads.delete(id);
    this.recordTaskStatus(id, source, title, 'active', 0, 0, '', 'hls');
    try {
      let base = source;
      let text = await this.fetchText(base);
      let plan = this.coreClient.parseResponse(this.coreClient.call(
        this.coreClient.buildRequest('playlist', { 'content': text, 'inspectLive': false })));
      if (this.coreClient.hasError(plan)) throw new Error('playlist');
      const variants = this.toRecords(plan['variants']);
      if (variants.length > 0) {
        const variant = String(variants[0]['url'] ?? '');
        if (variant === '') throw new Error('variant');
        base = this.resolveHlsUrl(base, variant);
        text = await this.fetchText(base);
        plan = this.coreClient.parseResponse(this.coreClient.call(
          this.coreClient.buildRequest('playlist', { 'content': text, 'inspectLive': false })));
        if (this.coreClient.hasError(plan)) throw new Error('playlist');
      }
      if (Boolean(plan['live'] ?? false)) throw new Error('live');
      const parts = this.toRecords(plan['parts']);
      if (parts.length === 0) throw new Error('parts');
      plan['nested'] = true;
      try { fs.mkdirSync(incoming); } catch (e) { /* exists */ }
      try { fs.mkdirSync(partsDir); } catch (e) { /* exists */ }
      for (let i = 0; i < parts.length; i++) {
        if (this.cancelledDownloads.has(id)) throw new Error('canceled');
        const part = parts[i];
        if (String(part['key'] ?? '') !== '') throw new Error('encrypted');
        const segment = this.resolveHlsUrl(base, String(part['url'] ?? ''));
        const bytes = await this.fetchBytes(segment);
        if (bytes.byteLength === 0) throw new Error('segment');
        const file = fs.openSync(partsDir + '/' + i,
          fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        try {
          fs.writeSync(file.fd, bytes);
        } finally {
          fs.closeSync(file);
        }
        downloaded += bytes.byteLength;
        this.recordTaskStatus(id, source, title, 'active', downloaded, downloaded, '', 'hls');
      }
      const merged = await this.coreClient.callAsync(
        this.coreClient.buildRequest('merge', { 'id': id, 'plan': plan }));
      const mergeResult = this.coreClient.parseResponse(merged);
      if (this.coreClient.hasError(mergeResult)) throw new Error('merge');
      const mediaDir = support + '/media';
      try { fs.mkdirSync(mediaDir); } catch (e) { /* exists */ }
      const target = mediaDir + '/' + id + '.mp4';
      fs.renameSync(incoming + '/' + id, target);
      const added = this.coreClient.call(this.coreClient.buildRequest('add', {
        'url': source,
        'path': 'media/' + id + '.mp4',
        'title': title,
        'preview': true
      }));
      const addResult = this.coreClient.parseResponse(added);
      if (this.coreClient.hasError(addResult)) throw new Error('add');
      this.recordTaskStatus(id, source, title, 'completed', downloaded, downloaded, '', 'hls');
      this.loadLibrary();
      this.showToast('Download complete', 'success');
    } catch (e) {
      const canceled = this.cancelledDownloads.has(id);
      this.recordTaskStatus(id, source, title, canceled ? 'paused' : 'failed',
        downloaded, downloaded, '', 'hls');
      if (!canceled) this.showToast('HLS download failed', 'error');
    }
  }
  startDownload(url: string, title: string): void {
    if (url.indexOf('.m3u8') >= 0) {
      this.downloadHls(url, title);
      return;
    }
    const id = 'dl-' + Date.now().toString();
    const dot = url.lastIndexOf('.');
    const ext = dot >= 0 ? url.substring(dot).split('?')[0] : '.mp4';
    try {
      this.coreClient.call(this.coreClient.buildRequest('task', {
        'id': id, 'url': url, 'title': title, 'status': 'active',
        'kind': 'direct', 'bytes': 0, 'total': 0
      }));
    } catch (e) { /* ignore */ }
    const client = http.createHttp();
    this.cancelledDownloads.delete(id);
    this.downloadClients.set(id, client);
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.ARRAY_BUFFER,
      connectTimeout: 60000,
      readTimeout: 0
    };
    client.request(url, options).then((response: http.HttpResponse) => {
      if (this.cancelledDownloads.has(id)) return;
      const data = response.result;
      if (!(data instanceof ArrayBuffer)) {
        this.updateDownloadStatus(id, 'failed');
        this.showToast('Download failed', 'error');
        return;
      }
      const dir = this.coreClient.getAppSupportDir() + '/downloads';
      try {
        if (!fs.accessSync(dir)) fs.mkdirSync(dir);
      } catch (e) { /* exists */ }
      const path = dir + '/' + id + ext;
      try {
        const file = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
        try {
          fs.writeSync(file.fd, data);
        } finally {
          fs.closeSync(file);
        }
        this.recordTaskStatus(id, url, title, 'completed',
          data.byteLength, data.byteLength, path);
        try {
          this.coreClient.call(this.coreClient.buildRequest('add', {
            'url': url,
            'path': 'downloads/' + id + ext,
            'title': title,
            'preview': true
          }));
        } catch (e) { /* keep task result */ }
        this.loadLibrary();
        this.showToast('Download complete', 'success');
      } catch (e) {
        this.recordTaskStatus(id, url, title, 'failed', 0, 0, '');
        this.showToast('Download save failed', 'error');
      }
    }).catch(() => {
      this.recordTaskStatus(id, url, title, 'failed', 0, 0, '');
      this.showToast('Download failed', 'error');
    }).finally(() => {
      client.destroy();
      this.downloadClients.delete(id);
    });
  }

  private recordTaskStatus(id: string, url: string, title: string, status: string,
                           bytes: number, total: number, path: string,
                           kind: string = 'direct'): void {
    try {
      const params: Record<string, Object> = {
        'id': id, 'url': url, 'title': title, 'status': status,
        'kind': kind, 'bytes': bytes, 'total': total
      };
      if (path !== '') params['path'] = path;
      this.coreClient.call(this.coreClient.buildRequest('task', params));
    } catch (e) { /* ignore */ }
  }
  saveDownloadToLibrary(taskId: string): void {
    const task = this.downloadTasks.find(t => t.id === taskId);
    if (!task) return;
    const dot = task.url.lastIndexOf('.');
    const ext = dot >= 0 ? task.url.substring(dot).split('?')[0] : '.mp4';
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('add', {
        'url': task.url,
        'path': 'downloads/' + task.id + ext,
        'title': task.title,
        'preview': true
      }));
      const parsed = this.coreClient.parseResponse(response);
      if (this.coreClient.hasError(parsed)) {
        const err = this.coreClient.getError(parsed);
        this.showToast(err ? err.message : 'Unable to save to library', 'error');
        return;
      }
      this.loadLibrary();
      this.showToast('Saved to library', 'success');
    } catch (e) {
      this.showToast('Unable to save to library', 'error');
    }
  }
  pauseDownload(taskId: string): void {
    this.cancelledDownloads.add(taskId);
    const client = this.downloadClients.get(taskId);
    if (client !== undefined) {
      client.destroy();
      this.downloadClients.delete(taskId);
    }
    this.updateDownloadStatus(taskId, 'paused');
  }

  resumeDownload(taskId: string): void {
    const task = this.downloadTasks.find(t => t.id === taskId);
    if (task === undefined) return;
    this.cancelledDownloads.delete(taskId);
    this.startDownload(task.url, task.title);
  }

  cancelDownload(taskId: string): void {
    this.cancelledDownloads.add(taskId);
    const client = this.downloadClients.get(taskId);
    if (client !== undefined) {
      client.destroy();
      this.downloadClients.delete(taskId);
    }
    this.updateDownloadStatus(taskId, 'canceled');
  }
  // ===== Browser =====

  createBrowserTab(url: string = ''): void {
    const tab: BrowserTab = {
      id: Date.now().toString(),
      url: url,
      title: url || 'New Tab',
      isLoading: false,
      canGoBack: false,
      canGoForward: false,
      scrollPosition: 0,
      isIncognito: false,
      createdAt: Date.now()
    };
    this.browserTabs.push(tab);
    this.currentBrowserTabId = tab.id;
    this.browserUrl = url;
  }

  closeBrowserTab(tabId: string): void {
    this.browserTabs = this.browserTabs.filter(t => t.id !== tabId);
    if (this.currentBrowserTabId === tabId) {
      this.currentBrowserTabId = this.browserTabs.length > 0 ?
        this.browserTabs[this.browserTabs.length - 1].id : '';
    }
  }

  updateBrowserTab(tabId: string, updates: Partial<BrowserTab>): void {
    const tab = this.browserTabs.find(t => t.id === tabId);
    if (tab) {
      if (updates.url !== undefined) tab.url = updates.url;
      if (updates.title !== undefined) tab.title = updates.title;
      if (updates.favicon !== undefined) tab.favicon = updates.favicon;
      if (updates.isLoading !== undefined) tab.isLoading = updates.isLoading;
      if (updates.canGoBack !== undefined) tab.canGoBack = updates.canGoBack;
      if (updates.canGoForward !== undefined) tab.canGoForward = updates.canGoForward;
      if (updates.scrollPosition !== undefined) tab.scrollPosition = updates.scrollPosition;
      if (updates.isIncognito !== undefined) tab.isIncognito = updates.isIncognito;
      if (updates.createdAt !== undefined) tab.createdAt = updates.createdAt;
    }
  }

  setBrowserUrl(url: string): void {
    this.browserUrl = url;
  }

  setBrowserLoading(loading: boolean): void {
    this.isBrowserLoading = loading;
  }

  setBrowserCompact(compact: boolean): void {
    this.isBrowserCompact = compact;
  }

  // ===== Bookmarks =====

  addBookmark(url: string, title: string, favicon?: string): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('saveBookmark', {
        'url': url,
        'title': title
      }));
      this.loadLibrary();
      this.showToast('Bookmark added', 'success');
    } catch (e) {
      this.showToast('Failed to add bookmark', 'error');
    }
  }

  removeBookmark(bookmarkId: string): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('removeBookmark', { 'id': bookmarkId }));
      this.loadLibrary();
    } catch (e) {
      this.showToast('Failed to remove bookmark', 'error');
    }
  }

  visitPage(url: string, title: string): void {
    if (url === '') return;
    try {
      this.coreClient.call(this.coreClient.buildRequest('visit', {
        'url': url,
        'title': title
      }));
    } catch (e) { /* ignore */ }
    const entry: BrowseHistoryEntry = {
      id: url,
      url: url,
      title: title !== '' ? title : url,
      visitedAt: Date.now()
    };
    this.browseHistory = [entry].concat(
      this.browseHistory.filter(h => h.url !== url)).slice(0, 200);
  }

  clearBrowseHistory(): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('clearHistory', {}));
      this.browseHistory = [];
      this.showToast('History cleared', 'success');
    } catch (e) {
      this.showToast('Failed to clear history', 'error');
    }
  }

  selectBrowserTab(tabId: string): void {
    const tab = this.browserTabs.find(t => t.id === tabId);
    if (!tab) return;
    this.currentBrowserTabId = tab.id;
    this.browserUrl = tab.url;
  }

  // ===== Play History =====

  addPlayHistory(videoId: string, videoTitle: string,
                 positionMs: number, durationMs: number): void {
    if (!this.preferences.playHistoryEnabled) return;
    const entry: PlayHistoryEntry = {
      id: Date.now().toString(),
      videoId, videoTitle,
      positionMs, durationMs,
      playedAt: Date.now()
    };
    this.playHistory.unshift(entry);
    // Trim to duration limit
    const cutoff = Date.now() - this.preferences.playHistoryDurationDays * 86400000;
    this.playHistory = this.playHistory.filter(e => e.playedAt > cutoff);
  }

  clearPlayHistory(): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('clearPlayback', {}));
      this.playHistory = [];
      this.loadLibrary();
      this.showToast('History cleared', 'success');
    } catch (e) {
      this.showToast('Failed to clear history', 'error');
    }
  }

  // ===== Preferences =====

  updatePreference(key: string, value: Object): void {
    switch (key) {
      case 'themeMode': this.preferences.themeMode = String(value); break;
      case 'appLanguage': this.preferences.appLanguage = String(value);
        this.currentLanguage = String(value);
        this.showToast('Language preference saved', 'success'); break;
      case 'autoGenerateSubtitles': this.preferences.autoGenerateSubtitles = Boolean(value); break;
      case 'translationTarget': this.preferences.translationTarget = String(value); break;
      case 'speakerSeparation': this.preferences.speakerSeparation = Boolean(value); break;
      case 'subtitleMode': this.preferences.subtitleMode = String(value); break;
      case 'subtitleFontSize': this.preferences.subtitleFontSize = Number(value); break;
      case 'subtitleBoxPosition': this.preferences.subtitleBoxPosition = String(value); break;
      case 'translationStyle': this.preferences.translationStyle = String(value); break;
      case 'contextLines': this.preferences.contextLines = Number(value); break;
      case 'customPrompt': this.preferences.customPrompt = String(value); break;
      case 'onlyTranslateForeign': this.preferences.onlyTranslateForeign = Boolean(value); break;
      case 'translationBackend': this.preferences.translationBackend = String(value); break;
      case 'idleUnloadMinutes': this.preferences.idleUnloadMinutes = Number(value); break;
      case 'promptCacheLimit': this.preferences.promptCacheLimit = Number(value); break;
      case 'autoRotateFullscreen': this.preferences.autoRotateFullscreen = Boolean(value); break;
      case 'screenOrientation': this.preferences.screenOrientation = String(value); break;
      case 'playbackSpeed': this.preferences.playbackSpeed = Number(value); break;
      case 'longPressSpeed': this.preferences.longPressSpeed = Number(value); break;
      case 'doubleTapSeek': this.preferences.doubleTapSeek = Boolean(value); break;
      case 'swipeSeek': this.preferences.swipeSeek = Boolean(value); break;
      case 'autoPlayNext': this.preferences.autoPlayNext = Boolean(value); break;
      case 'adBlockEnabled': this.preferences.adBlockEnabled = Boolean(value); break;
      case 'inlinePlayerDefault': this.preferences.inlinePlayerDefault = Boolean(value); break;
      case 'defaultSearchEngine': this.preferences.defaultSearchEngine = String(value); break;
      case 'playHistoryEnabled': this.preferences.playHistoryEnabled = Boolean(value); break;
      case 'playHistoryDurationDays': this.preferences.playHistoryDurationDays = Number(value); break;      case 'videoFitMode': this.preferences.videoFitMode = String(value); break;
      case 'perVideoSubtitleSetting': this.preferences.perVideoSubtitleSetting = String(value); break;
      default: break;
    }
    this.persistPreferences();
    if (key === 'idleUnloadMinutes') this.applyTranslationIdle();
    if (key === 'playHistoryDurationDays') this.applyHistoryPolicy();
  }

  private applyHistoryPolicy(): void {
    const days = this.preferences.playHistoryDurationDays;
    const mapped = days === 7 ? 7 : days === 30 ? 30 : 0;
    try {
      this.coreClient.call(this.coreClient.buildRequest('historyPolicy', { 'days': mapped }));
      this.loadLibrary();
    } catch (e) { /* ignore policy failure */ }
  }

  private applyTranslationIdle(): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('translationIdle',
        { 'minutes': this.preferences.idleUnloadMinutes }));
    } catch (e) { /* ignore */ }
  }

  releaseTranslationModel(): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('releaseTranslation'));
    } catch (e) { /* ignore */ }
  }

  // ===== Diagnostics =====

  startDiagnostics(): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('diagnosticStart', {
        'platform': 'harmonyos',
        'version': '0.1.0'
      }));
    } catch (e) { /* ignore */ }
  }

  logDiagnosticEvent(eventName: string, severity: string,
                      duration?: number, outcome?: string): void {
    const event: DiagnosticEvent = {
      timestamp: Date.now(),
      severity: severity as 'info' | 'warning' | 'error',
      eventName,
      duration,
      outcome
    };
    this.diagnosticEvents.push(event);
    try {
      const params: Record<string, Object> = {
        'eventName': eventName,
        'severity': severity
      };
      if (duration !== undefined) params['duration'] = duration;
      if (outcome !== undefined) params['outcome'] = outcome;
      this.coreClient.call(this.coreClient.buildRequest('diagnosticEvent', params));
    } catch (e) { /* ignore */ }
  }

  exportDiagnostics(): string {
    try {
      const response = this.coreClient.call(
        this.coreClient.buildRequest('diagnosticExport'));
      const parsed = this.coreClient.parseResponse(response);
      const text = parsed['text'] !== undefined ? parsed['text'] : parsed['data'];
      return text !== undefined ? String(text) : '';
    } catch (e) {
      return '';
    }
  }

  exportDiagnosticsToFile(): void {
    const report = this.exportDiagnostics();
    if (report === '') {
      this.showToast('Export failed', 'error');
      return;
    }
    const options = new picker.DocumentSaveOptions();
    options.newFileNames = ['Kotolia-diagnostics.txt'];
    options.fileSuffixChoices = ['.txt'];
    const documentPicker = this.appContext !== null
      ? new picker.DocumentViewPicker(this.appContext)
      : new picker.DocumentViewPicker();
    documentPicker.save(options).then((uris: string[]) => {
      if (uris.length === 0) {
        this.showToast('Export cancelled', 'info');
        return;
      }
      try {
        const file = fs.openSync(uris[0], fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
        try {
          fs.writeSync(file.fd, report);
        } finally {
          fs.closeSync(file);
        }
        this.showToast('Diagnostics saved', 'success');
      } catch (e) {
        this.showToast('Export failed', 'error');
      }
    }).catch((error: BusinessError) => {
      this.showToast('Export failed: ' + error.code, 'error');
    });
  }

  // ===== Series =====

  createFolder(name: string): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('folder', { 'id': '', 'title': name }));
      this.loadLibrary();
      this.showToast('Folder created', 'success');
    } catch (e) {
      this.showToast('Failed to create folder', 'error');
    }
  }

  renameFolder(folderId: string, name: string): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('folder', {
        'id': folderId, 'title': name
      }));
      if (this.coreClient.hasError(this.coreClient.parseResponse(response))) {
        this.showToast('Folder name already in use', 'error');
        return;
      }
      this.loadLibrary();
      this.showToast('Folder renamed', 'success');
    } catch (e) {
      this.showToast('Failed to rename folder', 'error');
    }
  }

  deleteFolder(folderId: string): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('removeFolder', { 'id': folderId }));
      if (this.currentFolderId === folderId) this.currentFolderId = '';
      this.loadLibrary();
      this.showToast('Folder deleted', 'info');
    } catch (e) {
      this.showToast('Failed to delete folder', 'error');
    }
  }

  createSeries(name: string): void {
    try {
      const request = this.coreClient.buildRequest('series', { 'id': '', 'title': name });
      const response = this.coreClient.call(request);
      const parsed = this.coreClient.parseResponse(response);
      if (!this.coreClient.hasError(parsed)) {
        this.loadLibrary();
        this.showToast('Series created', 'success');
      }
    } catch (e) {
      this.showToast('Failed to create series', 'error');
    }
  }

  addToSeries(videoId: string, seriesId: string): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('seriesAdd', {
        'id': seriesId, 'mediaIds': [videoId]
      }));
      if (this.coreClient.hasError(this.coreClient.parseResponse(response))) {
        this.showToast('Failed to add to series', 'error');
        return;
      }
      this.loadLibrary();
      this.showToast('Added to series', 'success');
    } catch (e) {
      this.showToast('Failed to add to series', 'error');
    }
  }

  renameSeries(seriesId: string, name: string): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('series', {
        'id': seriesId, 'title': name
      }));
      if (this.coreClient.hasError(this.coreClient.parseResponse(response))) {
        this.showToast('Failed to rename series', 'error');
        return;
      }
      this.loadLibrary();
      this.showToast('Series renamed', 'success');
    } catch (e) {
      this.showToast('Failed to rename series', 'error');
    }
  }

  favoriteSeries(seriesId: string): void {
    try {
      this.coreClient.call(this.coreClient.buildRequest('seriesFavorite', { 'id': seriesId }));
      this.loadLibrary();
    } catch (e) {
      this.showToast('Failed to update series', 'error');
    }
  }

  dissolveSeries(seriesId: string): void {
    try {
      const response = this.coreClient.call(
        this.coreClient.buildRequest('seriesDissolve', { 'id': seriesId }));
      if (this.coreClient.hasError(this.coreClient.parseResponse(response))) {
        this.showToast('Failed to dissolve series', 'error');
        return;
      }
      this.hideSeriesDetail();
      this.loadLibrary();
      this.showToast('Series dissolved', 'success');
    } catch (e) {
      this.showToast('Failed to dissolve series', 'error');
    }
  }

  reorderSeries(seriesId: string, mediaIds: string[]): void {
    try {
      const response = this.coreClient.call(this.coreClient.buildRequest('seriesOrder', {
        'id': seriesId, 'mediaIds': mediaIds
      }));
      if (this.coreClient.hasError(this.coreClient.parseResponse(response))) {
        this.showToast('Failed to reorder series', 'error');
        return;
      }
      this.loadLibrary();
    } catch (e) {
      this.showToast('Failed to reorder series', 'error');
    }
  }

  // ===== Edge playback (HLS play-while-downloading) =====

  private uuid4(): string {
    let out = '';
    const hex = '0123456789abcdef';
    for (let i = 0; i < 32; i++) {
      if (i === 8 || i === 12 || i === 16 || i === 20) out += '-';
      let digit = Math.floor(Math.random() * 16);
      if (i === 12) digit = 4;
      if (i === 16) digit = 8 + (digit % 4);
      out += hex.charAt(digit);
    }
    return out;
  }

  playbackUri(video: VideoItem): string {
    if (this.edgeSession !== null && this.edgeSource === video.uri &&
        this.edgeEndpoint !== '') {
      return this.edgeEndpoint;
    }
    return this.resolveMediaUri(video.uri);
  }

  releasePlaybackSession(): void {
    const session = this.edgeSession;
    this.edgeSession = null;
    this.edgeSource = '';
    this.edgeEndpoint = '';
    this.edgePlayActive = false;
    if (session !== null) {
      session.cancel().catch(() => {
      });
    }
  }

  async preparePlaybackUri(video: VideoItem): Promise<void> {
    const uri = this.resolveMediaUri(video.uri);
    if (this.edgeSession !== null && this.edgeSource !== video.uri) {
      this.releasePlaybackSession();
    }
    if (uri.indexOf('.m3u8') < 0) return;
    if (this.edgeSession !== null && this.edgeSource === video.uri &&
        this.edgeEndpoint !== '') {
      return;
    }
    this.releasePlaybackSession();
    try {
      let base = uri;
      let text = await this.fetchText(base);
      if (text === '') return;
      let parsed = this.coreClient.parseResponse(this.coreClient.call(
        this.coreClient.buildRequest('playlist', { 'content': text, 'inspectLive': false })));
      if (this.coreClient.hasError(parsed)) return;
      const variants = this.toRecords(parsed['variants']);
      if (variants.length > 0) {
        const variant = String(variants[0]['url'] ?? '');
        if (variant === '') return;
        base = this.resolveHlsUrl(base, variant);
        text = await this.fetchText(base);
        if (text === '') return;
        parsed = this.coreClient.parseResponse(this.coreClient.call(
          this.coreClient.buildRequest('playlist', { 'content': text, 'inspectLive': false })));
        if (this.coreClient.hasError(parsed)) return;
      }
      if (Boolean(parsed['live'] ?? false)) return;
      const options: DownloadPlaybackOptions = {
        id: this.uuid4(),
        token: this.uuid4(),
        sourceUrl: uri,
        title: video.title,
        kind: 'hls',
        ext: 'mp4',
        length: 0,
        validator: '',
        onDemand: true
      };
      const bridge = new StoreCoreBridge(this.coreClient,
        this.coreClient.getAppSupportDir());
      const session = new DownloadPlayback(bridge, options);
      const opened = await session.runHlsPlan(parsed);
      if (!opened) {
        await session.cancel();
        return;
      }
      this.edgeSession = session;
      this.edgeSource = video.uri;
      this.edgeEndpoint = session.getEndpoint();
      this.edgePlayActive = true;
      session.loop().catch(() => {
      });
    } catch (e) {
      this.releasePlaybackSession();
    }
  }

  // ===== Covers =====

  coverPathOf(videoId: string): string {
    return this.coreClient.getAppSupportDir() + '/covers/' + videoId + '.jpg';
  }

  private writeCoverBytes(videoId: string, data: ArrayBuffer): boolean {
    try {
      const dir = this.coreClient.getAppSupportDir() + '/covers';
      try {
        fs.mkdirSync(dir);
      } catch (e) { /* already exists */ }
      const target = this.coverPathOf(videoId);
      const file = fs.openSync(target,
        fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
      try {
        fs.writeSync(file.fd, data);
      } finally {
        fs.closeSync(file);
      }
      const video = this.videos.find(v => v.id === videoId);
      if (video !== undefined) video.coverUri = 'file://' + target;
      this.coverRevision++;
      return true;
    } catch (e) {
      return false;
    }
  }

  captureCoverAt(videoId: string, positionMs: number): Promise<boolean> {
    const video = this.videos.find(v => v.id === videoId);
    if (video === undefined) return Promise.resolve(false);
    const uri = this.resolveMediaUri(video.uri);
    if (uri === '' || uri.startsWith('http') || uri.startsWith('data:')) {
      return Promise.resolve(false);
    }
    const path = uri.startsWith('file://') ? uri.substring(7) : uri;
    return new Promise<boolean>((resolve) => {
      let file: fs.File | null = null;
      let generator: media.AVImageGenerator | null = null;
      let packer: image.ImagePacker | null = null;
      const cleanup = (): void => {
        if (packer !== null) {
          packer.release().catch(() => {
          });
          packer = null;
        }
        if (generator !== null) {
          generator.release().catch(() => {
          });
          generator = null;
        }
        if (file !== null) {
          try {
            fs.closeSync(file);
          } catch (e) { /* ignore */ }
          file = null;
        }
      };
      try {
        file = fs.openSync(path, fs.OpenMode.READ_ONLY);
        const size = fs.statSync(path).size;
        media.createAVImageGenerator().then((gen: media.AVImageGenerator) => {
          generator = gen;
          try {
            gen.fdSrc = { fd: file !== null ? file.fd : -1, offset: 0, length: size };
          } catch (e) {
            cleanup();
            resolve(false);
            return;
          }
          const params: media.PixelMapParams = { width: 960, height: 540 };
          gen.fetchFrameByTime(Math.max(0, positionMs) * 1000,
            media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST, params)
            .then((pixelMap: image.PixelMap) => {
              const created: image.ImagePacker = image.createImagePacker();
              packer = created;
              const options: image.PackingOption = { format: 'image/jpeg', quality: 85 };
              created.packing(pixelMap, options).then((data: ArrayBuffer) => {
                const ok = this.writeCoverBytes(videoId, data);
                cleanup();
                resolve(ok);
              }).catch(() => {
                cleanup();
                resolve(false);
              });
            })
            .catch(() => {
              cleanup();
              resolve(false);
            });
        }).catch(() => {
          cleanup();
          resolve(false);
        });
      } catch (e) {
        cleanup();
        resolve(false);
      }
    });
  }

  setCoverFromFile(videoId: string, sourceUri: string): Promise<boolean> {
    return new Promise<boolean>((resolve) => {
      let file: fs.File | null = null;
      try {
        file = fs.openSync(sourceUri, fs.OpenMode.READ_ONLY);
        const size = fs.statSync(sourceUri).size;
        if (size <= 0 || size > 12 * 1024 * 1024) {
          fs.closeSync(file);
          resolve(false);
          return;
        }
        const buffer = new ArrayBuffer(size);
        const read = fs.readSync(file.fd, buffer);
        fs.closeSync(file);
        file = null;
        if (read <= 0) {
          resolve(false);
          return;
        }
        resolve(this.writeCoverBytes(videoId, buffer));
      } catch (e) {
        if (file !== null) {
          try {
            fs.closeSync(file);
          } catch (ignore) { /* ignore */ }
        }
        resolve(false);
      }
    });
  }

  removeCover(videoId: string): void {
    try {
      fs.unlinkSync(this.coverPathOf(videoId));
    } catch (e) { /* ignore */ }
    try {
      fs.unlinkSync(this.coreClient.getAppSupportDir() + '/covers/' + videoId + '.time');
    } catch (e) { /* ignore */ }
    const video = this.videos.find(v => v.id === videoId);
    if (video !== undefined) video.coverUri = undefined;
    this.coverRevision++;
  }

  // ===== Parsing helpers =====

  private savedCoverUri(id: string): string | undefined {
    if (id === '') return undefined;
    const path = this.coverPathOf(id);
    try {
      if (fs.statSync(path).size > 0) return 'file://' + path;
    } catch (e) { /* no saved cover */ }
    return undefined;
  }

  private parseVideoItem(v: Record<string, Object>): VideoItem {
    const url = String(v['url'] ?? '');
    const path = String(v['path'] ?? '');
    const kind = String(v['kind'] ?? '');
    const tracks = Number(v['tracks'] ?? 0);
    const local = kind !== 'online_stream' && path !== '';
    let size = Number(v['size'] ?? 0);
    if (size === 0 && local) {
      try {
        size = fs.statSync(this.coreClient.getAppSupportDir() + '/' + path).size;
      } catch (e) { /* keep zero */ }
    }
    return {
      id: String(v['id'] ?? ''),
      title: String(v['title'] ?? ''),
      uri: local ? path : url,
      kind: kind,
      durationMs: Number(v['duration'] ?? 0),
      sizeBytes: size,
      width: 0,
      height: 0,
      coverUri: this.savedCoverUri(String(v['id'] ?? '')),
      seriesId: String(v['seriesId'] ?? '') !== '' ? String(v['seriesId']) : undefined,
      episodeNumber: Number(v['episode'] ?? 1),
      folderId: String(v['folder'] ?? '') !== '' ? String(v['folder']) : undefined,
      isFavorite: Number(v['favorite'] ?? 0) === 1,
      lastPlayedPositionMs: Number(v['position'] ?? 0),
      lastPlayedTimestamp: Number(v['playedOrder'] ?? 0),
      hasSubtitles: tracks > 0,
      subtitleVersionCount: tracks,
      sourceTrackCount: 0,
      importTimestamp: 0,
      captionPolicy: String(v['captionPolicy'] ?? 'inherit')
    };
  }

  private parseSeries(s: Record<string, Object>): Series {
    return {
      id: String(s['id'] ?? ''),
      name: String(s['title'] ?? ''),
      coverUri: this.savedCoverUri(String(s['id'] ?? '')),
      videoCount: 0,
      isFavorite: Number(s['favorite'] ?? 0) !== 0,
      autoPlayNext: true,
      createdAt: 0
    };
  }

  private parseFolder(f: Record<string, Object>): Folder {
    return {
      id: String(f['id'] ?? ''),
      name: String(f['title'] ?? ''),
      videoCount: 0
    };
  }

  private parseSubtitleCue(c: Record<string, Object>): SubtitleCue {
    return {
      id: String(c['id'] ?? ''),
      startMs: Number(c['startMs'] ?? 0),
      endMs: Number(c['endMs'] ?? 0),
      text: String(c['text'] ?? ''),
      translatedText: c['translatedText'] ? String(c['translatedText']) : undefined,
      speaker: c['speaker'] ? String(c['speaker']) : undefined,
      versionId: String(c['versionId'] ?? ''),
      isEdited: Boolean(c['isEdited'] ?? false)
    };
  }

  private parseSubtitleVersion(v: Record<string, Object>): SubtitleVersion {
    return {
      id: String(v['id'] ?? ''),
      videoId: String(v['videoId'] ?? ''),
      name: String(v['name'] ?? ''),
      language: String(v['language'] ?? ''),
      isGenerated: Boolean(v['isGenerated'] ?? false),
      isImported: Boolean(v['isImported'] ?? false),
      isManualEdit: Boolean(v['isManualEdit'] ?? false),
      cueCount: Number(v['cueCount'] ?? 0),
      createdAt: Number(v['createdAt'] ?? 0)
    };
  }

  private parseSourceTrack(t: Record<string, Object>): SourceTrack {
    return {
      id: String(t['id'] ?? ''),
      videoId: String(t['videoId'] ?? ''),
      language: String(t['language'] ?? ''),
      type: t['type'] === 'image' ? 'image' : 'text',
      isDefault: Boolean(t['isDefault'] ?? false),
      isSelected: Boolean(t['isSelected'] ?? false)
    };
  }

  private parseCloudProfile(p: Record<string, Object>): CloudProfile {
    return {
      id: String(p['id'] ?? ''),
      name: String(p['name'] ?? ''),
      address: String(p['address'] ?? ''),
      modelName: String(p['modelName'] ?? ''),
      apiKey: String(p['apiKey'] ?? ''),
      concurrentRequests: Number(p['concurrentRequests'] ?? 3),
      retryCount: Number(p['retryCount'] ?? 2),
      contextLines: Number(p['contextLines'] ?? 3),
      customPrompt: String(p['customPrompt'] ?? ''),
      thinkingMode: Boolean(p['thinkingMode'] ?? false),
      extraParams: String(p['extraParams'] ?? ''),
      isEnabled: Boolean(p['isEnabled'] ?? false),
      isPaused: Boolean(p['isPaused'] ?? false)
    };
  }

  private parseModelInfo(m: Record<string, Object>): ModelInfo {
    const category = String(m['category'] ?? 'asr');
    return {
      id: String(m['id'] ?? ''),
      name: String(m['name'] ?? ''),
      category: category === 'vad' || category === 'translation' || category === 'separation'
        ? category : 'asr',
      sizeBytes: Number(m['size'] ?? 0),
      version: String(m['revision'] ?? m['minEngineVersion'] ?? ''),
      isInstalled: Boolean(m['ready'] ?? false),
      isActive: false,
      downloadProgress: 0,
      description: String(m['description'] ?? ''),
      license: String(m['license'] ?? '')
    };
  }

  private parseModelPack(p: Record<string, Object>): ModelPack {
    const members = this.toRecords(p['members']);
    const ids: string[] = [];
    for (let i = 0; i < members.length; i++) ids.push(String(members[i]['id'] ?? ''));
    const bytes = Number(p['downloadBytes'] ?? 0);
    const packId = String(p['id'] ?? '');
    const packName = packId === 'dialogue' ? 'Dialogue'
      : packId === 'daily' ? 'Daily' : packId;
    return {
      id: packId,
      name: packName,
      description: '',
      models: ids,
      totalSizeBytes: bytes,
      isInstalled: bytes === 0,
      isRecommended: true
    };
  }

  private parseBookmark(b: Record<string, Object>): Bookmark {
    return {
      id: String(b['id'] ?? ''),
      url: String(b['url'] ?? ''),
      title: String(b['title'] ?? ''),
      folderId: String(b['folder'] ?? '') !== '' ? String(b['folder']) : undefined,
      createdAt: Number(b['created_at'] ?? 0)
    };
  }

  private parseBookmarkFolder(f: Record<string, Object>): BookmarkFolder {
    return {
      id: String(f['id'] ?? ''),
      name: String(f['title'] ?? ''),
      parentId: String(f['parent'] ?? '') !== '' ? String(f['parent']) : undefined,
      bookmarkCount: 0,
      subFolderCount: 0
    };
  }

  private parseBrowseHistory(h: Record<string, Object>): BrowseHistoryEntry {
    const url = String(h['url'] ?? '');
    return {
      id: url,
      url: url,
      title: String(h['title'] ?? url),
      visitedAt: 0
    };
  }

  private parseDownloadTask(t: Record<string, Object>): DownloadTask {
    const downloaded = Number(t['downloaded_bytes'] ?? 0);
    const total = Number(t['total_bytes'] ?? 0);
    const status = String(t['status'] ?? 'active');
    return {
      id: String(t['id'] ?? ''),
      videoId: undefined,
      url: String(t['url'] ?? ''),
      title: String(t['title'] ?? ''),
      status: status === 'paused' ? DownloadStatus.Paused
        : status === 'completed' ? DownloadStatus.Completed
        : status === 'failed' ? DownloadStatus.Failed
        : status === 'canceled' ? DownloadStatus.Canceled
        : DownloadStatus.Active,
      progress: total > 0 ? Math.floor(downloaded * 100 / total) : 0,
      totalBytes: total,
      downloadedBytes: downloaded,
      speedBytesPerSec: 0,
      remainingSeconds: 0,
      isHls: String(t['stream_type'] ?? '') === 'hls',
      segmentTotal: Number(t['total_segments'] ?? 0),
      segmentCompleted: Number(t['completed_segments'] ?? 0),
      startedAt: 0,
      completedAt: undefined,
      savedToLibrary: false
    };
  }}


class StoreCoreBridge implements CoreLike {
  appSupportDir: string;
  private client: CoreClient;

  constructor(client: CoreClient, root: string) {
    this.client = client;
    this.appSupportDir = root;
  }

  callAsync(request: string): Promise<string> {
    return this.client.callAsync(request);
  }
}

