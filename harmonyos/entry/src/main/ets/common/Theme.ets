// Kotolia Theme - ArkUI design tokens matching Android Compose theme

export class KotoliaTheme {
  // Primary brand colors
  static readonly primary: string = '#205FD5';
  static readonly primaryDark: string = '#1748A6';
  static readonly primaryLight: string = '#5B8EE6';
  static readonly accent: string = '#FF9500';

  // Background colors
  static readonly background: string = '#F4F6FB';
  static readonly backgroundDark: string = '#000000';
  static readonly surface: string = '#FFFFFF';
  static readonly surfaceDark: string = '#2A2A2A';
  static readonly cardBg: string = '#FFFFFF';
  static readonly cardBgDark: string = '#333333';

  // Text colors
  static readonly textPrimary: string = '#1B1B1F';
  static readonly textPrimaryDark: string = '#C6C6C8';
  static readonly textSecondary: string = '#44464F';
  static readonly textSecondaryDark: string = '#AAAAAA';
  static readonly textHint: string = '#74777F';
  static readonly textHintDark: string = '#777777';

  // Divider
  static readonly divider: string = '#E0E2E9';
  static readonly dividerDark: string = '#444444';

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
  static readonly tabActive: string = '#205FD5';
  static readonly tabInactive: string = '#44464F';

  // Overlay
  static readonly overlayBg: string = '#B3000000';

  // Bottom bar
  static readonly bottomBarBg: string = '#FFFFFF';
  static readonly secondaryContainer: string = '#DCE9FF';
  static readonly onSecondaryContainer: string = '#154EAE';
  static readonly bottomBarBgDark: string = '#2A2A2A';

  // Progress
  static readonly progressTrack: string = '#E0E2E9';
  static readonly progressTrackDark: string = '#444444';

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
  Downloads = 'downloads',
  Diagnostics = 'diagnostics',
  About = 'about'
}