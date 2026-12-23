// Index - Main page with bottom tab navigation (Explore/Library/Settings)
// Matches Android Shell.kt architecture

import { LibraryStore } from '../model/LibraryStore';
import { ToastMessage } from '../model/DataTypes';
import { MainTab, KotoliaTheme, SettingsPage as SettingsPageType } from '../common/Theme';
import { I18n } from '../common/I18n';
import { LibraryPage } from './LibraryPage';
import { ExplorePage } from './ExplorePage';
import { SettingsPage } from './SettingsPage';
import { PlaybackPage } from './PlaybackPage';
import { BrowserPage } from './BrowserPage';
import { AppearanceSettingsPage } from './AppearanceSettingsPage';
import { PlaybackSettingsPage } from './PlaybackSettingsPage';
import { SubtitleSettingsPage } from './SubtitleSettingsPage';
import { TranslationSettingsPage } from './TranslationSettingsPage';
import { ModelSettingsPage } from './ModelSettingsPage';
import { InstalledModelsPage } from './InstalledModelsPage';
import { CloudSettingsPage } from './CloudSettingsPage';
import { BrowsingSettingsPage } from './BrowsingSettingsPage';
import { UserScriptsPage } from './UserScriptsPage';
import { MediaServersPage } from './MediaServersPage';
import { DownloadsPage } from './DownloadsPage';
import { DiagnosticsPage } from './DiagnosticsPage';
import { AboutPage } from './AboutPage';
import { ModelLicensesPage } from './ModelLicensesPage';
import { SeriesDetailPage } from './SeriesDetailPage';
import { CoverEditorPage } from './CoverEditorPage';
import { pageFade, overlayFade } from '../common/Motion';

@Entry
@ComponentV2
struct Index {
  @Local store: LibraryStore = new LibraryStore();
  @Local bottomInset: number = 0;


  aboutToAppear(): void {
    this.bottomInset = Number(AppStorage.get<number>('bottomInset') ?? 0);
    this.store.initPreferences(getContext(this));
    this.store.loadLibrary();
    setTimeout(() => {
      this.store.loadModels();
      this.store.loadCloudProfiles();
    }, 120);
  }

  onBackPress(): boolean {
    if (this.store.coverEditorVideoId !== '') {
      this.store.coverEditorVideoId = '';
      return true;
    }
    if (this.store.seriesDetailId !== '') {
      this.store.seriesDetailId = '';
      return true;
    }
    if (this.store.isPlaybackVisible) {
      this.store.hidePlayback();
      return true;
    }
    if (this.store.isBrowserVisible) {
      this.store.hideBrowser();
      return true;
    }
    if (this.store.isSettingsVisible && this.store.currentSettingsPage !== '') {
      this.store.hideSettings();
      return true;
    }
    return false;
  }

