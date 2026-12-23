// BrowsingSettingsPage - Browser and web video settings

import { LibraryStore } from '../model/LibraryStore';
import { I18n } from '../common/I18n';
import { KotoliaTheme, SearchEngine } from '../common/Theme';
import { PageHeader, GroupCard, SwitchRow } from '../common/Components';

@ComponentV2
export struct BrowsingSettingsPage {
  @Require @Param store: LibraryStore;

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'browsing'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          // General
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'general') }) {
            Column() {
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'adBlock'),
                description: I18n.text(this.store.currentLanguage, 'adBlockDesc'),
                isOn: this.store.adBlockEnabled,
                onToggle: (v: boolean) => {
                  this.store.adBlockEnabled = v;
                  this.store.updatePreference('adBlockEnabled', v);
                }
              })
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'inlinePlayer'),
                description: I18n.text(this.store.currentLanguage, 'inlinePlayerDesc'),
                isOn: this.store.preferences.inlinePlayerDefault,
                onToggle: (v: boolean) => this.store.updatePreference('inlinePlayerDefault', v)
              })

              // Search engine
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'defaultSearchEngine'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Select([
                  { value: 'Bing' },
                  { value: 'Baidu' },
                  { value: 'Google' },
                  { value: 'DuckDuckGo' }
                ])
                  .fontColor(KotoliaTheme.textPrimary)
                  .selected(this.getSearchEngineIndex())
                  .value(this.store.preferences.defaultSearchEngine === 'bing' ? 'Bing' :
                    this.store.preferences.defaultSearchEngine === 'baidu' ? 'Baidu' :
                      this.store.preferences.defaultSearchEngine === 'google' ? 'Google' : 'DuckDuckGo')
                  .onSelect((index: number) => {
                    const engines = [SearchEngine.Bing, SearchEngine.Baidu,
                      SearchEngine.Google, SearchEngine.DuckDuckGo];
                    this.store.updatePreference('defaultSearchEngine', engines[index]);
                  })
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
            }
          }

          // Play history
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'playHistory') }) {
            Column() {
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'keepPlayHistory'),
                description: I18n.text(this.store.currentLanguage, 'keepPlayHistoryDesc'),
                isOn: this.store.preferences.playHistoryEnabled,
                onToggle: (v: boolean) => this.store.updatePreference('playHistoryEnabled', v)
              })

              Row() {
                Text(I18n.text(this.store.currentLanguage, 'historyDuration'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Select([
                  { value: I18n.text(this.store.currentLanguage, 'days7') },
                  { value: I18n.text(this.store.currentLanguage, 'days30') },
                  { value: I18n.text(this.store.currentLanguage, 'months3') },
                  { value: I18n.text(this.store.currentLanguage, 'year1') },
                  { value: I18n.text(this.store.currentLanguage, 'forever') }
                ])
                  .fontColor(KotoliaTheme.textPrimary)
                  .selected(this.getHistoryDurationIndex())
                  .value(I18n.text(this.store.currentLanguage,
                    this.store.preferences.playHistoryDurationDays === 7 ? 'days7' :
                      this.store.preferences.playHistoryDurationDays === 30 ? 'days30' :
                        this.store.preferences.playHistoryDurationDays === 90 ? 'months3' :
                          this.store.preferences.playHistoryDurationDays === 365 ? 'year1' : 'forever'))
                  .onSelect((index: number) => {
                    const durations = [7, 30, 90, 365, -1];
                    this.store.updatePreference('playHistoryDurationDays', durations[index]);
                  })
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              if (this.store.playHistory.length > 0) {
                Button('Clear History')
                  .fontSize(KotoliaTheme.bodySmall)
                  .fontColor(KotoliaTheme.error)
                  .backgroundColor(Color.Transparent)
                  .onClick(() => { this.store.clearPlayHistory(); })
              }
            }
          }

          // Browsing history
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'history') }) {
            Column() {
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'history'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Button(I18n.text(this.store.currentLanguage, 'clear'))
                  .fontSize(KotoliaTheme.bodySmall)
                  .fontColor(this.store.browseHistory.length > 0 ?
                    KotoliaTheme.error : KotoliaTheme.textHint)
                  .backgroundColor(Color.Transparent)
                  .enabled(this.store.browseHistory.length > 0)
                  .onClick(() => { this.store.clearBrowseHistory(); })
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .alignItems(VerticalAlign.Center)
            }
          }

          // Web video scripts
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'webVideoScripts') }) {
            Column() {
              Row() {
                Column() {
                  Text(I18n.text(this.store.currentLanguage, 'manageScripts'))
                    .fontSize(KotoliaTheme.bodyMedium)
                    .fontColor(KotoliaTheme.textPrimary)
                  Text(this.store.userScripts.length === 0 ?
                    I18n.text(this.store.currentLanguage, 'noScripts') :
                    `${this.store.userScripts.length} ` +
                      I18n.text(this.store.currentLanguage, 'scriptsInstalled'))
                    .fontSize(KotoliaTheme.caption)
                    .fontColor(KotoliaTheme.textSecondary)
                    .margin({ top: 2 })
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Image($r('sys.media.ohos_ic_public_arrow_right'))
                  .width(KotoliaTheme.iconSmall)
                  .height(KotoliaTheme.iconSmall)
                  .fillColor(KotoliaTheme.textHint)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .alignItems(VerticalAlign.Center)
              .onClick(() => { this.store.showSettings('userScripts'); })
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

  private getSearchEngineIndex(): number {
    const engines = [SearchEngine.Bing, SearchEngine.Baidu,
      SearchEngine.Google, SearchEngine.DuckDuckGo];
    return engines.indexOf(this.store.preferences.defaultSearchEngine as SearchEngine);
  }

  private getHistoryDurationIndex(): number {
    const durations = [7, 30, 90, 365, -1];
    return durations.indexOf(this.store.preferences.playHistoryDurationDays);
  }
}