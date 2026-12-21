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
  @Local searching: boolean = false;
  @Local showAddMenu: boolean = false;
  @Local showSortMenu: boolean = false;
  @Local promptMode: number = 0;
  @Local promptText: string = '';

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
      // Page header with actions
      Row() {
        Text(I18n.text(this.store.currentLanguage, 'library'))
          .fontSize(31)
          .fontWeight(FontWeight.Bold)
          .fontColor(KotoliaTheme.textPrimary)
          .layoutWeight(1)
        Row() {
          Text('⇅')
            .fontSize(22)
            .fontColor(KotoliaTheme.textSecondary)
        }
        .width(44)
        .height(44)
        .justifyContent(FlexAlign.Center)
        .onClick(() => { this.showSortMenu = !this.showSortMenu; })
        Row() {
          Image($r('sys.media.ohos_ic_public_search_filled'))
            .width(24)
            .height(24)
            .fillColor(KotoliaTheme.textSecondary)
        }
        .width(44)
        .height(44)
        .justifyContent(FlexAlign.Center)
        .onClick(() => {
          this.searching = !this.searching;
          if (!this.searching) this.store.searchQuery = '';
        })
        Row() {
          Image($r('sys.media.ohos_ic_public_add'))
            .width(24)
            .height(24)
            .fillColor(KotoliaTheme.textSecondary)
        }
        .width(44)
        .height(44)
        .justifyContent(FlexAlign.Center)
        .onClick(() => { this.showAddMenu = !this.showAddMenu; })
      }
      .width('100%')
      .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
        top: KotoliaTheme.spacingMd, bottom: KotoliaTheme.spacingXs })
      .alignItems(VerticalAlign.Center)

      if (this.showSortMenu) {
        Column() {
          this.SortMenuItem(I18n.text(this.store.currentLanguage, 'sortAdded'), 'added')
          this.SortMenuItem(I18n.text(this.store.currentLanguage, 'sortPlayed'), 'played')
          this.SortMenuItem(I18n.text(this.store.currentLanguage, 'sortTitle'), 'title')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .backgroundColor(KotoliaTheme.cardBg)
        .borderRadius(KotoliaTheme.cardRadius)
        .padding(KotoliaTheme.spacingSm)
        .margin({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
      }

      if (this.showAddMenu) {
        Column() {
          this.AddMenuItem(I18n.text(this.store.currentLanguage, 'importVideo'), 'import')
          this.AddMenuItem(I18n.text(this.store.currentLanguage, 'newSeries'), 'series')
          this.AddMenuItem(I18n.text(this.store.currentLanguage, 'newFolder'), 'folder')
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
        .backgroundColor(KotoliaTheme.cardBg)
        .borderRadius(KotoliaTheme.cardRadius)
        .padding(KotoliaTheme.spacingSm)
        .margin({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
      }

      if (this.promptMode !== 0) {
        Row() {
          TextInput({ placeholder: this.promptMode === 1 ?
            I18n.text(this.store.currentLanguage, 'seriesName') :
            I18n.text(this.store.currentLanguage, 'folderName'), text: this.promptText })
            .layoutWeight(1)
            .onChange((value: string) => { this.promptText = value; })
          Text(I18n.text(this.store.currentLanguage, 'cancel'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.textSecondary)
            .margin({ left: KotoliaTheme.spacingMd })
            .onClick(() => { this.promptMode = 0; this.promptText = ''; })
          Text(I18n.text(this.store.currentLanguage, 'save'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.primary)
            .margin({ left: KotoliaTheme.spacingMd })
            .onClick(() => { this.submitPrompt(); })
        }
        .width('100%')
        .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
          top: KotoliaTheme.spacingXs, bottom: KotoliaTheme.spacingXs })
        .alignItems(VerticalAlign.Center)
      }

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

      // Search bar (opened from the header action)
      if (this.searching) {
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
          top: KotoliaTheme.spacingXs, bottom: KotoliaTheme.spacingXs
        })
        .alignItems(VerticalAlign.Center)
      }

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
        // Featured carousel (swipeable covers)
        if (this.store.collectionFilter === 'all' && !this.store.searchQuery) {
          this.FeaturedCarousel()
        }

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

  private cardDetail(video: VideoItem, resume: boolean): string {
    if (resume && video.lastPlayedPositionMs > 0) {
      return Format.clock(video.lastPlayedPositionMs);
    }
    if (video.episodeNumber && video.episodeNumber > 0) {
      return I18n.episode(this.store.currentLanguage, video.episodeNumber);
    }
    if (video.durationMs > 0) {
      return Format.clock(video.durationMs);
    }
    return '';
  }

  @Builder
  SortMenuItem(label: string, value: string) {
    Row() {
      Text(label)
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(this.store.preferences.librarySort === value ?
          KotoliaTheme.primary : KotoliaTheme.textPrimary)
        .layoutWeight(1)
      if (this.store.preferences.librarySort === value) {
        Text('✓')
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.primary)
      }
    }
    .width('100%')
    .padding({ left: KotoliaTheme.spacingMd, right: KotoliaTheme.spacingMd,
      top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
    .onClick(() => {
      this.store.setLibrarySort(value);
      this.showSortMenu = false;
    })
  }

  @Builder
  AddMenuItem(label: string, action: string) {
    Text(label)
      .fontSize(KotoliaTheme.bodyMedium)
      .fontColor(KotoliaTheme.textPrimary)
      .width('100%')
      .padding({ left: KotoliaTheme.spacingMd, right: KotoliaTheme.spacingMd,
        top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
      .onClick(() => {
        this.showAddMenu = false;
        if (action === 'import') {
          this.openPicker();
        } else {
          this.promptMode = action === 'series' ? 1 : 2;
          this.promptText = '';
        }
      })
  }

  private submitPrompt(): void {
    const name = this.promptText.trim();
    if (name.length === 0) {
      this.promptMode = 0;
      return;
    }
    if (this.promptMode === 1) {
      this.store.createSeries(name);
    } else {
      this.store.createFolder(name);
    }
    this.promptMode = 0;
    this.promptText = '';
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
    const sort = this.store.preferences.librarySort;
    if (sort === 'played') {
      videos = videos.slice().sort((a: VideoItem, b: VideoItem) =>
        b.lastPlayedTimestamp - a.lastPlayedTimestamp);
    } else if (sort === 'title') {
      videos = videos.slice().sort((a: VideoItem, b: VideoItem) =>
        a.title.localeCompare(b.title));
    } else {
      videos = videos.slice().sort((a: VideoItem, b: VideoItem) =>
        b.importTimestamp - a.importTimestamp);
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
  FeaturedCarousel() {
    if (this.getFeatured().length > 0) {
      Swiper() {
        ForEach(this.getFeatured(), (video: VideoItem) => {
          Stack({ alignContent: Alignment.BottomStart }) {
            if (video.thumbnailUri) {
              Image(video.thumbnailUri)
                .width('100%')
                .height('100%')
                .objectFit(ImageFit.Cover)
            } else {
              VideoThumbnail({ uri: this.store.resolveMediaUri(video.uri) })
            }
            Column() {
              Text(video.title)
                .fontSize(KotoliaTheme.titleMedium)
                .fontWeight(FontWeight.Bold)
                .fontColor(Color.White)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(this.cardDetail(video, true))
                .fontSize(KotoliaTheme.bodySmall)
                .fontColor('#D9FFFFFF')
                .margin({ top: 4 })
              if (video.durationMs > 0 && video.lastPlayedPositionMs > 0) {
                Progress({
                  value: video.lastPlayedPositionMs,
                  total: video.durationMs,
                  type: ProgressType.Linear
                })
                .color(KotoliaTheme.primary)
                .backgroundColor('#66FFFFFF')
                .width('100%')
                .height(3)
                .margin({ top: 8 })
              }
            }
            .width('100%')
            .padding(16)
            .linearGradient({
              angle: 180,
              colors: [['#00000000', 0.0], ['#B3000000', 1.0]]
            })
          }
          .width('100%')
          .height('100%')
          .onClick(() => { this.store.startPlayback(video.id); })
        }, (video: VideoItem) => video.id)
      }
      .autoPlay(false)
      .indicator(true)
      .loop(false)
      .height(220)
      .borderRadius(14)
      .clip(true)
      .margin({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
        bottom: KotoliaTheme.spacingSm })
    }
  }

  private getFeatured(): VideoItem[] {
    const pinned = this.getContinueWatching();
    const ids = pinned.map((v: VideoItem) => v.id);
    const rest = this.store.videos.filter((v: VideoItem) => ids.indexOf(v.id) < 0);
    return pinned.concat(rest).slice(0, 5);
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
      .height(150)
      .scrollable(ScrollDirection.Horizontal)
        .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Off)
    }
    .margin({ top: KotoliaTheme.spacingSm })
  }

  @Builder
  VideoGrid() {
    Scroll() {
      Column() {
        Flex({ wrap: FlexWrap.Wrap, justifyContent: FlexAlign.SpaceBetween, alignItems: ItemAlign.Start }) {
          ForEach(this.getFilteredVideos(), (video: VideoItem) => {
            Column() {
              this.VideoCard(video, false)
            }
            .width('48.5%')
          }, (video: VideoItem) => video.id)
        }
        .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg, top: KotoliaTheme.spacingMd })
        .width('100%')
      }
      .width('100%')
      .height('100%')
      .justifyContent(FlexAlign.Start)
    }
    .scrollable(ScrollDirection.Vertical)
      .edgeEffect(EdgeEffect.Spring)
    .scrollBar(BarState.Auto)
    .layoutWeight(1)
  }

  @Builder
  CardBadges(video: VideoItem, resume: boolean) {
    Column() {
      // Favorite
      Row() {
        Text(video.isFavorite ? '★' : '☆')
          .fontSize(18)
          .fontColor(video.isFavorite ? '#FFBE35' : Color.White)
          .width(32)
          .height(32)
          .textAlign(TextAlign.Center)
          .backgroundColor('#8A000000')
          .borderRadius(16)
          .onClick(() => { this.store.toggleFavorite(video.id); })
      }
      .width('100%')
      .justifyContent(FlexAlign.End)
      .padding({ right: 8, top: 8 })

      Blank()

      // Detail badge
      Row() {
        if (video.hasSubtitles) {
          Text('CC')
            .fontSize(11)
            .fontColor(Color.White)
            .fontWeight(FontWeight.Medium)
            .margin({ right: 4 })
        }
        if (video.lastPlayedPositionMs > 0) {
          Text('▶')
            .fontSize(10)
            .fontColor(Color.White)
            .margin({ right: 3 })
        }
        Text(this.cardDetail(video, resume))
          .fontSize(11)
          .fontColor(Color.White)
          .maxLines(1)
      }
      .backgroundColor('#A3000000')
      .borderRadius(6)
      .padding({ left: 6, right: 6, top: 3, bottom: 3 })
      .margin({ left: 8, bottom: 8 })
      .alignItems(VerticalAlign.Center)
      .alignSelf(ItemAlign.Start)

      // Progress
      if (video.durationMs > 0 && video.lastPlayedPositionMs > 0) {
        Progress({
          value: video.lastPlayedPositionMs,
          total: video.durationMs,
          type: ProgressType.Linear
        })
        .color(KotoliaTheme.primary)
        .backgroundColor('#66000000')
        .width('100%')
        .height(3)
      }
    }
    .width('100%')
    .height('100%')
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
        } else {
          VideoThumbnail({ uri: this.store.resolveMediaUri(video.uri) })
        }
      }
      .width(isContinueWatching ? 160 : '100%')
      .aspectRatio(16 / 9)
      .borderRadius(14)
      .clip(true)
      .overlay(this.CardBadges(video, isContinueWatching))

      // Title
      Text(video.title)
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textPrimary)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: KotoliaTheme.spacingXs })
        .width(isContinueWatching ? 160 : '100%')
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