  build() {
    Stack() {
      // Main content area with tab navigation
      Column() {
        // Tab content
        Column() {
          if (this.store.currentTab === MainTab.Explore) {
            ExplorePage({ store: this.store }).transition(pageFade())
          } else if (this.store.currentTab === MainTab.Library) {
            LibraryPage({ store: this.store }).transition(pageFade())
          } else if (this.store.currentTab === MainTab.Settings) {
            SettingsPage({ store: this.store }).transition(pageFade())
          }
        }
        .width('100%')
        .layoutWeight(1)

        // Bottom navigation bar
        this.BottomBar()
      }
      .width('100%')
      .height('100%')
      .padding({ bottom: this.bottomInset })

      if (this.store.isSettingsVisible && this.store.currentSettingsPage !== '') {
        this.SettingsSubPage()
      }

      if (this.store.isBrowserVisible) {
        BrowserPage({ store: this.store }).transition(overlayFade())
      }

      if (this.store.seriesDetailId !== '') {
        SeriesDetailPage({
          store: this.store,
          seriesId: this.store.seriesDetailId,
          onBack: () => { this.store.seriesDetailId = ''; }
        }).transition(overlayFade())
      }

      if (this.store.coverEditorVideoId !== '') {
        CoverEditorPage({
          store: this.store,
          videoId: this.store.coverEditorVideoId,
          onBack: () => { this.store.coverEditorVideoId = ''; }
        }).transition(overlayFade())
      }

      // Playback stays on top of every other surface. Once a video has been
      // opened it stays mounted (hidden) so the player engine and video surface
      // are reused instead of re-created on every open/close cycle.
      if (this.store.currentVideo !== null || this.store.isPlaybackVisible) {
        PlaybackPage({ store: this.store })
          .visibility(this.store.isPlaybackVisible ? Visibility.Visible : Visibility.None)
      }

      // Transient messages must stay visible above every surface.
      if (this.store.toasts.length > 0) {
        this.ToastOverlay()
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SettingsSubPage() {
    if (this.store.currentSettingsPage === SettingsPageType.Appearance) {
      AppearanceSettingsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === SettingsPageType.Playback) {
      PlaybackSettingsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === SettingsPageType.Subtitles) {
      SubtitleSettingsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === SettingsPageType.Translation) {
      TranslationSettingsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === SettingsPageType.Models) {
      ModelSettingsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === SettingsPageType.Cloud) {
      CloudSettingsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === SettingsPageType.Browsing) {
      BrowsingSettingsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === SettingsPageType.Downloads) {
      DownloadsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === SettingsPageType.Diagnostics) {
      DiagnosticsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === SettingsPageType.About) {
      AboutPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === 'modelLicenses') {
      ModelLicensesPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === 'installedModels') {
      InstalledModelsPage({ store: this.store }).transition(pageFade())
    } else if (this.store.currentSettingsPage === 'userScripts') {
      UserScriptsPage({ store: this.store }).transition(pageFade());
    } else if (this.store.currentSettingsPage === SettingsPageType.MediaServers) {
      MediaServersPage({ store: this.store }).transition(pageFade());
    }
  }

  @Builder
  ToastOverlay() {
    Column() {
      ForEach(this.store.toasts, (toast: ToastMessage) => {
        Text(toast.text)
          .fontSize(KotoliaTheme.bodySmall)
          .fontColor(Color.White)
          .textAlign(TextAlign.Center)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .padding({ left: 16, right: 16, top: 10, bottom: 10 })
          .backgroundColor(toast.type === 'error' ? '#CCB3261E' :
            (toast.type === 'success' ? '#CC1B6E3A' : '#CC333333'))
          .borderRadius(20)
          .margin({ top: KotoliaTheme.spacingXs })
          .onClick(() => { this.store.dismissToast(toast.id); })
      }, (toast: ToastMessage) => toast.id)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.End)
    .alignItems(HorizontalAlign.Center)
    .padding({ bottom: 120, left: 24, right: 24 })
    .hitTestBehavior(HitTestMode.Transparent)
  }

  @Builder
  NavItem(icon: Resource, labelKey: string, tab: MainTab) {
    Column() {
      Stack() {
        if (this.store.currentTab === tab) {
          Column()
            .width(64)
            .height(32)
            .borderRadius(16)
            .backgroundColor(KotoliaTheme.secondaryContainer)
        }
        SymbolGlyph(icon)
          .fontSize(KotoliaTheme.iconMedium)
          .fontColor([this.store.currentTab === tab ?
            KotoliaTheme.onSecondaryContainer : KotoliaTheme.tabInactive])
      }
      .width(64)
      .height(32)

      Text(I18n.text(this.store.currentLanguage, labelKey))
        .fontSize(12)
        .fontWeight(this.store.currentTab === tab ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.store.currentTab === tab ?
          KotoliaTheme.onSecondaryContainer : KotoliaTheme.tabInactive)
        .margin({ top: KotoliaTheme.spacingXs })
    }
    .layoutWeight(1)
    .height(64)
    .justifyContent(FlexAlign.Center)
    .accessibilityGroup(true)
    .accessibilityText(I18n.text(this.store.currentLanguage, labelKey))
    .accessibilityDescription(I18n.text(this.store.currentLanguage, labelKey))
    .onClick(() => this.store.setTab(tab))
  }

  @Builder
  BottomBar() {
    Row() {
      Row() {
        this.NavItem($r('sys.symbol.compass'), 'explore', MainTab.Explore)
        this.NavItem($r('sys.symbol.video'), 'library', MainTab.Library)
        this.NavItem($r('sys.symbol.gearshape'), 'settings', MainTab.Settings)
      }
      .constraintSize({ maxWidth: 440 })
      .height(64)
      .borderRadius(32)
      .backgroundColor(KotoliaTheme.bottomBarBg)
      .backgroundBlurStyle(BlurStyle.Thick)
      .shadow({ radius: 24, color: '#22000000', offsetY: 8 })
      .clip(true)
    }
    .width('100%')
    .padding({ left: 24, right: 24, top: 8, bottom: 8 })
    .justifyContent(FlexAlign.Center)
  }
}

