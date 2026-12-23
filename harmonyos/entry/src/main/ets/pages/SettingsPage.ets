// SettingsPage - Settings main page with navigation to sub-pages
// Matches Android Settings.kt architecture

import { LibraryStore } from '../model/LibraryStore';
import { TaskInfo } from '../model/DataTypes';
import { KotoliaTheme, SettingsPage as SettingsPageType } from '../common/Theme';
import { PageHeader, GroupCard, SwitchRow, SectionDivider } from '../common/Components';
import { Format } from '../common/Format';
import { I18n } from '../common/I18n';

@ComponentV2
export struct SettingsPage {
  @Require @Param store: LibraryStore;

  build() {
    Column() {
      // Page header
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'settings') })

      // Active tasks summary
      if (this.store.activeTasks.length > 0) {
        this.ActiveTasksSection()
      }

      Scroll() {
        Column() {
          // Appearance
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'appearance'), I18n.text(this.store.currentLanguage, 'appearanceDesc'),
            $r('sys.media.ohos_ic_public_more'),
            () => { this.store.showSettings(SettingsPageType.Appearance); })

          // Playback
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'playback'), I18n.text(this.store.currentLanguage, 'playbackDesc'),
            $r('sys.media.ohos_ic_public_video'),
            () => { this.store.showSettings(SettingsPageType.Playback); })

          // Subtitles
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'subtitles'), I18n.text(this.store.currentLanguage, 'subtitlesDesc'),
            $r('sys.media.ohos_ic_public_text'),
            () => { this.store.showSettings(SettingsPageType.Subtitles); })

          // Translation
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'translation'), I18n.text(this.store.currentLanguage, 'translationDesc'),
            $r('sys.media.ohos_ic_public_translate_c2e'),
            () => { this.store.showSettings(SettingsPageType.Translation); })

          SectionDivider({ label: I18n.text(this.store.currentLanguage, 'aiModels') })

          // Models & Services
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'models'), I18n.text(this.store.currentLanguage, 'modelsDesc'),
            $r('sys.media.ohos_ic_public_arrow_down'),
            () => { this.store.showSettings(SettingsPageType.Models); })

          // Cloud Translation
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'cloud'),
            this.store.cloudProfiles.length > 0 ?
              `${this.store.cloudProfiles.length} services configured` :
              I18n.text(this.store.currentLanguage, 'cloudDesc'),
            $r('sys.media.ohos_ic_public_web'),
            () => { this.store.showSettings(SettingsPageType.Cloud); })

          SectionDivider({ label: I18n.text(this.store.currentLanguage, 'browser') })

          // Browsing
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'browsing'), I18n.text(this.store.currentLanguage, 'browsingDesc'),
            $r('sys.media.ohos_ic_public_web'),
            () => { this.store.showSettings(SettingsPageType.Browsing); })

          // Downloads
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'downloads'), I18n.text(this.store.currentLanguage, 'downloadsDesc'),
            $r('sys.media.ohos_ic_public_arrow_down'),
            () => { this.store.showSettings(SettingsPageType.Downloads); })

          // Media servers (NAS)
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'mediaServers'),
            this.store.serverProfiles.length > 0 ?
              `${this.store.serverProfiles.length} servers configured` :
              I18n.text(this.store.currentLanguage, 'mediaServersDesc'),
            $r('sys.media.ohos_ic_public_web'),
            () => { this.store.showSettings(SettingsPageType.MediaServers); })

          SectionDivider({ label: I18n.text(this.store.currentLanguage, 'system') })

          // Diagnostics
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'diagnostics'), I18n.text(this.store.currentLanguage, 'diagnosticsDesc'),
            $r('sys.media.ohos_ic_public_text'),
            () => { this.store.showSettings(SettingsPageType.Diagnostics); })

          // About
          this.SettingsItem(I18n.text(this.store.currentLanguage, 'about'), I18n.text(this.store.currentLanguage, 'aboutDesc'),
            $r('sys.media.ohos_ic_public_text'),
            () => { this.store.showSettings(SettingsPageType.About); })
        }
        .padding({ bottom: KotoliaTheme.spacingXxl })
      }
      .scrollable(ScrollDirection.Vertical)
        .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Auto)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }

  @Builder
  SettingsItem(title: string, description: string, icon: Resource, onTap: () => void) {
    Row() {
      Image(icon)
        .width(KotoliaTheme.iconMedium)
        .height(KotoliaTheme.iconMedium)
        .fillColor(KotoliaTheme.primary)
        .margin({ right: KotoliaTheme.spacingMd })

      Column() {
        Text(title)
          .fontSize(KotoliaTheme.bodyLarge)
          .fontColor(KotoliaTheme.textPrimary)
          .fontWeight(FontWeight.Medium)
        Text(description)
          .fontSize(KotoliaTheme.bodySmall)
          .fontColor(KotoliaTheme.textSecondary)
          .margin({ top: 2 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Image($r('sys.media.ohos_ic_public_arrow_right'))
        .width(KotoliaTheme.iconSmall)
        .height(KotoliaTheme.iconSmall)
        .fillColor(KotoliaTheme.textHint)
    }
    .width('100%')
    .padding({
      left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingMd, bottom: KotoliaTheme.spacingMd
    })
    .alignItems(VerticalAlign.Center)
    .accessibilityGroup(true)
    .accessibilityText(title)
    .accessibilityDescription(title)
    .onClick(onTap)
  }

  @Builder
  ActiveTasksSection() {
    Column() {
      Text(I18n.text(this.store.currentLanguage, 'activeTasks'))
        .fontSize(KotoliaTheme.titleSmall)
        .fontWeight(FontWeight.Medium)
        .fontColor(KotoliaTheme.textPrimary)
        .padding({ left: KotoliaTheme.spacingLg, bottom: KotoliaTheme.spacingSm })

      ForEach(this.store.activeTasks, (task: TaskInfo) => {
        Row() {
          Column() {
            Text(task.title)
              .fontSize(KotoliaTheme.bodyMedium)
              .fontColor(KotoliaTheme.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(task.status)
              .fontSize(KotoliaTheme.caption)
              .fontColor(KotoliaTheme.textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Progress({ value: task.progress, total: 100, type: ProgressType.Linear })
            .color(KotoliaTheme.primary)
            .width(80)
            .height(KotoliaTheme.progressHeight)
        }
        .width('100%')
        .padding({
          left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
          top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm
        })
        .alignItems(VerticalAlign.Center)
      }, (task: TaskInfo) => task.id)
    }
    .margin({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
  }
}
