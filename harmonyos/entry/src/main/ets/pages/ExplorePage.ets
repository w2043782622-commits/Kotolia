// ExplorePage - Browser explore home page
// Matches Android Explore.kt architecture

import { LibraryStore } from '../model/LibraryStore';
import { Bookmark, PlayHistoryEntry } from '../model/DataTypes';
import { KotoliaTheme, SearchEngine } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, EmptyState } from '../common/Components';
import { WebAddress } from '../common/Format';

@ComponentV2
export struct ExplorePage {
  @Require @Param store: LibraryStore;
  @Local urlInput: string = '';
  @Local searchInput: string = '';

  build() {
    Column() {
      // Page header
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'explore') })

      // Search bar
      Row() {
        Image($r('sys.media.ohos_ic_public_search_filled'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textHint)
          .margin({ right: KotoliaTheme.spacingSm })
        TextInput({ placeholder: I18n.text(this.store.currentLanguage, 'searchWeb'), text: this.searchInput })
          .layoutWeight(1)
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textPrimary)
          .placeholderColor(KotoliaTheme.textHint)
          .backgroundColor(Color.Transparent)
          .onChange((value: string) => { this.searchInput = value; })
        Button(I18n.text(this.store.currentLanguage, 'search'))
          .fontSize(KotoliaTheme.bodySmall)
          .fontColor(Color.White)
          .backgroundColor(KotoliaTheme.primary)
          .borderRadius(KotoliaTheme.cardRadiusSmall)
          .height(32)
          .onClick(() => {
            const url = WebAddress.searchUrl(this.searchInput,
              this.store.preferences.defaultSearchEngine);
            this.getUIContext().getFocusController().clearFocus();
            this.store.showBrowser(url);
          })
      }
      .width('100%')
      .padding({
        left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
        top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm
      })
      .alignItems(VerticalAlign.Center)

      // URL input
      Row() {
        TextInput({ placeholder: I18n.text(this.store.currentLanguage, 'urlPlaceholder'), text: this.urlInput })
          .layoutWeight(1)
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textPrimary)
          .placeholderColor(KotoliaTheme.textHint)
          .backgroundColor(KotoliaTheme.surface)
          .borderRadius(KotoliaTheme.cardRadiusSmall)
          .onChange((value: string) => { this.urlInput = value; })
        Button(I18n.text(this.store.currentLanguage, 'go'))
          .fontSize(KotoliaTheme.bodySmall)
          .fontColor(Color.White)
          .backgroundColor(KotoliaTheme.primary)
          .borderRadius(KotoliaTheme.cardRadiusSmall)
          .height(32)
          .margin({ left: KotoliaTheme.spacingSm })
          .onClick(() => {
            if (this.urlInput) {
              const url = WebAddress.normalize(this.urlInput);
              if (WebAddress.isValid(url)) {
                this.getUIContext().getFocusController().clearFocus();
                this.store.showBrowser(url);
              } else {
                this.store.showToast('Invalid URL', 'error');
              }
            }
          })
      }
      .width('100%')
      .padding({
        left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
        top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm
      })
      .alignItems(VerticalAlign.Center)

      // Quick access section
      if (this.store.bookmarks.length > 0 || this.store.playHistory.length > 0) {
        // Bookmarks
        if (this.store.bookmarks.length > 0) {
          Column() {
            Text(I18n.text(this.store.currentLanguage, 'bookmarks'))
              .fontSize(KotoliaTheme.titleSmall)
              .fontWeight(FontWeight.Medium)
              .fontColor(KotoliaTheme.textPrimary)
              .padding({ left: KotoliaTheme.spacingLg, bottom: KotoliaTheme.spacingSm })

            Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
              ForEach(this.store.bookmarks.slice(0, 8), (bookmark: Bookmark) => {
                Column() {
                  Column() {
                    Image($r('sys.media.ohos_ic_public_web'))
                      .width(KotoliaTheme.iconMedium)
                      .height(KotoliaTheme.iconMedium)
                      .fillColor(KotoliaTheme.primary)
                  }
                  .width(48)
                  .height(48)
                  .backgroundColor(KotoliaTheme.surface)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .justifyContent(FlexAlign.Center)

                  Text(bookmark.title)
                    .fontSize(KotoliaTheme.caption)
                    .fontColor(KotoliaTheme.textPrimary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width(64)
                    .margin({ top: KotoliaTheme.spacingXs })
                }
                .width(72)
                .margin({ right: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
                .onClick(() => { this.store.showBrowser(bookmark.url); })
              }, (bookmark: Bookmark) => bookmark.id)
            }
            .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
          }
          .margin({ top: KotoliaTheme.spacingLg })
        }

        // Recently played
        if (this.store.playHistory.length > 0) {
          Column() {
            Text(I18n.text(this.store.currentLanguage, 'recentlyPlayed'))
              .fontSize(KotoliaTheme.titleSmall)
              .fontWeight(FontWeight.Medium)
              .fontColor(KotoliaTheme.textPrimary)
              .padding({ left: KotoliaTheme.spacingLg, bottom: KotoliaTheme.spacingSm })

            Scroll() {
              Row() {
                ForEach(this.store.playHistory.slice(0, 10), (entry: PlayHistoryEntry) => {
                  Column() {
                    Column() {
                      Image($r('sys.media.ohos_ic_public_video'))
                        .width(KotoliaTheme.iconMedium)
                        .height(KotoliaTheme.iconMedium)
                        .fillColor(KotoliaTheme.primary)
                    }
                    .width(80)
                    .height(45)
                    .backgroundColor(KotoliaTheme.surface)
                    .borderRadius(KotoliaTheme.thumbnailRadius)
                    .justifyContent(FlexAlign.Center)

                    Text(entry.videoTitle)
                      .fontSize(KotoliaTheme.caption)
                      .fontColor(KotoliaTheme.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width(80)
                      .margin({ top: KotoliaTheme.spacingXs })
                  }
                  .width(80)
                  .margin({ right: KotoliaTheme.spacingSm })
                  .onClick(() => { this.store.startPlayback(entry.videoId); })
                }, (entry: PlayHistoryEntry) => entry.id)
              }
            }
            .scrollable(ScrollDirection.Horizontal)
              .edgeEffect(EdgeEffect.Spring)
            .scrollBar(BarState.Off)
            .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
          }
          .margin({ top: KotoliaTheme.spacingLg })
        }
      } else {
        // Empty state with logo and quick actions
        EmptyState({
          title: I18n.text(this.store.currentLanguage, 'exploreWeb'),
          hint: 'Enter a URL or search to browse web videos with bilingual subtitles',
          iconResource: $r('sys.media.ohos_ic_public_web')
        }) {
          Column() {
            Button(I18n.text(this.store.currentLanguage, 'openVideoLink'))
              .fontSize(KotoliaTheme.bodyMedium)
              .fontColor(Color.White)
              .backgroundColor(KotoliaTheme.primary)
              .borderRadius(KotoliaTheme.cardRadiusSmall)
              .padding({
                left: KotoliaTheme.spacingXl, right: KotoliaTheme.spacingXl,
                top: KotoliaTheme.spacingMd, bottom: KotoliaTheme.spacingMd
              })
              .onClick(() => {
                if (this.urlInput) {
                  const url = WebAddress.normalize(this.urlInput);
                  if (WebAddress.isValid(url)) {
                    this.store.showBrowser(url);
                  }
                }
              })
          }
        }
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }
}