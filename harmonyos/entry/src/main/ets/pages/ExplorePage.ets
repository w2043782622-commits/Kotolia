// ExplorePage - Browser explore home page
// Matches Android Explore.kt architecture

import { LibraryStore } from '../model/LibraryStore';
import { Bookmark, BookmarkFolder, BrowseHistoryEntry, PlayHistoryEntry } from '../model/DataTypes';
import { KotoliaTheme, SearchEngine } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, EmptyState } from '../common/Components';
import { WebAddress } from '../common/Format';

const UNFILED_FOLDER: string = '__unfiled';

interface FolderCardModel {
  id: string;
  name: string;
  count: number;
}

@ComponentV2
export struct ExplorePage {
  @Require @Param store: LibraryStore;
  @Local urlInput: string = '';
  @Local searchInput: string = '';
  @Local selectedFolderId: string = '';
  @Local deleteTargetId: string = '';
  @Local deleteTargetTitle: string = '';

  private filteredBookmarks(): Bookmark[] {
    if (this.selectedFolderId === '') return this.store.bookmarks;
    if (this.selectedFolderId === UNFILED_FOLDER) {
      return this.store.bookmarks.filter((b: Bookmark) => b.folderId === undefined || b.folderId === '');
    }
    return this.store.bookmarks.filter((b: Bookmark) => b.folderId === this.selectedFolderId);
  }

  private countInFolder(folderId: string): number {
    return this.store.bookmarks.filter((b: Bookmark) => b.folderId === folderId).length;
  }

  private unfiledCount(): number {
    return this.store.bookmarks.filter(
      (b: Bookmark) => b.folderId === undefined || b.folderId === '').length;
  }

  private closeDelete(): void {
    this.deleteTargetId = '';
    this.deleteTargetTitle = '';
  }

