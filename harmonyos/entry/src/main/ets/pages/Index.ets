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
import { CloudSettingsPage } from './CloudSettingsPage';
import { BrowsingSettingsPage } from './BrowsingSettingsPage';
import { DownloadsPage } from './DownloadsPage';
import { DiagnosticsPage } from './DiagnosticsPage';
import { AboutPage } from './AboutPage';

@Entry
@ComponentV2
struct Index {
  @Local store: LibraryStore = new LibraryStore();
  @Local bottomInset: number = 0;

  aboutToAppear(): void {
    this.bottomInset = Number(AppStorage.get<number>('bottomInset') ?? 0);
    this.store.initPreferences(getContext(this));
    this.store.loadLibrary();
    this.store.loadModels();
    this.store.loadCloudProfiles();
  }

  onBackPress(): boolean {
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
            ExplorePage({ store: this.store })
          } else if (this.store.currentTab === MainTab.Library) {
            LibraryPage({ store: this.store })
          } else if (this.store.currentTab === MainTab.Settings) {
            SettingsPage({ store: this.store })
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
        BrowserPage({ store: this.store })
      }

      // Playback stays on top of every other surface.
      if (this.store.isPlaybackVisible) {
        PlaybackPage({ store: this.store })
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
      AppearanceSettingsPage({ store: this.store })
    } else if (this.store.currentSettingsPage === SettingsPageType.Playback) {
      PlaybackSettingsPage({ store: this.store })
    } else if (this.store.currentSettingsPage === SettingsPageType.Subtitles) {
      SubtitleSettingsPage({ store: this.store })
    } else if (this.store.currentSettingsPage === SettingsPageType.Translation) {
      TranslationSettingsPage({ store: this.store })
    } else if (this.store.currentSettingsPage === SettingsPageType.Models) {
      ModelSettingsPage({ store: this.store })
    } else if (this.store.currentSettingsPage === SettingsPageType.Cloud) {
      CloudSettingsPage({ store: this.store })
    } else if (this.store.currentSettingsPage === SettingsPageType.Browsing) {
      BrowsingSettingsPage({ store: this.store })
    } else if (this.store.currentSettingsPage === SettingsPageType.Downloads) {
      DownloadsPage({ store: this.store })
    } else if (this.store.currentSettingsPage === SettingsPageType.Diagnostics) {
      DiagnosticsPage({ store: this.store })
    } else if (this.store.currentSettingsPage === SettingsPageType.About) {
      AboutPage({ store: this.store })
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
  BottomBar() {
    Row() {
      // Explore tab
      Column() {
        Image($r('sys.media.ohos_ic_public_search_filled'))
          .width(KotoliaTheme.iconMedium)
          .height(KotoliaTheme.iconMedium)
          .fillColor(this.store.currentTab === MainTab.Explore ?
            KotoliaTheme.tabActive : KotoliaTheme.tabInactive)
        Text(I18n.text(this.store.currentLanguage, 'explore'))
          .fontSize(KotoliaTheme.caption)
          .fontColor(this.store.currentTab === MainTab.Explore ?
            KotoliaTheme.tabActive : KotoliaTheme.tabInactive)
          .margin({ top: KotoliaTheme.spacingXs })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .onClick(() => this.store.setTab(MainTab.Explore))

      // Library tab
      Column() {
        Image($r('sys.media.ohos_ic_public_video'))
          .width(KotoliaTheme.iconMedium)
          .height(KotoliaTheme.iconMedium)
          .fillColor(this.store.currentTab === MainTab.Library ?
            KotoliaTheme.tabActive : KotoliaTheme.tabInactive)
        Text(I18n.text(this.store.currentLanguage, 'library'))
          .fontSize(KotoliaTheme.caption)
          .fontColor(this.store.currentTab === MainTab.Library ?
            KotoliaTheme.tabActive : KotoliaTheme.tabInactive)
          .margin({ top: KotoliaTheme.spacingXs })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .onClick(() => this.store.setTab(MainTab.Library))

      // Settings tab
      Column() {
        Image($r('sys.media.ohos_ic_public_more'))
          .width(KotoliaTheme.iconMedium)
          .height(KotoliaTheme.iconMedium)
          .fillColor(this.store.currentTab === MainTab.Settings ?
            KotoliaTheme.tabActive : KotoliaTheme.tabInactive)
        Text(I18n.text(this.store.currentLanguage, 'settings'))
          .fontSize(KotoliaTheme.caption)
          .fontColor(this.store.currentTab === MainTab.Settings ?
            KotoliaTheme.tabActive : KotoliaTheme.tabInactive)
          .margin({ top: KotoliaTheme.spacingXs })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)
      .onClick(() => this.store.setTab(MainTab.Settings))
    }
    .width('100%')
    .height(KotoliaTheme.tabHeight)
    .backgroundColor(KotoliaTheme.bottomBarBg)
    .border({ width: { top: 1 }, color: KotoliaTheme.divider })
  }
}