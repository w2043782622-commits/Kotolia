// SeriesDetailPage - Series detail with episode list and series actions

import { LibraryStore } from '../model/LibraryStore';
import { VideoItem, Series } from '../model/DataTypes';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, EmptyState } from '../common/Components';
import { Format } from '../common/Format';
import { LazySource } from '../common/LazyData';

@ComponentV2
export struct SeriesDetailPage {
  @Require @Param store: LibraryStore;
  @Param seriesId: string = '';
  @Param onBack: () => void = () => {};
  @Local editingRename: boolean = false;
  @Local renameText: string = '';
  @Local showAdd: boolean = false;
  private candidateSource: LazySource<VideoItem> = new LazySource<VideoItem>();
  private episodeSource: LazySource<VideoItem> = new LazySource<VideoItem>();

  aboutToAppear(): void {
    this.candidateSource.setItems(this.candidates());
    this.episodeSource.setItems(this.getSeriesVideos());
  }

  build() {
    Column() {
      PageHeader({ title: this.getSeriesName(), showBack: true,
        onBack: () => { this.onBack(); } })

      if (this.getSeries()) {
        Row() {
          Column() {
            if (this.getSeries()?.coverUri) {
              Image(this.getSeries()?.coverUri)
                .width(120)
                .height(180)
                .objectFit(ImageFit.Cover)
                .borderRadius(KotoliaTheme.thumbnailRadius)
            } else {
              Column() {
                Image($r('sys.media.ohos_ic_public_video'))
                  .width(KotoliaTheme.iconLarge)
                  .height(KotoliaTheme.iconLarge)
                  .fillColor(KotoliaTheme.textHint)
              }
              .width(120)
              .height(180)
              .backgroundColor(KotoliaTheme.surface)
              .borderRadius(KotoliaTheme.thumbnailRadius)
              .justifyContent(FlexAlign.Center)
            }
          }

          Column() {
            Row() {
              Text(this.getSeries()?.name || '')
                .fontSize(KotoliaTheme.titleMedium)
                .fontWeight(FontWeight.Medium)
                .fontColor(KotoliaTheme.textPrimary)
                .layoutWeight(1)
              Text(this.getSeries()?.isFavorite ? '\u2605' : '\u2606')
                .fontSize(22)
                .fontColor(this.getSeries()?.isFavorite ? '#FFCC00' : KotoliaTheme.textHint)
                .onClick(() => { this.store.favoriteSeries(this.seriesId); })
            }
            .width('100%')
            Text(`${this.getSeriesVideos().length} ` +
              I18n.text(this.store.currentLanguage, 'episodes'))
              .fontSize(KotoliaTheme.bodySmall)
              .fontColor(KotoliaTheme.textSecondary)
              .margin({ top: KotoliaTheme.spacingXs })

            Row() {
              Text(I18n.text(this.store.currentLanguage, 'rename'))
                .fontSize(KotoliaTheme.caption)
                .fontColor(KotoliaTheme.primary)
                .margin({ right: KotoliaTheme.spacingMd })
                .onClick(() => {
                  this.renameText = this.getSeriesName();
                  this.editingRename = true;
                })
              Text(I18n.text(this.store.currentLanguage, 'addVideo'))
                .fontSize(KotoliaTheme.caption)
                .fontColor(KotoliaTheme.primary)
                .margin({ right: KotoliaTheme.spacingMd })
                .onClick(() => { this.showAdd = !this.showAdd; })
              Text(I18n.text(this.store.currentLanguage, 'dissolveSeries'))
                .fontSize(KotoliaTheme.caption)
                .fontColor(KotoliaTheme.error)
                .onClick(() => { this.confirmDissolve(); })
            }
            .margin({ top: KotoliaTheme.spacingSm })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          .padding({ left: KotoliaTheme.spacingMd })
        }
        .width('100%')
        .padding(KotoliaTheme.spacingLg)
      }

      if (this.editingRename) {
        Row() {
          TextInput({ text: this.renameText })
            .layoutWeight(1)
            .fontSize(KotoliaTheme.bodyMedium)
            .backgroundColor(KotoliaTheme.surface)
            .borderRadius(KotoliaTheme.cardRadiusSmall)
            .onChange((value: string) => { this.renameText = value; })
          Text(I18n.text(this.store.currentLanguage, 'done'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.primary)
            .margin({ left: KotoliaTheme.spacingMd })
            .onClick(() => {
              if (this.renameText.trim() !== '') {
                this.store.renameSeries(this.seriesId, this.renameText.trim());
              }
              this.editingRename = false;
            })
        }
        .width('100%')
        .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
          bottom: KotoliaTheme.spacingSm })
        .alignItems(VerticalAlign.Center)
      }

      if (this.showAdd) {
        Column() {
          Text(I18n.text(this.store.currentLanguage, 'addToSeries'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.textSecondary)
            .margin({ bottom: KotoliaTheme.spacingSm })
          List() {
            LazyForEach(this.candidateSource, (video: VideoItem) => {
              ListItem() {
                Text(video.title)
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .width('100%')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
                  .onClick(() => {
                    this.store.addToSeries(video.id, this.seriesId);
                    this.showAdd = false;
                  })
              }
            }, (video: VideoItem) => video.id)
          }
          .height(180)
          .scrollBar(BarState.Auto)
        }
        .width('100%')
        .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
          bottom: KotoliaTheme.spacingSm })
      }

      if (this.getSeriesVideos().length === 0) {
        EmptyState({
          title: I18n.text(this.store.currentLanguage, 'noEpisodes'),
          hint: 'Add videos to this series',
          iconResource: $r('sys.media.ohos_ic_public_video')
        }) {
          Button(I18n.text(this.store.currentLanguage, 'addVideo'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(Color.White)
            .backgroundColor(KotoliaTheme.primary)
            .borderRadius(KotoliaTheme.cardRadiusSmall)
            .onClick(() => { this.showAdd = true;
              this.candidateSource.setItems(this.candidates()); })
        }
      } else {
        List() {
          LazyForEach(this.episodeSource, (video: VideoItem) => {
            ListItem() {
              Row() {
                Row() {
                  Text(`${video.episodeNumber || 1}`)
                    .fontSize(KotoliaTheme.bodyLarge)
                    .fontColor(KotoliaTheme.primary)
                    .fontWeight(FontWeight.Bold)
                    .width(40)

                  if (video.thumbnailUri) {
                    Image(video.thumbnailUri)
                      .width(80)
                      .height(45)
                      .objectFit(ImageFit.Cover)
                      .borderRadius(KotoliaTheme.thumbnailRadius)
                  } else {
                    Column() {
                      Image($r('sys.media.ohos_ic_public_video'))
                        .width(KotoliaTheme.iconSmall)
                        .height(KotoliaTheme.iconSmall)
                        .fillColor(KotoliaTheme.textHint)
                    }
                    .width(80)
                    .height(45)
                    .backgroundColor(KotoliaTheme.surface)
                    .borderRadius(KotoliaTheme.thumbnailRadius)
                    .justifyContent(FlexAlign.Center)
                  }

                  Column() {
                    Text(video.title)
                      .fontSize(KotoliaTheme.bodyMedium)
                      .fontColor(KotoliaTheme.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(Format.clock(video.durationMs))
                      .fontSize(KotoliaTheme.caption)
                      .fontColor(KotoliaTheme.textSecondary)
                      .margin({ top: 2 })
                    if (video.hasSubtitles) {
                      Text('CC')
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(KotoliaTheme.primary)
                    }
                  }
                  .layoutWeight(1)
                  .alignItems(HorizontalAlign.Start)
                  .padding({ left: KotoliaTheme.spacingSm })
                }
                .layoutWeight(1)
                .alignItems(VerticalAlign.Center)
                .onClick(() => { this.store.startPlayback(video.id); })

                Image($r('sys.media.ohos_ic_public_arrow_down'))
                  .width(KotoliaTheme.iconSmall)
                  .height(KotoliaTheme.iconSmall)
                  .fillColor(KotoliaTheme.textHint)
                  .onClick(() => { this.moveEpisode(video.id, 1); })
                Image($r('sys.media.ohos_ic_public_arrow_down'))
                  .width(KotoliaTheme.iconSmall)
                  .height(KotoliaTheme.iconSmall)
                  .fillColor(KotoliaTheme.textHint)
                  .rotate({ angle: 180 })
                  .margin({ left: KotoliaTheme.spacingSm })
                  .onClick(() => { this.moveEpisode(video.id, -1); })
              }
              .width('100%')
              .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
                        top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .alignItems(VerticalAlign.Center)
            }
          }, (video: VideoItem) => video.id)
        }
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }

  private candidates(): VideoItem[] {
    return this.store.videos.filter((video: VideoItem) => !video.seriesId);
  }

  private moveEpisode(videoId: string, delta: number): void {
    const list = this.getSeriesVideos();
    const from = list.findIndex((video: VideoItem) => video.id === videoId);
    const to = from + delta;
    if (from < 0 || to < 0 || to >= list.length) return;
    const ids = list.map((video: VideoItem) => video.id);
    const moved = ids[from];
    ids[from] = ids[to];
    ids[to] = moved;
    this.store.reorderSeries(this.seriesId, ids);
  }

  private confirmDissolve(): void {
    const ctx = this.getUIContext();
    ctx.showAlertDialog({
      title: I18n.text(this.store.currentLanguage, 'dissolveSeries'),
      message: 'Episodes return to their folder.',
      primaryButton: {
        value: I18n.text(this.store.currentLanguage, 'cancel'),
        action: () => {}
      },
      secondaryButton: {
        value: I18n.text(this.store.currentLanguage, 'remove'),
        fontColor: KotoliaTheme.error,
        action: () => { this.store.dissolveSeries(this.seriesId); }
      }
    });
  }

  private getSeries(): Series | undefined {
    return this.store.series.find(s => s.id === this.seriesId);
  }

  private getSeriesName(): string {
    return this.getSeries()?.name || 'Series';
  }

  private getSeriesVideos(): VideoItem[] {
    return this.store.videos
      .filter(v => v.seriesId === this.seriesId)
      .sort((a, b) => (a.episodeNumber || 0) - (b.episodeNumber || 0));
  }
}