  private faviconOf(url: string): string {
    const scheme = url.indexOf('://');
    if (scheme < 0) return '';
    const rest = url.substring(scheme + 3);
    let end = rest.length;
    const stops = ['/', '?', '#'];
    for (let i = 0; i < stops.length; i++) {
      const at = rest.indexOf(stops[i]);
      if (at >= 0 && at < end) end = at;
    }
    if (end === 0) return '';
    return url.substring(0, scheme + 3) + rest.substring(0, end) + '/favicon.ico';
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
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
            .height(48)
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
            .height(48)
            .constraintSize({ minWidth: 48 })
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
            .height(48)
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
            .height(48)
            .constraintSize({ minWidth: 48 })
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
        if (this.store.bookmarks.length > 0 || this.store.bookmarkFolders.length > 0 ||
            this.store.playHistory.length > 0 || this.store.browseHistory.length > 0) {
          // Bookmark folders
          if (this.store.bookmarkFolders.length > 0) {
            Column() {
              Text(I18n.text(this.store.currentLanguage, 'bookmarks'))
                .fontSize(KotoliaTheme.titleSmall)
                .fontWeight(FontWeight.Medium)
                .fontColor(KotoliaTheme.textPrimary)
                .padding({ left: KotoliaTheme.spacingLg, bottom: KotoliaTheme.spacingSm })

              Scroll() {
                Row() {
                this.FolderCard({ id: '', name: I18n.text(this.store.currentLanguage, 'all'),
                  count: this.store.bookmarks.length })
                ForEach(this.store.bookmarkFolders, (folder: BookmarkFolder) => {
                  this.FolderCard({ id: folder.id, name: folder.name,
                    count: this.countInFolder(folder.id) })
                }, (folder: BookmarkFolder) => folder.id)
                if (this.unfiledCount() > 0) {
                  this.FolderCard({ id: UNFILED_FOLDER,
                    name: I18n.text(this.store.currentLanguage, 'unfiled'),
                    count: this.unfiledCount() })
                }
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .edgeEffect(EdgeEffect.Spring)
              .scrollBar(BarState.Off)
              .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
            }
            .margin({ top: KotoliaTheme.spacingLg })
          }

          // Bookmarks (filtered by the selected folder)
          if (this.store.bookmarks.length > 0) {
            Column() {
              if (this.store.bookmarkFolders.length === 0) {
                Text(I18n.text(this.store.currentLanguage, 'bookmarks'))
                  .fontSize(KotoliaTheme.titleSmall)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .padding({ left: KotoliaTheme.spacingLg, bottom: KotoliaTheme.spacingSm })
              }

              if (this.filteredBookmarks().length === 0) {
                Text(I18n.text(this.store.currentLanguage, 'noBookmarks'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textHint)
                  .padding({ left: KotoliaTheme.spacingLg, bottom: KotoliaTheme.spacingSm })
              } else {
                Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
                  ForEach(this.filteredBookmarks().slice(0, 8), (bookmark: Bookmark) => {
                    Column() {
                      Column() {
                        Stack() {
                          Image($r('sys.media.ohos_ic_public_web'))
                            .width(KotoliaTheme.iconMedium)
                            .height(KotoliaTheme.iconMedium)
                            .fillColor(KotoliaTheme.primary)
                          if (this.faviconOf(bookmark.url) !== '') {
                            Image(this.faviconOf(bookmark.url))
                              .width(24)
                              .height(24)
                              .objectFit(ImageFit.Contain)
                          }
                        }
                        .width(KotoliaTheme.iconMedium)
                        .height(KotoliaTheme.iconMedium)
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
                    .accessibilityGroup(true)
                    .accessibilityText(bookmark.title)
                    .accessibilityDescription(bookmark.title)
                    .onClick(() => { this.store.showBrowser(bookmark.url); })
                    .gesture(LongPressGesture().onAction((event: GestureEvent) => {
                      this.deleteTargetId = bookmark.id;
                      this.deleteTargetTitle = bookmark.title;
                    }))
                  }, (bookmark: Bookmark) => bookmark.id)
                }
                .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
              }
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
                    .accessibilityGroup(true)
                    .accessibilityText(entry.videoTitle)
                    .accessibilityDescription(entry.videoTitle)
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
          // Browsing history
          if (this.store.browseHistory.length > 0) {
            Column() {
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'history'))
                  .fontSize(KotoliaTheme.titleSmall)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text(I18n.text(this.store.currentLanguage, 'clear'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
                  .height(48)
                  .constraintSize({ minWidth: 48 })
                  .textAlign(TextAlign.Center)
                  .padding({ left: KotoliaTheme.spacingSm, right: KotoliaTheme.spacingSm })
                  .onClick(() => { this.store.clearBrowseHistory(); })
              }
              .width('100%')
              .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
                         bottom: KotoliaTheme.spacingSm })

              ForEach(this.store.browseHistory.slice(0, 3), (entry: BrowseHistoryEntry) => {
                Row() {
                  Image($r('sys.media.ohos_ic_public_web'))
                    .width(KotoliaTheme.iconSmall)
                    .height(KotoliaTheme.iconSmall)
                    .fillColor(KotoliaTheme.textHint)
                    .margin({ right: KotoliaTheme.spacingSm })
                  Column() {
                    Text(entry.title)
                      .fontSize(KotoliaTheme.bodyMedium)
                      .fontColor(KotoliaTheme.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Text(entry.url)
                      .fontSize(KotoliaTheme.caption)
                      .fontColor(KotoliaTheme.textHint)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                }
                .width('100%')
                .height(56)
                .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
                .alignItems(VerticalAlign.Center)
                .accessibilityGroup(true)
                .accessibilityText(entry.title !== '' ? entry.title : entry.url)
                .accessibilityDescription(entry.title !== '' ? entry.title : entry.url)
                .onClick(() => { this.store.showBrowser(entry.url); })
              }, (entry: BrowseHistoryEntry) => entry.url)
            }
            .margin({ top: KotoliaTheme.spacingLg })
          }
        } else {
          // Empty state with logo and quick actions
          EmptyState({
            title: I18n.text(this.store.currentLanguage, 'exploreWeb'),
            hint: I18n.text(this.store.currentLanguage, 'exploreHint'),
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

      if (this.deleteTargetId !== '') {
        this.DeleteBookmarkSheet()
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  FolderCard(model: FolderCardModel) {
    Column() {
      Column() {
        Image($r('sys.media.ohos_ic_public_albums'))
          .width(KotoliaTheme.iconMedium)
          .height(KotoliaTheme.iconMedium)
          .fillColor(this.selectedFolderId === model.id ? Color.White : KotoliaTheme.primary)
      }
      .width(48)
      .height(48)
      .backgroundColor(this.selectedFolderId === model.id ?
        KotoliaTheme.primary : KotoliaTheme.surface)
      .borderRadius(KotoliaTheme.cardRadiusSmall)
      .justifyContent(FlexAlign.Center)

      Text(model.name)
        .fontSize(KotoliaTheme.caption)
        .fontColor(this.selectedFolderId === model.id ?
          KotoliaTheme.primary : KotoliaTheme.textPrimary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.Center)
        .width(72)
        .margin({ top: KotoliaTheme.spacingXs })

      Text(`${model.count}`)
        .fontSize(10)
        .fontColor(KotoliaTheme.textHint)
        .width(72)
        .textAlign(TextAlign.Center)
    }
    .width(80)
    .margin({ right: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
    .accessibilityGroup(true)
    .accessibilityText(model.name)
    .accessibilityDescription(model.name)
    .onClick(() => {
      this.selectedFolderId = this.selectedFolderId === model.id ? '' : model.id;
    })
  }

  @Builder
  DeleteBookmarkSheet() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => { this.closeDelete(); })

      Column() {
        Text(this.deleteTargetTitle)
          .fontSize(KotoliaTheme.titleSmall)
          .fontWeight(FontWeight.Medium)
          .fontColor(KotoliaTheme.textPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

        Text(I18n.text(this.store.currentLanguage, 'remove'))
          .fontSize(KotoliaTheme.bodyLarge)
          .fontColor(KotoliaTheme.error)
          .width('100%')
          .height(48)
          .padding({ top: 15, bottom: 15 })
          .onClick(() => {
            this.store.removeBookmark(this.deleteTargetId);
            this.closeDelete();
          })

        Text(I18n.text(this.store.currentLanguage, 'cancel'))
          .fontSize(KotoliaTheme.bodyLarge)
          .fontColor(KotoliaTheme.textSecondary)
          .width('100%')
          .height(48)
          .padding({ top: 15, bottom: 15 })
          .onClick(() => { this.closeDelete(); })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .backgroundColor(KotoliaTheme.cardBg)
      .borderRadius({ topLeft: 21, topRight: 21 })
      .padding({
        left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
        top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingXl
      })
    }
    .width('100%')
    .height('100%')
  }
}


