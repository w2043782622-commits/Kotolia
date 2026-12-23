// Kotolia Theme - ArkUI design tokens matching Android Compose theme

export class KotoliaTheme {
  // Primary brand colors
  static readonly primary: string = '#0F5CB0';
  static readonly primaryDark: string = '#8CCBFF';
  static readonly primaryLight: string = '#8CCBFF';
  static readonly accent: string = '#C9402C';

  // Background colors
  static readonly background: string = '#F3F6FB';
  static readonly backgroundDark: string = '#080E18';
  static readonly surface: string = '#FFFFFF';
  static readonly onPrimary: string = '#FFFFFF';
  static readonly onSurface: string = '#0B1F38';
  static readonly onSurfaceDark: string = '#EAF0F9';
  static readonly surfaceDark: string = '#131C2A';
  static readonly cardBg: string = '#FFFFFF';
  static readonly cardBgDark: string = '#182334';

  // Text colors
  static readonly textPrimary: string = '#0B1F38';
  static readonly textPrimaryDark: string = '#EAF0F9';
  static readonly textSecondary: string = '#536175';
  static readonly textSecondaryDark: string = '#ADB9CA';
  static readonly textHint: string = '#5C6779';
  static readonly textHintDark: string = '#8495AD';

  // Divider
  static readonly divider: string = '#C5CFDD';
  static readonly dividerDark: string = '#435064';

  // Status colors
  static readonly error: string = '#FF3B30';
  static readonly success: string = '#34C759';
  static readonly warning: string = '#FF9500';
  static readonly info: string = '#32ADE6';

  // Subtitle colors
  static readonly subtitleBg: string = '#B3000000';
  static readonly subtitleText: string = '#FFFFFF';
  static readonly highlight: string = '#FFF3C4';
  static readonly highlightDark: string = '#555500';

  // Speaker colors
  static readonly speakerColors: string[] = [
    '#FF3B30', '#0A84FF', '#34C759', '#FFCC00',
    '#AF52DE', '#64D2FF', '#FF9500', '#A2845E'
  ];

  // Tab colors
  static readonly tabActive: string = '#0F5CB0';
  static readonly tabInactive: string = '#536175';

  // Overlay
  static readonly overlayBg: string = '#B3000000';

  // Bottom bar
  static readonly bottomBarBg: string = '#FFFFFF';
  static readonly secondaryContainer: string = '#DCEBFA';
  static readonly onSecondaryContainer: string = '#083870';
  static readonly bottomBarBgDark: string = '#131C2A';

  // Progress
  static readonly progressTrack: string = '#E7EDF6';
  static readonly progressTrackDark: string = '#293950';

  // Font sizes
  static readonly titleLarge: number = 24;
  static readonly titleMedium: number = 18;
  static readonly titleSmall: number = 16;
  static readonly bodyLarge: number = 16;
  static readonly bodyMedium: number = 14;
  static readonly bodySmall: number = 12;
  static readonly caption: number = 12;

  // Subtitle sizes
  static readonly subtitleSmall: number = 14;
  static readonly subtitleMedium: number = 16;
  static readonly subtitleLarge: number = 20;
  static readonly subtitleXLarge: number = 24;

  // Corner radii
  static readonly cardRadius: number = 12;
  static readonly cardRadiusSmall: number = 8;
  static readonly cardRadiusLarge: number = 16;
  static readonly dialogRadius: number = 16;
  static readonly chipRadius: number = 20;
  static readonly thumbnailRadius: number = 8;

  // Spacing
  static readonly spacingXs: number = 4;
  static readonly spacingSm: number = 8;
  static readonly spacingMd: number = 12;
  static readonly spacingLg: number = 16;
  static readonly spacingXl: number = 24;
  static readonly spacingXxl: number = 32;

  // Component sizes
  static readonly tabHeight: number = 80;
  static readonly bottomBarHeight: number = 48;
  static readonly toolbarHeight: number = 56;
  static readonly playerControlSize: number = 48;
  static readonly videoCardWidth: number = 160;
  static readonly videoCardHeight: number = 90;
  static readonly progressHeight: number = 4;
  static readonly subtitlePanelHeight: number = 200;

  // Icon sizes
  static readonly iconSmall: number = 20;
  static readonly iconMedium: number = 24;
  static readonly iconLarge: number = 32;
  static readonly iconXLarge: number = 48;
}

// Theme mode
export enum ThemeMode {
  System = 'system',
  Light = 'light',
  Dark = 'dark'
}

// App language
export enum AppLanguage {
  English = 'en',
  Chinese = 'zh',
  Japanese = 'ja'
}

// Subtitle display mode
export enum SubtitleMode {
  Bilingual = 'bilingual',
  Original = 'original',
  Translation = 'translation',
  Hidden = 'hidden'
}

// Video fit mode
export enum VideoFitMode {
  Fit = 'fit',
  Fill = 'fill',
  Stretch = 'stretch',
  Widescreen = 'widescreen',
  Standard = 'standard'
}

// Screen orientation
export enum ScreenOrientation {
  Auto = 'auto',
  Portrait = 'portrait',
  Landscape = 'landscape'
}

// Search engine
export enum SearchEngine {
  Bing = 'bing',
  Baidu = 'baidu',
  Google = 'google',
  DuckDuckGo = 'duckduckgo'
}

// Translation style
export enum TranslationStyle {
  Natural = 'natural',
  Literal = 'literal',
  Concise = 'concise'
}

// Translation backend
export enum TranslationBackend {
  Auto = 'auto',
  CPU = 'cpu',
  OpenCL = 'opencl',
  Vulkan = 'vulkan',
  Hexagon = 'hexagon'
}

// Download status
export enum DownloadStatus {
  Active = 'active',
  Paused = 'paused',
  Completed = 'completed',
  Failed = 'failed',
  Canceled = 'canceled'
}

// Task status
export enum TaskStatus {
  Idle = 'idle',
  Running = 'running',
  Completed = 'completed',
  Failed = 'failed',
  Canceled = 'canceled'
}

// Tab type for main navigation
export enum MainTab {
  Explore = 0,
  Library = 1,
  Settings = 2
}

// Settings page type
export enum SettingsPage {
  Appearance = 'appearance',
  Playback = 'playback',
  Subtitles = 'subtitles',
  Translation = 'translation',
  Models = 'models',
  Cloud = 'cloud',
  Browsing = 'browsing',
  MediaServers = 'mediaServers',
  Downloads = 'downloads',
  Diagnostics = 'diagnostics',
  About = 'about'
}


