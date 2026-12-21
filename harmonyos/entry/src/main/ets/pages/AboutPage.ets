// AboutPage - App version, updates, and license info

import { LibraryStore } from '../model/LibraryStore';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, GroupCard } from '../common/Components';

@ComponentV2
export struct AboutPage {
  @Require @Param store: LibraryStore;
  @Local isCheckingUpdate: boolean = false;
  @Local updateAvailable: boolean = false;

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'about'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          // App info
          GroupCard({ title: 'Kotolia' }) {
            Column() {
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'version'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text('0.1.0')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textSecondary)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              Row() {
                Text(I18n.text(this.store.currentLanguage, 'platform'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text('HarmonyOS')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textSecondary)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              Row() {
                Text(I18n.text(this.store.currentLanguage, 'license'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text('Apache 2.0')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textSecondary)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
            }
          }

          // Update check
          GroupCard({ title: 'Updates' }) {
            Column() {
              Row() {
                Button('Check for Updates')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(Color.White)
                  .backgroundColor(KotoliaTheme.primary)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .enabled(!this.isCheckingUpdate)
                  .onClick(() => {
                    this.isCheckingUpdate = true;
                    // Simulate update check
                    setTimeout(() => {
                      this.isCheckingUpdate = false;
                      this.updateAvailable = false;
                      this.store.showToast('Up to Date', 'info');
                    }, 2000);
                  })

                if (this.isCheckingUpdate) {
                  LoadingProgress()
                    .width(KotoliaTheme.iconSmall)
                    .height(KotoliaTheme.iconSmall)
                    .color(KotoliaTheme.primary)
                    .margin({ left: KotoliaTheme.spacingSm })
                }
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
            }
          }

          // Links
          GroupCard({ title: 'Links' }) {
            Column() {
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'githubRepo'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
                  .layoutWeight(1)
                Image($r('sys.media.ohos_ic_public_arrow_right'))
                  .width(KotoliaTheme.iconSmall)
                  .height(KotoliaTheme.iconSmall)
                  .fillColor(KotoliaTheme.textHint)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .onClick(() => {
                this.store.showBrowser('https://github.com/QRICHQ/Kotolia');
              })

              Row() {
                Text(I18n.text(this.store.currentLanguage, 'thirdPartyLicenses'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
                  .layoutWeight(1)
                Image($r('sys.media.ohos_ic_public_arrow_right'))
                  .width(KotoliaTheme.iconSmall)
                  .height(KotoliaTheme.iconSmall)
                  .fillColor(KotoliaTheme.textHint)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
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
}