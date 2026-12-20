// LibraryPage - Media library main page
// Matches Android Library.kt + Home.kt architecture

import { LibraryStore } from '../model/LibraryStore';
import { VideoItem } from '../model/DataTypes';
import { KotoliaTheme } from '../common/Theme';
import { PageHeader, EmptyState, GroupCard, Chip, ProgressIndicator } from '../common/Components';
import { Format } from '../common/Format';
import { I18n } from '../common/I18n';
import { VideoThumbnail } from '../common/VideoThumbnail';
import { photoAccessHelper } from '@kit.MediaLibraryKit';

@ComponentV2
export struct LibraryPage {
  @Require @Param store: LibraryStore;
  @Local showImportDialog: boolean = false;
  @Local showFilterSheet: boolean = false;

  private openPicker(): void {
    const options = new photoAccessHelper.PhotoSelectOptions();
    options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.VIDEO_TYPE;
    options.maxSelectNumber = 1;
    const videoPicker = new photoAccessHelper.PhotoViewPicker();
    videoPicker.select(options).then((result: photoAccessHelper.PhotoSelectResult) => {
      if (result.photoUris.length > 0) {
        this.store.importVideo(result.photoUris[0]);
      }
    }).catch(() => {
      this.store.showToast('Import cancelled', 'info');
    });
  }

