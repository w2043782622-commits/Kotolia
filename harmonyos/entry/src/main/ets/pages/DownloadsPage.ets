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

  private canceledDownloads(): DownloadTask[] {
    return this.store.downloadTasks.filter(t => t.status === DownloadStatus.Canceled);
  }

  private downloadedVideos(): VideoItem[] {
    return this.store.videos.filter(v => v.kind === 'downloaded');
  }

  private totalDownloadBytes(): number {
    const tasks = this.store.downloadTasks;
    let total = 0;
    for (let i = 0; i < tasks.length; i++) {
      const task = tasks[i];
      total += task.totalBytes > 0 ? task.totalBytes : task.downloadedBytes;
    }
    return total;
  }

  build() {
    Column() {
      PageHeader({
        title: I18n.text(this.store.currentLanguage, 'downloads'),
        showBack: true,
        onBack: () => { this.store.hideSettings(); }
      })

      if (this.store.downloadTasks.length === 0 && this.downloadedVideos().length === 0) {
        EmptyState({
          title: I18n.text(this.store.currentLanguage, 'noDownloads'),
          hint: I18n.text(this.store.currentLanguage, 'downloadsHint'),
          iconResource: $r('sys.media.ohos_ic_public_arrow_down')
        }) {
          Button(I18n.text(this.store.currentLanguage, 'openBrowser'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(Color.White)
            .backgroundColor(KotoliaTheme.primary)
            .borderRadius(KotoliaTheme.cardRadiusSmall)
            .onClick(() => { this.store.showBrowser(); })
        }
      } else {
        Scroll() {
          Column() {
            this.SummaryHeader()

            if (this.activeDownloads().length > 0) {
              GroupCard({ title: I18n.text(this.store.currentLanguage, 'activeDownloads') }) {
                Column() {
                  ForEach(this.activeDownloads(), (task: DownloadTask) => {
                    this.DownloadRow(task)
                  }, (task: DownloadTask) => task.id)
                }
              }
            }

            if (this.completedDownloads().length > 0) {
              GroupCard({ title: I18n.text(this.store.currentLanguage, 'completed') }) {
                Column() {
                  ForEach(this.completedDownloads(), (task: DownloadTask) => {
                    this.DownloadRow(task)
                  }, (task: DownloadTask) => task.id)
                }
              }
            }

            if (this.failedDownloads().length > 0) {
              GroupCard({ title: I18n.text(this.store.currentLanguage, 'failed') }) {
                Column() {
                  ForEach(this.failedDownloads(), (task: DownloadTask) => {
                    this.DownloadRow(task)
                  }, (task: DownloadTask) => task.id)
                }
              }
            }

            if (this.canceledDownloads().length > 0) {
              GroupCard({ title: I18n.text(this.store.currentLanguage, 'canceled') }) {
                Column() {
                  ForEach(this.canceledDownloads(), (task: DownloadTask) => {
                    this.DownloadRow(task)
                  }, (task: DownloadTask) => task.id)
                }
              }
            }

            if (this.downloadedVideos().length > 0) {
              GroupCard({
                title: I18n.text(this.store.currentLanguage, 'downloaded') + ' · ' + this.downloadedVideos().length
              }) {
                Column() {
                  ForEach(this.downloadedVideos(), (video: VideoItem) => {
                    this.DownloadedRow(video)
                  }, (video: VideoItem) => video.id)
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
  SummaryHeader() {
    Row() {
      Column() {
        Text(I18n.text(this.store.currentLanguage, 'activeDownloads'))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textSecondary)
        Text(this.activeDownloads().length.toString())
          .fontSize(KotoliaTheme.titleMedium)
          .fontWeight(FontWeight.Medium)
          .fontColor(KotoliaTheme.textPrimary)
          .margin({ top: KotoliaTheme.spacingXs })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Column() {
        Text(I18n.text(this.store.currentLanguage, 'downloadTotal'))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textSecondary)
        Text(Format.fileSize(this.totalDownloadBytes()))
          .fontSize(KotoliaTheme.titleMedium)
          .fontWeight(FontWeight.Medium)
          .fontColor(KotoliaTheme.textPrimary)
          .margin({ top: KotoliaTheme.spacingXs })
      }
      .alignItems(HorizontalAlign.End)
      .layoutWeight(1)
    }
    .width('100%')
    .padding(KotoliaTheme.spacingLg)
    .margin({
      left: KotoliaTheme.spacingLg,
      right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingSm,
      bottom: KotoliaTheme.spacingSm
    })
    .backgroundColor(KotoliaTheme.cardBg)
    .borderRadius(KotoliaTheme.cardRadius)
    .alignItems(VerticalAlign.Center)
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
          .margin({ top: KotoliaTheme.spacingXs })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Text(I18n.text(this.store.currentLanguage, 'play'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.primary)
        .height(48)
        .constraintSize({ minWidth: 48 })
        .textAlign(TextAlign.Center)
        .padding({ left: KotoliaTheme.spacingSm, right: KotoliaTheme.spacingSm })
        .accessibilityText(I18n.text(this.store.currentLanguage, 'play'))
        .accessibilityDescription(I18n.text(this.store.currentLanguage, 'play'))
        .onClick(() => { this.store.startPlayback(video.id); })
    }
    .width('100%')
    .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
    .alignItems(VerticalAlign.Center)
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
            .margin({ top: KotoliaTheme.spacingXs })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Text(this.getStatusLabel(task.status))
          .fontSize(KotoliaTheme.caption)
          .fontColor(this.getStatusColor(task.status))
          .margin({ left: KotoliaTheme.spacingSm })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (task.totalBytes > 0 || task.downloadedBytes > 0) {
        ProgressIndicator({
          label: task.progress.toString() + '%',
          progress: task.progress,
          totalSize: Format.fileSize(task.totalBytes),
          downloadedSize: Format.fileSize(task.downloadedBytes),
          speed: task.status === DownloadStatus.Active ? Format.speed(task.speedBytesPerSec) : ''
        })
      }

      this.ActionRow(task)
    }
    .width('100%')
    .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
  }

  @Builder
  ActionRow(task: DownloadTask) {
    if (task.status === DownloadStatus.Active) {
      Row() {
        this.ActionButton(I18n.text(this.store.currentLanguage, 'pause'),
          KotoliaTheme.textSecondary, () => { this.store.pauseDownload(task.id); })
        this.ActionButton(I18n.text(this.store.currentLanguage, 'cancel'),
          KotoliaTheme.error, () => { this.store.cancelDownload(task.id); })
      }
      .margin({ top: KotoliaTheme.spacingXs })
    } else if (task.status === DownloadStatus.Paused) {
      Row() {
        this.ActionButton(I18n.text(this.store.currentLanguage, 'resume'),
          KotoliaTheme.primary, () => { this.store.resumeDownload(task.id); })
        this.ActionButton(I18n.text(this.store.currentLanguage, 'cancel'),
          KotoliaTheme.error, () => { this.store.cancelDownload(task.id); })
      }
      .margin({ top: KotoliaTheme.spacingXs })
    } else if (task.status === DownloadStatus.Completed) {
      Row() {
        if (task.videoId !== undefined && task.videoId !== '') {
          this.ActionButton(I18n.text(this.store.currentLanguage, 'play'),
            KotoliaTheme.primary, () => {
              const id = task.videoId;
              if (id !== undefined) this.store.startPlayback(id);
            })
        }
        if (!task.savedToLibrary) {
          this.ActionButton(I18n.text(this.store.currentLanguage, 'saveToLibrary'),
            KotoliaTheme.primary, () => { this.store.saveDownloadToLibrary(task.id); })
        }
      }
      .margin({ top: KotoliaTheme.spacingXs })
    } else if (task.status === DownloadStatus.Failed ||
      task.status === DownloadStatus.Canceled) {
      Row() {
        this.ActionButton(I18n.text(this.store.currentLanguage, 'retry'),
          KotoliaTheme.primary, () => { this.store.resumeDownload(task.id); })
      }
      .margin({ top: KotoliaTheme.spacingXs })
    }
  }

  @Builder
  ActionButton(label: string, color: string, action: () => void) {
    Button(label)
      .fontSize(KotoliaTheme.bodyMedium)
      .fontColor(color)
      .backgroundColor(Color.Transparent)
      .height(48)
      .constraintSize({ minWidth: 48 })
      .padding({
        left: KotoliaTheme.spacingMd,
        right: KotoliaTheme.spacingMd
      })
      .margin({ right: KotoliaTheme.spacingXs })
      .accessibilityText(label)
      .accessibilityDescription(label)
      .onClick(() => { action(); })
  }

  private getStatusLabel(status: DownloadStatus): string {
    switch (status) {
      case DownloadStatus.Active: return I18n.text(this.store.currentLanguage, 'downloading');
      case DownloadStatus.Paused: return I18n.text(this.store.currentLanguage, 'paused');
      case DownloadStatus.Completed: return I18n.text(this.store.currentLanguage, 'completed');
      case DownloadStatus.Failed: return I18n.text(this.store.currentLanguage, 'failed');
      case DownloadStatus.Canceled: return I18n.text(this.store.currentLanguage, 'canceled');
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


