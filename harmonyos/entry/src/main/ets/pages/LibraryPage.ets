// LibraryPage - Media library main page
// Matches Android Library.kt + Home.kt architecture

import { LibraryStore } from '../model/LibraryStore';
import { VideoItem, Series, Folder } from '../model/DataTypes';
import { KotoliaTheme } from '../common/Theme';
import { EmptyState, Chip, ProgressIndicator } from '../common/Components';
import { Format } from '../common/Format';
import { I18n } from '../common/I18n';
import { VideoThumbnail } from '../common/VideoThumbnail';
import { LazySource } from '../common/LazyData';
import { photoAccessHelper } from '@kit.MediaLibraryKit';

interface MoveTarget {
  id: string;
  name: string;
}

const SHEET_NONE: string = '';
const SHEET_VIDEO: string = 'video';
const SHEET_MOVE: string = 'move';
const SHEET_MOVE_BATCH: string = 'moveBatch';
const SHEET_RENAME: string = 'rename';
const SHEET_DELETE_VIDEO: string = 'deleteVideo';
const SHEET_DELETE_BATCH: string = 'deleteBatch';
const SHEET_SERIES: string = 'series';
const SHEET_FOLDER: string = 'folder';
const SHEET_RENAME_FOLDER: string = 'renameFolder';
const SHEET_DELETE_FOLDER: string = 'deleteFolder';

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
  @Local sheetMode: string = SHEET_NONE;
  @Local activeId: string = '';
  @Local dialogText: string = '';
  @Local selecting: boolean = false;
  @Local selectedIds: string[] = [];
  @Local videoSource: LazySource<VideoItem> = new LazySource<VideoItem>();
  @Local heroIndex: number = 0;

  aboutToAppear(): void {
    this.videoSource.setItems(this.getFilteredVideos());
  }

  @Monitor('store.videos')
  onVideosChanged(): void {
    this.videoSource.setItems(this.getFilteredVideos());
  }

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

  private lang(): string {
    return this.store.currentLanguage;
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column() {
        if (this.selecting) {
          this.SelectionHeader()
        } else {
          this.MainHeader()
        }

        if (this.showAddMenu && !this.selecting) {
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
              .height(48)
              .textAlign(TextAlign.Center)
              .margin({ left: KotoliaTheme.spacingMd })
              .onClick(() => { this.promptMode = 0; this.promptText = ''; })
            Text(I18n.text(this.store.currentLanguage, 'save'))
              .fontSize(KotoliaTheme.bodyMedium)
              .fontColor(KotoliaTheme.primary)
              .height(48)
              .textAlign(TextAlign.Center)
              .margin({ left: KotoliaTheme.spacingMd })
              .onClick(() => { this.submitPrompt(); })
          }
          .width('100%')
          .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
            top: KotoliaTheme.spacingXs, bottom: KotoliaTheme.spacingXs })
          .alignItems(VerticalAlign.Center)
        }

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
              .onChange((value: string) => { this.store.searchQuery = value;
                this.videoSource.setItems(this.getFilteredVideos()); })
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
          // Keep the collection chips reachable while a filter is empty
          this.FilterBar()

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
          // Whole library sheet scrolls as one: hero + chips + section + cards
          Grid() {
            GridItem() {
              Column() {
                // Hero: cover + main action row + thumbnail strip
                if (this.store.collectionFilter === 'all' && !this.store.searchQuery && !this.selecting) {
                  this.HeroSection()
                }

                // Collection filters (below the hero, as on Android)
                this.FilterBar()

                // Section title: 片库 / 最近添加
                this.SectionHeader()

                if (this.showSortMenu && !this.selecting) {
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
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
            }
            .columnStart(0)
            .columnEnd(1)

            LazyForEach(this.videoSource, (video: VideoItem) => {
              GridItem() {
                this.VideoCard(video, false)
              }
            }, (video: VideoItem) => video.id)
          }
          .columnsTemplate('1fr 1fr')
          .columnsGap(KotoliaTheme.spacingMd)
          .rowsGap(KotoliaTheme.spacingMd)
          .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
            top: 0, bottom: 72 })
          .scrollBar(BarState.Auto)
          .edgeEffect(EdgeEffect.Spring)
          .cachedCount(4)
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(KotoliaTheme.background)

      if (this.selecting) {
        this.SelectionBar()
      }

      if (this.sheetMode !== SHEET_NONE) {
        this.Overlay()
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  MainHeader() {
    Row() {
      Stack() {
        Image($r('sys.media.ohos_ic_public_video'))
          .width(22)
          .height(22)
          .fillColor(KotoliaTheme.primary)
      }
      .width(40)
      .height(40)
      .borderRadius(20)
      .backgroundColor(KotoliaTheme.secondaryContainer)
      .accessibilityLevel('no')

      Text('Kotolia')
        .fontSize(KotoliaTheme.titleMedium)
        .fontWeight(FontWeight.Bold)
        .fontColor(KotoliaTheme.textPrimary)
        .margin({ left: KotoliaTheme.spacingSm })
        .layoutWeight(1)

      Row() {
        Row() {
          Image($r('sys.media.ohos_ic_public_search_filled'))
            .width(24)
            .height(24)
            .fillColor(KotoliaTheme.textPrimary)
        }
        .width(56)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .accessibilityText(I18n.text(this.store.currentLanguage, 'searchVideos'))
        .accessibilityDescription(I18n.text(this.store.currentLanguage, 'searchVideos'))
        .onClick(() => {
          this.searching = !this.searching;
          this.showAddMenu = false;
          if (!this.searching) {
            this.store.searchQuery = '';
            this.videoSource.setItems(this.getFilteredVideos());
          }
        })

        Divider()
          .vertical(true)
          .height(20)
          .color(KotoliaTheme.divider)

        Row() {
          Image($r('sys.media.ohos_ic_public_add'))
            .width(24)
            .height(24)
            .fillColor(KotoliaTheme.textPrimary)
        }
        .width(56)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .accessibilityText(I18n.text(this.store.currentLanguage, 'importVideo'))
        .accessibilityDescription(I18n.text(this.store.currentLanguage, 'importVideo'))
        .onClick(() => { this.showAddMenu = !this.showAddMenu; })
      }
      .height(52)
      .borderRadius(26)
      .border({ width: 1, color: KotoliaTheme.divider })
      .backgroundColor(KotoliaTheme.cardBg)
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  SelectionHeader() {
    Row() {
      Text(I18n.selected(this.store.currentLanguage, this.selectedIds.length))
        .fontSize(KotoliaTheme.titleMedium)
        .fontWeight(FontWeight.Medium)
        .fontColor(KotoliaTheme.textPrimary)
        .layoutWeight(1)
      Text(I18n.text(this.store.currentLanguage, 'selectAll'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.primary)
        .height(48)
        .textAlign(TextAlign.Center)
        .padding({ left: KotoliaTheme.spacingMd, right: KotoliaTheme.spacingMd })
        .onClick(() => { this.selectAll(); })
      Text(I18n.text(this.store.currentLanguage, 'cancel'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textSecondary)
        .height(48)
        .textAlign(TextAlign.Center)
        .padding({ left: KotoliaTheme.spacingMd, right: KotoliaTheme.spacingMd })
        .onClick(() => { this.exitSelection(); })
    }
    .width('100%')
    .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingMd, bottom: KotoliaTheme.spacingXs })
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  FilterBar() {
    Row() {
      Scroll() {
        Row({ space: KotoliaTheme.spacingSm }) {
          Chip({ label: I18n.text(this.store.currentLanguage, 'allVideos'),
            isSelected: this.store.collectionFilter === 'all',
            onTap: () => { this.chooseCollection('all', ''); } })
          Chip({ label: '+ ' + I18n.text(this.store.currentLanguage, 'connectNas'),
            isSelected: false,
            onTap: () => { this.store.showSettings('mediaServers'); } })
          Chip({ label: '★ ' + I18n.text(this.store.currentLanguage, 'favorites'),
            isSelected: this.store.collectionFilter === 'favorites',
            onTap: () => { this.chooseCollection('favorites', ''); } })
          ForEach(this.store.folders, (folder: Folder) => {
            Chip({ label: folder.name,
              isSelected: this.store.collectionFilter === 'folder' && this.store.currentFolderId === folder.id,
              onTap: () => { this.chooseCollection('folder', folder.id); } })
          }, (folder: Folder) => folder.id)
          Chip({ label: I18n.text(this.store.currentLanguage, 'uncategorized'),
            isSelected: this.store.collectionFilter === 'uncategorized',
            onTap: () => { this.chooseCollection('uncategorized', ''); } })
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)
      .layoutWeight(1)

      if (this.isFolderSelected()) {
        Row() {
          Text('⋯')
            .fontSize(22)
            .fontColor(KotoliaTheme.textSecondary)
        }
        .width(48)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .accessibilityText(I18n.text(this.store.currentLanguage, 'options'))
        .accessibilityDescription(I18n.text(this.store.currentLanguage, 'options'))
        .onClick(() => { this.openFolderActions(); })
      }
    }
    .width('100%')
    .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
    .margin({ top: KotoliaTheme.spacingSm })
    .alignItems(VerticalAlign.Center)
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
    .height(48)
    .padding({ left: KotoliaTheme.spacingMd, right: KotoliaTheme.spacingMd })
    .onClick(() => {
      this.store.setLibrarySort(value);
      this.videoSource.setItems(this.getFilteredVideos());
      this.showSortMenu = false;
    })
  }

  @Builder
  AddMenuItem(label: string, action: string) {
    Text(label)
      .fontSize(KotoliaTheme.bodyMedium)
      .fontColor(KotoliaTheme.textPrimary)
      .width('100%')
      .height(48)
      .padding({ left: KotoliaTheme.spacingMd, right: KotoliaTheme.spacingMd })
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
    } else if (this.store.collectionFilter === 'folder') {
      videos = videos.filter(v => v.folderId === this.store.currentFolderId);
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

  private heroList(): VideoItem[] {
    return this.getFeatured().slice(0, 6);
  }

  private heroVideo(): VideoItem | null {
    const list = this.heroList();
    if (list.length === 0) return null;
    const idx = this.heroIndex >= 0 && this.heroIndex < list.length ? this.heroIndex : 0;
    return list[idx];
  }

  private heroThumbUri(): string {
    const video = this.heroVideo();
    if (video === null) return '';
    return video.thumbnailUri ?? '';
  }

  private heroMediaUri(): string {
    const video = this.heroVideo();
    return video === null ? '' : this.store.resolveMediaUri(video.uri);
  }

  private heroCoverPath(): string {
    const video = this.heroVideo();
    return video === null ? '' : this.store.coverPathOf(video.id);
  }

  private heroTitle(): string {
    const video = this.heroVideo();
    return video === null ? '' : video.title;
  }

  private heroId(): string {
    const video = this.heroVideo();
    return video === null ? '' : video.id;
  }

  private heroFavorite(): boolean {
    const video = this.heroVideo();
    return video === null ? false : video.isFavorite;
  }

  private heroMetaLine(): string {
    const video = this.heroVideo();
    if (video === null) return '';
    const device = I18n.text(this.store.currentLanguage, 'localDevice');
    if (video.durationMs > 0 && video.lastPlayedPositionMs > 0) {
      const left = Math.max(0, video.durationMs - video.lastPlayedPositionMs);
      return `${I18n.text(this.store.currentLanguage, 'remaining')} ${Format.clock(left)} · ${device}`;
    }
    if (video.durationMs > 0) {
      return `${Format.clock(video.durationMs)} · ${device}`;
    }
    return device;
  }

  private heroHasProgress(): boolean {
    const video = this.heroVideo();
    return video !== null && video.durationMs > 0 && video.lastPlayedPositionMs > 0;
  }

  private heroProgress(): number {
    const video = this.heroVideo();
    if (video === null || video.durationMs <= 0) return 0;
    const ratio = video.lastPlayedPositionMs / video.durationMs;
    return Math.max(0, Math.min(100, ratio * 100));
  }

  private heroDuration(): number {
    const video = this.heroVideo();
    if (video === null || video.durationMs <= 0) return 1;
    return video.durationMs;
  }

  @Builder
  HeroSection() {
    if (this.heroVideo() !== null) {
      Stack({ alignContent: Alignment.BottomStart }) {
        Stack() {
          if (this.heroThumbUri() !== '') {
            Image(this.heroThumbUri())
              .width('100%')
              .height('100%')
              .objectFit(ImageFit.Cover)
          } else {
            VideoThumbnail({ uri: this.heroMediaUri(), coverPath: this.heroCoverPath() })
              .width('100%')
              .height('100%')
          }
        }
        .width('100%')
        .height('100%')

        Column() {
          Text(this.heroTitle())
            .fontSize(30)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')

          Text(this.heroMetaLine())
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor('#E6FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
            .margin({ top: KotoliaTheme.spacingXs })

          if (this.heroHasProgress()) {
            Progress({ value: this.heroProgress(), total: 100,
              type: ProgressType.Linear })
              .color(KotoliaTheme.primary)
              .backgroundColor('#66FFFFFF')
              .width('100%')
              .height(3)
              .margin({ top: KotoliaTheme.spacingSm })
          }

          // Main action row: resume / favorite / more
          Row({ space: KotoliaTheme.spacingMd }) {
            Row({ space: KotoliaTheme.spacingSm }) {
              Image($r('sys.media.ohos_ic_public_play'))
                .width(20)
                .height(20)
                .fillColor(KotoliaTheme.textPrimary)
              Text(I18n.text(this.store.currentLanguage, 'continuePlay'))
                .fontSize(KotoliaTheme.bodyLarge)
                .fontWeight(FontWeight.Medium)
                .fontColor(KotoliaTheme.textPrimary)
            }
            .height(56)
            .padding({ left: KotoliaTheme.spacingXl, right: KotoliaTheme.spacingXl })
            .borderRadius(28)
            .backgroundColor(Color.White)
            .accessibilityText(I18n.text(this.store.currentLanguage, 'continuePlay'))
            .accessibilityDescription(I18n.text(this.store.currentLanguage, 'continuePlay'))
            .onClick(() => { this.store.startPlayback(this.heroId()); })

            Stack() {
              Text(this.heroFavorite() ? '★' : '☆')
                .fontSize(24)
                .fontColor(this.heroFavorite() ? '#FFBE35' : Color.White)
            }
            .width(56)
            .height(56)
            .borderRadius(28)
            .backgroundColor('#66000000')
            .accessibilityText(I18n.text(this.store.currentLanguage, 'favorites'))
            .accessibilityDescription(I18n.text(this.store.currentLanguage, 'favorites'))
            .onClick(() => { this.store.toggleFavorite(this.heroId()); })

            Stack() {
              Text('⋯')
                .fontSize(24)
                .fontColor(Color.White)
            }
            .width(56)
            .height(56)
            .borderRadius(28)
            .backgroundColor('#66000000')
            .accessibilityText(I18n.text(this.store.currentLanguage, 'more'))
            .accessibilityDescription(I18n.text(this.store.currentLanguage, 'more'))
            .onClick(() => { this.openVideoActions(this.heroId()); })
          }
          .width('100%')
          .margin({ top: KotoliaTheme.spacingMd })

          // Thumbnail strip
          Scroll() {
            Row({ space: KotoliaTheme.spacingSm }) {
              ForEach(this.heroList(), (video: VideoItem, index: number) => {
                Stack() {
                  if (video.thumbnailUri) {
                    Image(video.thumbnailUri)
                      .width('100%')
                      .height('100%')
                      .objectFit(ImageFit.Cover)
                  } else {
                    VideoThumbnail({ uri: this.store.resolveMediaUri(video.uri),
                      coverPath: this.store.coverPathOf(video.id) })
                      .width('100%')
                      .height('100%')
                  }
                }
                .width(96)
                .height(56)
                .borderRadius(10)
                .clip(true)
                .border({ width: 2, color: index === this.heroIndex ? Color.White : '#00FFFFFF' })
                .accessibilityGroup(true)
                .accessibilityText(video.title)
                .accessibilityDescription(video.title)
                .onClick(() => { this.heroIndex = index; })
              }, (video: VideoItem) => video.id)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .height(56)
          .margin({ top: KotoliaTheme.spacingMd })
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.End)
        .padding({
          left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
          top: KotoliaTheme.spacingLg, bottom: KotoliaTheme.spacingLg
        })
        .linearGradient({
          angle: 180,
          colors: [['#00000000', 0.0], ['#59000000', 0.55], ['#CC000000', 1.0]]
        })
      }
      .width('100%')
      .height(360)
      .clip(true)
      .borderRadius(24)
    }
  }

  private sectionTitle(): string {
    if (this.store.collectionFilter === 'favorites') {
      return I18n.text(this.store.currentLanguage, 'favorites');
    }
    if (this.store.collectionFilter === 'uncategorized') {
      return I18n.text(this.store.currentLanguage, 'uncategorized');
    }
    if (this.store.collectionFilter === 'folder') {
      const name = this.activeFolderName();
      return name !== '' ? name : I18n.text(this.store.currentLanguage, 'library');
    }
    return I18n.text(this.store.currentLanguage, 'library');
  }

  private sortLabel(): string {
    const sort = this.store.preferences.librarySort;
    if (sort === 'played') return I18n.text(this.store.currentLanguage, 'sortPlayed');
    if (sort === 'title') return I18n.text(this.store.currentLanguage, 'sortTitle');
    return I18n.text(this.store.currentLanguage, 'sortAdded');
  }

  @Builder
  SectionHeader() {
    Row() {
      Text(this.sectionTitle())
        .fontSize(KotoliaTheme.titleLarge)
        .fontWeight(FontWeight.Bold)
        .fontColor(KotoliaTheme.textPrimary)
        .layoutWeight(1)

      Row() {
        Text(this.sortLabel())
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.primary)
        Text('⇅')
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.primary)
          .margin({ left: 4 })
      }
      .height(48)
      .padding({ left: KotoliaTheme.spacingSm, right: KotoliaTheme.spacingSm })
      .accessibilityText(this.sortLabel())
      .accessibilityDescription(I18n.text(this.store.currentLanguage, 'sort'))
      .onClick(() => { this.showSortMenu = !this.showSortMenu; })
    }
    .width('100%')
    .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingSm })
    .alignItems(VerticalAlign.Center)
  }

  private getFeatured(): VideoItem[] {
    const pinned = this.getContinueWatching();
    const ids = pinned.map((v: VideoItem) => v.id);
    const rest = this.store.videos.filter((v: VideoItem) => ids.indexOf(v.id) < 0);
    return pinned.concat(rest).slice(0, 5);
  }


  @Builder
  CardBadges(video: VideoItem, resume: boolean) {
    Column() {
      Row() {
        if (this.selecting) {
          Text(this.isSelected(video.id) ? '✓' : '')
            .fontSize(16)
            .fontColor(Color.White)
            .width(28)
            .height(28)
            .textAlign(TextAlign.Center)
            .backgroundColor(this.isSelected(video.id) ? KotoliaTheme.primary : '#8A000000')
            .borderRadius(14)
            .border({ width: 1.5, color: Color.White })
        } else {
          Stack() {
            Text('⋯')
              .fontSize(18)
              .fontColor(Color.White)
              .width(32)
              .height(32)
              .textAlign(TextAlign.Center)
              .backgroundColor('#8A000000')
              .borderRadius(16)
          }
          .width(48)
          .height(48)
          .accessibilityText(I18n.text(this.store.currentLanguage, 'options'))
          .accessibilityDescription(I18n.text(this.store.currentLanguage, 'options'))
          .onClick(() => { this.openVideoActions(video.id); })
        }
        Blank()
        if (!this.selecting) {
          Stack() {
            Text(video.isFavorite ? '★' : '☆')
              .fontSize(18)
              .fontColor(video.isFavorite ? '#FFBE35' : Color.White)
              .width(32)
              .height(32)
              .textAlign(TextAlign.Center)
              .backgroundColor('#8A000000')
              .borderRadius(16)
          }
          .width(48)
          .height(48)
          .accessibilityText(I18n.text(this.store.currentLanguage, 'favorites'))
          .accessibilityDescription(I18n.text(this.store.currentLanguage, 'favorites'))
          .onClick(() => { this.store.toggleFavorite(video.id); })
        }
      }
      .width('100%')
      .padding({ left: 8, right: 8, top: 8 })
      .alignItems(VerticalAlign.Top)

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
        Text(this.cardBadgeText(video, resume))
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
          VideoThumbnail({ uri: this.store.resolveMediaUri(video.uri), coverPath: this.store.coverPathOf(video.id) })
        }
      }
      .width(isContinueWatching ? 160 : '100%')
      .aspectRatio(16 / 9)
      .borderRadius(KotoliaTheme.cardRadiusLarge)
      .clip(true)
      .border(this.isSelected(video.id) && this.selecting ?
        { width: 2, color: KotoliaTheme.primary } : { width: 0, color: Color.Transparent })
      .overlay(this.CardBadges(video, isContinueWatching))

      // Title
      Text(video.title)
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textPrimary)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: KotoliaTheme.spacingXs })
        .width(isContinueWatching ? 160 : '100%')

      Text(this.deviceLabel(video))
        .fontSize(KotoliaTheme.bodySmall)
        .fontColor(KotoliaTheme.textSecondary)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .margin({ top: 2 })
        .width(isContinueWatching ? 160 : '100%')
    }
    .width(isContinueWatching ? 160 : '100%')
    .margin({
      left: 0,
      right: isContinueWatching ? KotoliaTheme.spacingMd : 0,
      bottom: KotoliaTheme.spacingLg
    })
    .accessibilityGroup(true)
    .accessibilityText(video.title)
    .accessibilityDescription(video.title)
    .onClick(() => { this.onCardTap(video); })
    .gesture(LongPressGesture().onAction((event: GestureEvent) => { this.openVideoActions(video.id); }))
  }

  private deviceLabel(video: VideoItem): string {
    if (video.uri.startsWith('http://') || video.uri.startsWith('https://')) {
      return I18n.text(this.store.currentLanguage, 'mediaServers');
    }
    return I18n.text(this.store.currentLanguage, 'localDevice');
  }

  private cardBadgeText(video: VideoItem, resume: boolean): string {
    if (resume && video.lastPlayedPositionMs > 0) {
      return Format.clock(video.lastPlayedPositionMs);
    }
    if (video.durationMs > 0) {
      return Format.clock(video.durationMs);
    }
    if (video.episodeNumber && video.episodeNumber > 0) {
      return I18n.episode(this.store.currentLanguage, video.episodeNumber);
    }
    return '';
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

  // ===== Selection =====

  private onCardTap(video: VideoItem): void {
    if (this.selecting) {
      this.toggleSelected(video.id);
    } else {
      this.store.startPlayback(video.id);
    }
  }

  private isSelected(id: string): boolean {
    return this.selectedIds.indexOf(id) >= 0;
  }

  private toggleSelected(id: string): void {
    if (this.isSelected(id)) {
      this.selectedIds = this.selectedIds.filter((item: string) => item !== id);
    } else {
      this.selectedIds = this.selectedIds.concat([id]);
    }
  }

  private selectAll(): void {
    this.selectedIds = this.getFilteredVideos().map((video: VideoItem) => video.id);
  }

  private exitSelection(): void {
    this.selecting = false;
    this.selectedIds = [];
    this.sheetMode = SHEET_NONE;
    this.activeId = '';
  }

  @Builder
  SelectionBar() {
    Row() {
      Text(I18n.text(this.store.currentLanguage, 'moveSelected'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(this.selectedIds.length > 0 ? KotoliaTheme.primary : KotoliaTheme.textHint)
        .layoutWeight(1)
        .height(56)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          if (this.selectedIds.length > 0) this.sheetMode = SHEET_MOVE_BATCH;
        })
      Text(I18n.text(this.store.currentLanguage, 'favoriteSelected'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(this.selectedIds.length > 0 ? KotoliaTheme.primary : KotoliaTheme.textHint)
        .layoutWeight(1)
        .height(56)
        .textAlign(TextAlign.Center)
        .onClick(() => { this.favoriteSelected(); })
      Text(I18n.text(this.store.currentLanguage, 'removeSelected'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(this.selectedIds.length > 0 ? KotoliaTheme.error : KotoliaTheme.textHint)
        .layoutWeight(1)
        .height(56)
        .textAlign(TextAlign.Center)
        .onClick(() => {
          if (this.selectedIds.length > 0) this.sheetMode = SHEET_DELETE_BATCH;
        })
    }
    .width('100%')
    .height(56)
    .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
    .backgroundColor(KotoliaTheme.cardBg)
    .borderRadius({ topLeft: 16, topRight: 16 })
    .shadow({ radius: 12, color: '#22000000', offsetY: -2 })
  }

  private favoriteSelected(): void {
    if (this.selectedIds.length === 0) return;
    const selectedVideos = this.store.videos.filter((video: VideoItem) =>
      this.selectedIds.indexOf(video.id) >= 0);
    const allFavorite = selectedVideos.length > 0 &&
      selectedVideos.every((video: VideoItem) => video.isFavorite);
    const targets = allFavorite ? this.selectedIds :
      selectedVideos.filter((video: VideoItem) => !video.isFavorite)
        .map((video: VideoItem) => video.id);
    if (targets.length === 0) return;
    this.store.favoriteBatch(targets);
  }

  // ===== Collections and folders =====

  private chooseCollection(filter: string, folderId: string): void {
    this.store.collectionFilter = filter;
    this.store.currentFolderId = folderId;
    this.videoSource.setItems(this.getFilteredVideos());
  }

  private isFolderSelected(): boolean {
    return this.store.collectionFilter === 'folder' && this.store.currentFolderId !== '';
  }

  private activeFolder(): Folder | null {
    const id = this.store.currentFolderId;
    const found = this.store.folders.filter((folder: Folder) => folder.id === id);
    return found.length > 0 ? found[0] : null;
  }

  private activeFolderName(): string {
    const folder = this.activeFolder();
    return folder ? folder.name : '';
  }

  private openFolderActions(): void {
    const folder = this.activeFolder();
    if (!folder) return;
    this.activeId = folder.id;
    this.sheetMode = SHEET_FOLDER;
  }

  // ===== Overlay =====

  private activeVideo(): VideoItem | null {
    const id = this.activeId;
    const found = this.store.videos.filter((video: VideoItem) => video.id === id);
    return found.length > 0 ? found[0] : null;
  }

  private activeVideoTitle(): string {
    const video = this.activeVideo();
    return video ? video.title : '';
  }

  private openVideoActions(id: string): void {
    if (this.selecting) {
      this.toggleSelected(id);
      return;
    }
    this.activeId = id;
    this.sheetMode = SHEET_VIDEO;
  }

  private closeOverlay(): void {
    this.sheetMode = SHEET_NONE;
    this.activeId = '';
    this.dialogText = '';
  }

  @Builder
  Overlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => { this.closeOverlay(); })

      Column() {
        this.OverlayBody()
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

  @Builder
  OverlayBody() {
    if (this.sheetMode === SHEET_VIDEO) {
      this.VideoActionsSheet()
    } else if (this.sheetMode === SHEET_MOVE) {
      this.MoveSheet()
    } else if (this.sheetMode === SHEET_MOVE_BATCH) {
      this.MoveSheet()
    } else if (this.sheetMode === SHEET_RENAME) {
      this.RenameSheet()
    } else if (this.sheetMode === SHEET_DELETE_VIDEO) {
      this.DeleteVideoSheet()
    } else if (this.sheetMode === SHEET_DELETE_BATCH) {
      this.DeleteBatchSheet()
    } else if (this.sheetMode === SHEET_SERIES) {
      this.SeriesSheet()
    } else if (this.sheetMode === SHEET_FOLDER) {
      this.FolderSheet()
    } else if (this.sheetMode === SHEET_RENAME_FOLDER) {
      this.RenameFolderSheet()
    } else if (this.sheetMode === SHEET_DELETE_FOLDER) {
      this.DeleteFolderSheet()
    }
  }

  @Builder
  SheetTitle(text: string) {
    Text(text)
      .fontSize(KotoliaTheme.titleSmall)
      .fontWeight(FontWeight.Medium)
      .fontColor(KotoliaTheme.textPrimary)
      .maxLines(2)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
      .width('100%')
      .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
  }

  @Builder
  MenuRow(label: string, action: string, danger: boolean) {
    Text(label)
      .fontSize(KotoliaTheme.bodyLarge)
      .fontColor(danger ? KotoliaTheme.error : KotoliaTheme.textPrimary)
      .width('100%')
      .height(48).padding({ top: 15, bottom: 15 })
      .onClick(() => { this.runAction(action); })
  }

  @Builder
  VideoActionsSheet() {
    Column() {
      this.SheetTitle(this.activeVideoTitle())
      this.MenuRow(I18n.text(this.lang(), 'rename'), 'rename', false)
      this.MenuRow(I18n.text(this.lang(), 'moveToFolder'), 'move', false)
      if (this.activeVideo()?.isFavorite) {
        this.MenuRow(I18n.text(this.lang(), 'removeFromFavorites'), 'favorite', false)
      } else {
        this.MenuRow(I18n.text(this.lang(), 'addToFavorites'), 'favorite', false)
      }
      if (this.activeVideo()?.seriesId) {
        this.MenuRow(I18n.text(this.lang(), 'openSeries'), 'openSeries', false)
        this.MenuRow(I18n.text(this.lang(), 'removeFromSeries'), 'detach', false)
      } else if (this.store.series.length > 0) {
        this.MenuRow(I18n.text(this.lang(), 'addToSeries'), 'series', false)
      }
      this.MenuRow(I18n.text(this.lang(), 'cover'), 'cover', false)
      if (!this.selecting) {
        this.MenuRow(I18n.text(this.lang(), 'select'), 'select', false)
      }
      this.MenuRow(I18n.text(this.lang(), 'deleteVideo'), 'delete', true)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  MoveSheet() {
    Column() {
      this.SheetTitle(I18n.text(this.lang(), 'moveToFolder'))
      List() {
        ForEach(this.getMoveTargets(), (target: MoveTarget) => {
          ListItem() {
            Row() {
              Text(target.name)
                .fontSize(KotoliaTheme.bodyLarge)
                .fontColor(KotoliaTheme.textPrimary)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              if (this.isCurrentMoveTarget(target.id)) {
                Text('✓')
                  .fontSize(KotoliaTheme.bodyLarge)
                  .fontColor(KotoliaTheme.primary)
              }
            }
            .width('100%')
            .height(48).padding({ top: 15, bottom: 15 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => { this.chooseMoveTarget(target.id); })
          }
        }, (target: MoveTarget) => target.id)
      }
      .width('100%')
      .height(320)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  RenameSheet() {
    Column() {
      this.SheetTitle(I18n.text(this.lang(), 'rename'))
      TextInput({ text: this.dialogText })
        .width('100%')
        .fontSize(KotoliaTheme.bodyLarge)
        .onChange((value: string) => { this.dialogText = value; })
      Row() {
        Text(I18n.text(this.lang(), 'cancel'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textSecondary)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .height(48).padding({ top: 15, bottom: 15 })
          .onClick(() => { this.closeOverlay(); })
        Text(I18n.text(this.lang(), 'save'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(this.dialogText.trim().length > 0 ?
            KotoliaTheme.primary : KotoliaTheme.textHint)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .height(48).padding({ top: 15, bottom: 15 })
          .onClick(() => { this.confirmRename(); })
      }
      .width('100%')
      .margin({ top: KotoliaTheme.spacingSm })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DeleteVideoSheet() {
    Column() {
      this.SheetTitle(I18n.text(this.lang(), 'deleteVideo'))
      Text(I18n.text(this.lang(), 'deleteVideoDetail'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textSecondary)
        .margin({ bottom: KotoliaTheme.spacingSm })
      this.MenuRow(I18n.text(this.lang(), 'remove'), 'confirmDelete', true)
      this.MenuRow(I18n.text(this.lang(), 'cancel'), 'cancel', false)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DeleteBatchSheet() {
    Column() {
      this.SheetTitle(I18n.text(this.lang(), 'deleteVideo'))
      Text(I18n.selected(this.lang(), this.selectedIds.length) + '. ' +
        I18n.text(this.lang(), 'deleteVideoDetail'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textSecondary)
        .margin({ bottom: KotoliaTheme.spacingSm })
      this.MenuRow(I18n.text(this.lang(), 'remove'), 'confirmDeleteBatch', true)
      this.MenuRow(I18n.text(this.lang(), 'cancel'), 'cancel', false)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  SeriesSheet() {
    Column() {
      this.SheetTitle(I18n.text(this.lang(), 'addToSeries'))
      List() {
        ForEach(this.store.series, (series: Series) => {
          ListItem() {
            Row() {
              Text(series.name)
                .fontSize(KotoliaTheme.bodyLarge)
                .fontColor(KotoliaTheme.textPrimary)
                .layoutWeight(1)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
              Text(I18n.videos(this.lang(), series.videoCount))
                .fontSize(KotoliaTheme.bodySmall)
                .fontColor(KotoliaTheme.textSecondary)
            }
            .width('100%')
            .height(48).padding({ top: 15, bottom: 15 })
            .alignItems(VerticalAlign.Center)
            .onClick(() => {
              this.store.addToSeries(this.activeId, series.id);
              this.closeOverlay();
            })
          }
        }, (series: Series) => series.id)
      }
      .width('100%')
      .height(320)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  FolderSheet() {
    Column() {
      this.SheetTitle(this.activeFolderName())
      this.MenuRow(I18n.text(this.lang(), 'renameFolder'), 'renameFolder', false)
      this.MenuRow(I18n.text(this.lang(), 'deleteFolder'), 'deleteFolder', true)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  RenameFolderSheet() {
    Column() {
      this.SheetTitle(I18n.text(this.lang(), 'renameFolder'))
      TextInput({ text: this.dialogText })
        .width('100%')
        .fontSize(KotoliaTheme.bodyLarge)
        .onChange((value: string) => { this.dialogText = value; })
      Row() {
        Text(I18n.text(this.lang(), 'cancel'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textSecondary)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .height(48).padding({ top: 15, bottom: 15 })
          .onClick(() => { this.closeOverlay(); })
        Text(I18n.text(this.lang(), 'save'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(this.dialogText.trim().length > 0 ?
            KotoliaTheme.primary : KotoliaTheme.textHint)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .height(48).padding({ top: 15, bottom: 15 })
          .onClick(() => { this.confirmRenameFolder(); })
      }
      .width('100%')
      .margin({ top: KotoliaTheme.spacingSm })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  DeleteFolderSheet() {
    Column() {
      this.SheetTitle(I18n.text(this.lang(), 'deleteFolder'))
      Text(I18n.text(this.lang(), 'deleteFolderDetail'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textSecondary)
        .margin({ bottom: KotoliaTheme.spacingSm })
      this.MenuRow(I18n.text(this.lang(), 'remove'), 'confirmDeleteFolder', true)
      this.MenuRow(I18n.text(this.lang(), 'cancel'), 'cancel', false)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  // ===== Overlay actions =====

  private runAction(action: string): void {
    if (action === 'rename') {
      const video = this.activeVideo();
      this.dialogText = video ? video.title : '';
      this.sheetMode = SHEET_RENAME;
      return;
    }
    if (action === 'move') {
      this.sheetMode = SHEET_MOVE;
      return;
    }
    if (action === 'favorite') {
      this.store.toggleFavorite(this.activeId);
      this.closeOverlay();
      return;
    }
    if (action === 'openSeries') {
      const video = this.activeVideo();
      const seriesId = video?.seriesId !== undefined ? video.seriesId : '';
      this.closeOverlay();
      if (seriesId !== '') this.store.showSeriesDetail(seriesId);
      return;
    }
    if (action === 'cover') {
      const id = this.activeId;
      this.closeOverlay();
      this.store.showCoverEditor(id);
      return;
    }
    if (action === 'detach') {
      this.store.detachFromSeries(this.activeId);
      this.closeOverlay();
      return;
    }
    if (action === 'series') {
      this.sheetMode = SHEET_SERIES;
      return;
    }
    if (action === 'select') {
      const id = this.activeId;
      this.selecting = true;
      this.selectedIds = [id];
      this.closeOverlay();
      return;
    }
    if (action === 'delete') {
      this.sheetMode = SHEET_DELETE_VIDEO;
      return;
    }
    if (action === 'confirmDelete') {
      const id = this.activeId;
      this.closeOverlay();
      this.store.deleteMedia(id);
      return;
    }
    if (action === 'confirmDeleteBatch') {
      const ids = this.selectedIds;
      this.exitSelection();
      this.store.deleteMediaBatch(ids);
      return;
    }
    if (action === 'renameFolder') {
      const folder = this.activeFolder();
      this.dialogText = folder ? folder.name : '';
      this.sheetMode = SHEET_RENAME_FOLDER;
      return;
    }
    if (action === 'deleteFolder') {
      this.sheetMode = SHEET_DELETE_FOLDER;
      return;
    }
    if (action === 'confirmDeleteFolder') {
      const id = this.activeId;
      this.chooseCollection('all', '');
      this.closeOverlay();
      this.store.deleteFolder(id);
      return;
    }
    this.closeOverlay();
  }

  private confirmRename(): void {
    const name = this.dialogText.trim();
    if (name.length === 0) return;
    const id = this.activeId;
    this.closeOverlay();
    this.store.renameMedia(id, name);
  }

  private confirmRenameFolder(): void {
    const name = this.dialogText.trim();
    if (name.length === 0) return;
    const id = this.activeId;
    this.closeOverlay();
    this.store.renameFolder(id, name);
  }

  private getMoveTargets(): MoveTarget[] {
    const targets: MoveTarget[] = [];
    const unfiled: MoveTarget = { id: '', name: I18n.text(this.lang(), 'unfiled') };
    targets.push(unfiled);
    for (let i = 0; i < this.store.folders.length; i++) {
      const folder = this.store.folders[i];
      const target: MoveTarget = { id: folder.id, name: folder.name };
      targets.push(target);
    }
    return targets;
  }

  private isCurrentMoveTarget(folderId: string): boolean {
    if (this.sheetMode === SHEET_MOVE_BATCH) return false;
    const video = this.activeVideo();
    if (!video) return folderId === '';
    return (video.folderId ?? '') === folderId;
  }

  private chooseMoveTarget(folderId: string): void {
    if (this.sheetMode === SHEET_MOVE_BATCH) {
      const ids = this.selectedIds;
      this.exitSelection();
      this.store.moveMediaBatch(ids, folderId);
      return;
    }
    const id = this.activeId;
    this.closeOverlay();
    this.store.moveMedia(id, folderId);
  }
}






