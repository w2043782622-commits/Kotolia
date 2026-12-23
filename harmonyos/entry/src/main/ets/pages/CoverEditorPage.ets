// CoverEditorPage - Video cover image editor

import { LibraryStore } from '../model/LibraryStore';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, GroupCard } from '../common/Components';
import { picker } from '@kit.CoreFileKit';

@ComponentV2
export struct CoverEditorPage {
  @Require @Param store: LibraryStore;
  @Param videoId: string = '';
  @Param onBack: () => void = () => {};

  private currentCoverUri(): string {
    const video = this.store.videos.find(v => v.id === this.videoId);
    return video?.coverUri ?? '';
  }

  private pickPhoto(): void {
    const photoPicker = new picker.PhotoViewPicker();
    photoPicker.select({
      maxSelectNumber: 1,
      MIMEType: picker.PhotoViewMIMETypes.IMAGE_TYPE
    }).then((result: picker.PhotoSelectResult) => {
      if (result.photoUris.length === 0) return;
      this.store.setCoverFromFile(this.videoId, result.photoUris[0]).then((ok: boolean) => {
        this.store.showToast(ok ? 'Cover saved' : 'Cover failed',
          ok ? 'success' : 'error');
      });
    }).catch(() => {
      this.store.showToast('Cover failed', 'error');
    });
  }

  private captureFrame(): void {
    const sameVideo = this.store.currentVideoId === this.videoId;
    const position = sameVideo ? this.store.playbackPositionMs : 0;
    this.store.captureCoverAt(this.videoId, position).then((ok: boolean) => {
      this.store.showToast(ok ? 'Cover saved' : 'Cover failed',
        ok ? 'success' : 'error');
    });
  }

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'cover'), showBack: true,
        onBack: () => { this.onBack(); } })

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
              .onClick(() => { this.pickPhoto(); })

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
              .onClick(() => { this.captureFrame(); })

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
                this.store.removeCover(this.videoId);
                this.store.showToast('Cover removed', 'info');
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