  build() {
    Column() {
      // Page header
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'library'), subtitle: this.getSubtitle() })

      // Collection filters
      Row() {
        Chip({ label: I18n.text(this.store.currentLanguage, 'all'), isSelected: this.store.collectionFilter === 'all',
          onTap: () => { this.store.collectionFilter = 'all'; } })
        Chip({ label: I18n.text(this.store.currentLanguage, 'favorites'), isSelected: this.store.collectionFilter === 'favorites',
          onTap: () => { this.store.collectionFilter = 'favorites'; } })
        Chip({ label: I18n.text(this.store.currentLanguage, 'uncategorized'), isSelected: this.store.collectionFilter === 'uncategorized',
          onTap: () => { this.store.collectionFilter = 'uncategorized'; } })
      }
      .width('100%')
      .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
      .margin({ top: KotoliaTheme.spacingSm })

      // Search bar
      Row() {
        Image($r('sys.media.ohos_ic_public_search_filled'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textHint)
          .margin({ right: KotoliaTheme.spacingSm })
        TextInput({ placeholder: I18n.text(this.store.currentLanguage, 'searchVideos'), text: this.store.searchQuery })
          .layoutWeight(1)
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textPrimary)
          .placeholderColor(KotoliaTheme.textHint)
          .backgroundColor(Color.Transparent)
          .onChange((value: string) => { this.store.searchQuery = value; })
      }
      .width('100%')
      .padding({
        left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
        top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm
      })
      .alignItems(VerticalAlign.Center)

      // Import progress
      if (this.store.isImporting && this.store.importStatus) {
        ProgressIndicator({
          label: this.store.importStatus.message,
          progress: this.store.importStatus.progress
        })
        .margin({ top: KotoliaTheme.spacingSm })
      }

      // Content
      if (this.getFilteredVideos().length === 0) {
        // Empty state
        EmptyState({
          title: I18n.text(this.store.currentLanguage, 'noVideos'),
          hint: I18n.text(this.store.currentLanguage, 'importHint'),
          iconResource: $r('sys.media.ohos_ic_public_video')
        }) {
          Button(I18n.text(this.store.currentLanguage, 'openVideo'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(Color.White)
            .backgroundColor(KotoliaTheme.primary)
            .borderRadius(KotoliaTheme.cardRadiusSmall)
            .padding({
              left: KotoliaTheme.spacingXl, right: KotoliaTheme.spacingXl,
              top: KotoliaTheme.spacingMd, bottom: KotoliaTheme.spacingMd
            })
            .onClick(() => { this.openPicker(); })
        }
      } else {
        // Continue watching row
        if (this.getContinueWatching().length > 0) {
          this.ContinueWatchingSection()
        }

        // Video grid
        this.VideoGrid()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }

  private getSubtitle(): string {
    const count = this.getFilteredVideos().length;
    return I18n.videos(this.store.currentLanguage, count);
  }

  private getFilteredVideos(): VideoItem[] {
    let videos = this.store.videos;
    if (this.store.collectionFilter === 'favorites') {
      videos = videos.filter(v => v.isFavorite);
    } else if (this.store.collectionFilter === 'uncategorized') {
      videos = videos.filter(v => !v.seriesId && !v.folderId);
    }
    if (this.store.searchQuery) {
      const query = this.store.searchQuery.toLowerCase();
      videos = videos.filter(v => v.title.toLowerCase().includes(query));
    }
    return videos;
  }

  private getContinueWatching(): VideoItem[] {
    return this.store.videos
      .filter(v => v.lastPlayedPositionMs > 0 &&
              v.lastPlayedPositionMs < v.durationMs * 0.95)
      .sort((a, b) => b.lastPlayedTimestamp - a.lastPlayedTimestamp)
      .slice(0, 10);
  }

  @Builder
  ContinueWatchingSection() {
    Column() {
      Text('Continue Watching')
        .fontSize(KotoliaTheme.titleSmall)
        .fontWeight(FontWeight.Medium)
        .fontColor(KotoliaTheme.textPrimary)
        .padding({ left: KotoliaTheme.spacingLg, bottom: KotoliaTheme.spacingSm })

      Scroll() {
        Row() {
          ForEach(this.getContinueWatching(), (video: VideoItem) => {
            this.VideoCard(video, true)
          }, (video: VideoItem) => video.id)
        }
        .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
    }
    .margin({ top: KotoliaTheme.spacingSm })
  }

  @Builder
  VideoGrid() {
    Scroll() {
      Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.Start }) {
        ForEach(this.getFilteredVideos(), (video: VideoItem) => {
          this.VideoCard(video, false)
        }, (video: VideoItem) => video.id)
      }
      .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
    }
    .scrollable(ScrollDirection.Vertical)
    .scrollBar(BarState.Auto)
    .layoutWeight(1)
  }

  @Builder
  VideoCard(video: VideoItem, isContinueWatching: boolean) {
    Column() {
      // Thumbnail
      Stack() {
        if (video.thumbnailUri) {
          Image(video.thumbnailUri)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Cover)
            .borderRadius(KotoliaTheme.thumbnailRadius)
        } else {
          VideoThumbnail({ uri: this.store.resolveMediaUri(video.uri) })
        }

        // Duration badge
        Text(Format.clock(video.durationMs))
          .fontSize(KotoliaTheme.caption)
          .fontColor(Color.White)
          .backgroundColor(KotoliaTheme.overlayBg)
          .borderRadius(4)
          .padding({ left: 4, right: 4, top: 2, bottom: 2 })
          .position({ x: '70%', y: '70%' })

        // Progress bar for continue watching
        if (isContinueWatching && video.lastPlayedPositionMs > 0) {
          Progress({
            value: video.lastPlayedPositionMs,
            total: video.durationMs,
            type: ProgressType.Linear
          })
          .color(KotoliaTheme.primary)
          .backgroundColor(KotoliaTheme.overlayBg)
          .width('100%')
          .height(2)
          .position({ x: 0, y: '95%' })
        }
      }
      .width(isContinueWatching ? 160 : '100%')
      .aspectRatio(16 / 9)

      // Title
      Text(video.title)
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textPrimary)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: KotoliaTheme.spacingXs })
        .width(isContinueWatching ? 160 : '100%')

      // Episode info
      if (video.episodeNumber) {
        Text(I18n.episode(this.store.currentLanguage, video.episodeNumber))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textSecondary)
          .margin({ top: 2 })
      }

      // Subtitle indicator
      if (video.hasSubtitles) {
        Row() {
          Text('CC')
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.primary)
            .fontWeight(FontWeight.Medium)
        }
        .margin({ top: 2 })
      }
    }
    .width(isContinueWatching ? 160 : '100%')
    .margin({
      left: 0,
      right: isContinueWatching ? KotoliaTheme.spacingMd : 0,
      bottom: KotoliaTheme.spacingLg
    })
    .onClick(() => {
      this.store.startPlayback(video.id);
    })
  }
}