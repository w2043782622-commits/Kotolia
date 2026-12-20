// SeriesDetailPage - Series detail with episode list

import { LibraryStore } from '../model/LibraryStore';
import { VideoItem, Series } from '../model/DataTypes';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, EmptyState } from '../common/Components';
import { Format } from '../common/Format';

@ComponentV2
export struct SeriesDetailPage {
  @Require @Param store: LibraryStore;
  @Local seriesId: string = '';

  build() {
    Column() {
      PageHeader({ title: this.getSeriesName(), showBack: true,
        onBack: () => { /* Navigate back */ } })

      // Cover and info
      if (this.getSeries()) {
        Row() {
          // Cover image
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

          // Info
          Column() {
            Text(this.getSeries()?.name || '')
              .fontSize(KotoliaTheme.titleMedium)
              .fontWeight(FontWeight.Medium)
              .fontColor(KotoliaTheme.textPrimary)
            Text(`${this.getSeries()?.videoCount || 0} episodes`)
              .fontSize(KotoliaTheme.bodySmall)
              .fontColor(KotoliaTheme.textSecondary)
              .margin({ top: KotoliaTheme.spacingXs })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          .padding({ left: KotoliaTheme.spacingMd })
        }
        .width('100%')
        .padding(KotoliaTheme.spacingLg)
      }

      // Episode list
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
        }
      } else {
        List() {
          ForEach(this.getSeriesVideos(), (video: VideoItem) => {
            ListItem() {
              Row() {
                // Episode number
                Text(`${video.episodeNumber || 1}`)
                  .fontSize(KotoliaTheme.bodyLarge)
                  .fontColor(KotoliaTheme.primary)
                  .fontWeight(FontWeight.Bold)
                  .width(40)

                // Thumbnail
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

                // Title and info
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
              .width('100%')
              .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
                        top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .alignItems(VerticalAlign.Center)
              .onClick(() => { this.store.startPlayback(video.id); })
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