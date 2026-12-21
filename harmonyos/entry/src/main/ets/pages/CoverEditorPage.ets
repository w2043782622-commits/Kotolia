// CoverEditorPage - Video cover image editor

import { LibraryStore } from '../model/LibraryStore';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, GroupCard } from '../common/Components';

@ComponentV2
export struct CoverEditorPage {
  @Require @Param store: LibraryStore;
  @Local videoId: string = '';

  private currentCoverUri(): string {
    const video = this.store.videos.find(v => v.id === this.videoId);
    return video?.coverUri ?? '';
  }

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'cover'), showBack: true,
        onBack: () => { /* Navigate back */ } })

      Scroll() {
        Column() {
          // Current cover
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'currentCover') }) {
            Column() {
              if (this.currentCoverUri()) {
                Image(this.currentCoverUri())
                  .width('100%')
                  .height(180)
                  .objectFit(ImageFit.Cover)
                  .borderRadius(KotoliaTheme.thumbnailRadius)
              } else {
                Column() {
                  Image($r('sys.media.ohos_ic_public_video'))
                    .width(KotoliaTheme.iconLarge)
                    .height(KotoliaTheme.iconLarge)
                    .fillColor(KotoliaTheme.textHint)
                  Text(I18n.text(this.store.currentLanguage, 'noCover'))
                    .fontSize(KotoliaTheme.bodySmall)
                    .fontColor(KotoliaTheme.textSecondary)
                    .margin({ top: KotoliaTheme.spacingSm })
                }
                .width('100%')
                .height(180)
                .backgroundColor(KotoliaTheme.surface)
                .borderRadius(KotoliaTheme.thumbnailRadius)
                .justifyContent(FlexAlign.Center)
              }
            }
          }

          // Actions
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'actions') }) {
            Column() {
              // Select from photos
              Row() {
                Image($r('sys.media.ohos_ic_public_albums'))
                  .width(KotoliaTheme.iconMedium)
                  .height(KotoliaTheme.iconMedium)
                  .fillColor(KotoliaTheme.primary)
                  .margin({ right: KotoliaTheme.spacingMd })
                Text(I18n.text(this.store.currentLanguage, 'selectFromPhotos'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .onClick(() => { /* Open photo picker */ })

              // Use current video frame
              Row() {
                Image($r('sys.media.ohos_ic_public_video'))
                  .width(KotoliaTheme.iconMedium)
                  .height(KotoliaTheme.iconMedium)
                  .fillColor(KotoliaTheme.primary)
                  .margin({ right: KotoliaTheme.spacingMd })
                Text(I18n.text(this.store.currentLanguage, 'useCurrentFrame'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .onClick(() => { /* Capture current frame */ })

              // Remove cover
              Row() {
                Image($r('sys.media.ohos_ic_public_remove_filled'))
                  .width(KotoliaTheme.iconMedium)
                  .height(KotoliaTheme.iconMedium)
                  .fillColor(KotoliaTheme.error)
                  .margin({ right: KotoliaTheme.spacingMd })
                Text(I18n.text(this.store.currentLanguage, 'removeCover'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.error)
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .onClick(() => {
                const video = this.store.videos.find(v => v.id === this.videoId);
                if (video) {
                  video.coverUri = undefined;
                  this.store.showToast('Cover removed', 'info');
                }
              })
            }
          }
        }
        .padding({ bottom: KotoliaTheme.spacingXxl })
      }
      .scrollable(ScrollDirection.Vertical)
        .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }
}