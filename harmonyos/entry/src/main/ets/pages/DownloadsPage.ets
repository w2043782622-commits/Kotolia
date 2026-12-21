// DownloadsPage - Download management page

import { LibraryStore } from '../model/LibraryStore';
import { DownloadTask, VideoItem } from '../model/DataTypes';
import { KotoliaTheme, DownloadStatus } from '../common/Theme';
import { PageHeader, GroupCard, ProgressIndicator, EmptyState } from '../common/Components';
import { Format } from '../common/Format';
import { I18n } from '../common/I18n';

@ComponentV2
export struct DownloadsPage {
  @Require @Param store: LibraryStore;

  private activeDownloads(): DownloadTask[] {
    return this.store.downloadTasks.filter(
      t => t.status === DownloadStatus.Active || t.status === DownloadStatus.Paused
    );
  }

  private completedDownloads(): DownloadTask[] {
    return this.store.downloadTasks.filter(t => t.status === DownloadStatus.Completed);
  }

  private failedDownloads(): DownloadTask[] {
    return this.store.downloadTasks.filter(t => t.status === DownloadStatus.Failed);
  }

  private downloadedVideos(): VideoItem[] {
    return this.store.videos.filter(v => v.kind === 'downloaded');
  }

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'downloads'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      if (this.store.downloadTasks.length === 0 && this.downloadedVideos().length === 0) {
        EmptyState({
          title: I18n.text(this.store.currentLanguage, 'noDownloads'),
          hint: 'Downloads from the browser will appear here',
          iconResource: $r('sys.media.ohos_ic_public_arrow_down')
        }) {
          Button('Open Browser')
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(Color.White)
            .backgroundColor(KotoliaTheme.primary)
            .borderRadius(KotoliaTheme.cardRadiusSmall)
            .onClick(() => { this.store.showBrowser(); })
        }
      } else {
        Scroll() {
          Column() {
            // Active downloads
            if (this.activeDownloads().length > 0) {
              GroupCard({ title: I18n.text(this.store.currentLanguage, 'activeDownloads') }) {
                Column() {
                  ForEach(this.activeDownloads(), (task: DownloadTask) => {
                    this.DownloadRow(task)
                  }, (task: DownloadTask) => task.id)
                }
              }
            }

            // Completed downloads
            if (this.completedDownloads().length > 0) {
              GroupCard({ title: I18n.text(this.store.currentLanguage, 'completed') }) {
                Column() {
                  ForEach(this.completedDownloads(), (task: DownloadTask) => {
                    this.DownloadRow(task)
                  }, (task: DownloadTask) => task.id)
                }
              }
            }

            // Downloaded videos
            if (this.downloadedVideos().length > 0) {
              GroupCard({ title: I18n.text(this.store.currentLanguage, 'downloaded') + ' · ' + this.downloadedVideos().length }) {
                Column() {
                  ForEach(this.downloadedVideos(), (video: VideoItem) => {
                    this.DownloadedRow(video)
                  }, (video: VideoItem) => video.id)
                }
              }
            }

            // Failed downloads
            if (this.failedDownloads().length > 0) {
              GroupCard({ title: I18n.text(this.store.currentLanguage, 'failed') }) {
                Column() {
                  ForEach(this.failedDownloads(), (task: DownloadTask) => {
                    this.DownloadRow(task)
                  }, (task: DownloadTask) => task.id)
                }
              }
            }
          }
          .padding({ bottom: KotoliaTheme.spacingXxl })
        }
        .scrollable(ScrollDirection.Vertical)
          .edgeEffect(EdgeEffect.Spring)
        .layoutWeight(1)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }

  @Builder
  DownloadedRow(video: VideoItem) {
    Row() {
      Column() {
        Text(video.title !== '' ? video.title : video.uri)
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textPrimary)
          .fontWeight(FontWeight.Medium)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(Format.fileSize(video.sizeBytes))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textSecondary)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(I18n.text(this.store.currentLanguage, 'play'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.primary)
        .onClick(() => { this.store.startPlayback(video.id); })
    }
    .width('100%')
    .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
  }

  @Builder
  DownloadRow(task: DownloadTask) {
    Column() {
      Row() {
        Column() {
          Text(task.title)
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.textPrimary)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(task.url)
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        // Status badge
        Text(this.getStatusLabel(task.status))
          .fontSize(KotoliaTheme.caption)
          .fontColor(this.getStatusColor(task.status))
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Progress
      if (task.status === DownloadStatus.Active) {
        ProgressIndicator({
          progress: task.progress,
          totalSize: Format.fileSize(task.totalBytes),
          downloadedSize: Format.fileSize(task.downloadedBytes),
          speed: Format.speed(task.speedBytesPerSec)
        })
        .margin({ top: KotoliaTheme.spacingSm })

        // Action buttons
        Row() {
          Button('Pause')
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.textSecondary)
            .backgroundColor(Color.Transparent)
            .onClick(() => { this.store.pauseDownload(task.id); })

          Button('Cancel')
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.error)
            .backgroundColor(Color.Transparent)
            .onClick(() => { this.store.cancelDownload(task.id); })
        }
        .margin({ top: KotoliaTheme.spacingXs })
      } else if (task.status === DownloadStatus.Paused) {
        Row() {
          Button('Resume')
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.primary)
            .backgroundColor(Color.Transparent)
            .onClick(() => { this.store.resumeDownload(task.id); })

          Button('Cancel')
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.error)
            .backgroundColor(Color.Transparent)
            .onClick(() => { this.store.cancelDownload(task.id); })
        }
        .margin({ top: KotoliaTheme.spacingXs })
      } else if (task.status === DownloadStatus.Completed) {
        if (!task.savedToLibrary) {
          Button('Save to Library')
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.primary)
            .backgroundColor(Color.Transparent)
            .onClick(() => { this.store.saveDownloadToLibrary(task.id); })
        }
      } else if (task.status === DownloadStatus.Failed) {
        Button('Retry')
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.primary)
          .backgroundColor(Color.Transparent)
          .onClick(() => { this.store.resumeDownload(task.id); })
      }
    }
    .width('100%')
    .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
  }

  private getStatusLabel(status: DownloadStatus): string {
    switch (status) {
      case DownloadStatus.Active: return 'In Progress';
      case DownloadStatus.Paused: return 'Paused';
      case DownloadStatus.Completed: return 'Completed';
      case DownloadStatus.Failed: return 'Failed';
      case DownloadStatus.Canceled: return 'Canceled';
      default: return '';
    }
  }

  private getStatusColor(status: DownloadStatus): string {
    switch (status) {
      case DownloadStatus.Active: return KotoliaTheme.info;
      case DownloadStatus.Paused: return KotoliaTheme.warning;
      case DownloadStatus.Completed: return KotoliaTheme.success;
      case DownloadStatus.Failed: return KotoliaTheme.error;
      case DownloadStatus.Canceled: return KotoliaTheme.textSecondary;
      default: return KotoliaTheme.textSecondary;
    }
  }
}