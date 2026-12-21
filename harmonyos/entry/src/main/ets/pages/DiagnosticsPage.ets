// DiagnosticsPage - Diagnostic log export

import { LibraryStore } from '../model/LibraryStore';
import { DiagnosticEvent } from '../model/DataTypes';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, GroupCard } from '../common/Components';

@ComponentV2
export struct DiagnosticsPage {
  @Require @Param store: LibraryStore;
  @Local isExporting: boolean = false;

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'diagnostics'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          // Export
          GroupCard({ title: 'Export' }) {
            Column() {
              Text(I18n.text(this.store.currentLanguage, 'diagnosticsDescLong'))
                .fontSize(KotoliaTheme.bodySmall)
                .fontColor(KotoliaTheme.textSecondary)
                .margin({ bottom: KotoliaTheme.spacingMd })

              Row() {
                Button('Export Diagnostics')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(Color.White)
                  .backgroundColor(KotoliaTheme.primary)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .enabled(!this.isExporting)
                  .onClick(() => {
                    this.isExporting = true;
                    const data = this.store.exportDiagnostics();
                    this.isExporting = false;
                    if (data) {
                      this.store.showToast('Diagnostics exported', 'success');
                    } else {
                      this.store.showToast('Export failed', 'error');
                    }
                  })

                if (this.isExporting) {
                  LoadingProgress()
                    .width(KotoliaTheme.iconSmall)
                    .height(KotoliaTheme.iconSmall)
                    .color(KotoliaTheme.primary)
                    .margin({ left: KotoliaTheme.spacingSm })
                }
              }
            }
          }

          // Recent events
          if (this.store.diagnosticEvents.length > 0) {
            GroupCard({ title: 'Recent Events' }) {
              Column() {
                ForEach(this.store.diagnosticEvents.slice(-20).reverse(),
                  (event: DiagnosticEvent) => {
                    Row() {
                      Text(new Date(event.timestamp).toISOString().substring(11, 19))
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(KotoliaTheme.textSecondary)
                        .width(70)
                      Text(event.severity.toUpperCase())
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(this.getSeverityColor(event.severity))
                        .width(50)
                      Text(event.eventName)
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(KotoliaTheme.textPrimary)
                        .layoutWeight(1)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .width('100%')
                    .padding({ top: 4, bottom: 4 })
                    .alignItems(VerticalAlign.Center)
                  }, (event: DiagnosticEvent) => `${event.timestamp}`)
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
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }

  private getSeverityColor(severity: string): string {
    switch (severity) {
      case 'error': return KotoliaTheme.error;
      case 'warning': return KotoliaTheme.warning;
      default: return KotoliaTheme.info;
    }
  }
}