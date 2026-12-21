// SubtitleSettingsPage - Subtitle display and generation settings

import { LibraryStore } from '../model/LibraryStore';
import { I18n } from '../common/I18n';
import { KotoliaTheme, SubtitleMode } from '../common/Theme';
import { PageHeader, GroupCard, SwitchRow } from '../common/Components';

@ComponentV2
export struct SubtitleSettingsPage {
  @Require @Param store: LibraryStore;

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'subtitles'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          // Auto-generation
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'autoGeneration') }) {
            Column() {
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'autoGenerateSubs'),
                description: I18n.text(this.store.currentLanguage, 'autoGenerateSubsDesc'),
                isOn: this.store.preferences.autoGenerateSubtitles,
                onToggle: (v: boolean) => this.store.updatePreference('autoGenerateSubtitles', v)
              })
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'speakerSeparation'),
                description: I18n.text(this.store.currentLanguage, 'speakerSeparationDesc'),
                isOn: this.store.preferences.speakerSeparation,
                onToggle: (v: boolean) => this.store.updatePreference('speakerSeparation', v)
              })

              // Translation target
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'translationTarget'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Select([
                  { value: I18n.text(this.store.currentLanguage, 'langChinese') },
                  { value: I18n.text(this.store.currentLanguage, 'langEnglish') },
                  { value: I18n.text(this.store.currentLanguage, 'langJapanese') }
                ])
                  .fontColor(KotoliaTheme.textPrimary)
                  .selected(this.store.preferences.translationTarget === 'zh' ? 0 :
                    this.store.preferences.translationTarget === 'en' ? 1 : 2)
                  .value(I18n.text(this.store.currentLanguage,
                    this.store.preferences.translationTarget === 'zh' ? 'langChinese' :
                      this.store.preferences.translationTarget === 'en' ? 'langEnglish' : 'langJapanese'))
                  .onSelect((index: number) => {
                    const targets = ['zh', 'en', 'ja'];
                    this.store.updatePreference('translationTarget', targets[index]);
                  })
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
            }
          }

          // Display
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'display') }) {
            Column() {
              // Subtitle mode
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'subtitleMode'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Select([
                  { value: I18n.text(this.store.currentLanguage, 'bilingual') },
                  { value: I18n.text(this.store.currentLanguage, 'originalOnly') },
                  { value: I18n.text(this.store.currentLanguage, 'translationOnly') },
                  { value: I18n.text(this.store.currentLanguage, 'hidden') }
                ])
                  .fontColor(KotoliaTheme.textPrimary)
                  .selected(this.getSubtitleModeIndex())
                  .value(I18n.text(this.store.currentLanguage,
                    this.store.preferences.subtitleMode === 'bilingual' ? 'bilingual' :
                      this.store.preferences.subtitleMode === 'original' ? 'originalOnly' :
                        this.store.preferences.subtitleMode === 'translation' ? 'translationOnly' : 'hidden'))
                  .onSelect((index: number) => {
                    const modes = [SubtitleMode.Bilingual, SubtitleMode.Original,
                      SubtitleMode.Translation, SubtitleMode.Hidden];
                    this.store.updatePreference('subtitleMode', modes[index]);
                  })
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              // Font size
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'subtitleFontSize'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Slider({
                  value: this.store.preferences.subtitleFontSize,
                  min: 12, max: 32, step: 2,
                  style: SliderStyle.InSet
                })
                  .width(120)
                  .trackColor(KotoliaTheme.progressTrack)
                  .selectedColor(KotoliaTheme.primary)
                  .onChange((value: number) => {
                    this.store.updatePreference('subtitleFontSize', value);
                  })
                Text(`${this.store.preferences.subtitleFontSize}`)
                  .fontSize(KotoliaTheme.bodySmall)
                  .fontColor(KotoliaTheme.primary)
                  .width(30)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .alignItems(VerticalAlign.Center)

              // Box position
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'subtitleBoxPosition'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Select([
                  { value: I18n.text(this.store.currentLanguage, 'positionBottom') },
                  { value: I18n.text(this.store.currentLanguage, 'positionTop') }
                ])
                  .fontColor(KotoliaTheme.textPrimary)
                  .selected(this.store.preferences.subtitleBoxPosition === 'bottom' ? 0 : 1)
                  .value(I18n.text(this.store.currentLanguage,
                    this.store.preferences.subtitleBoxPosition === 'bottom' ? 'positionBottom' : 'positionTop'))
                  .onSelect((index: number) => {
                    this.store.updatePreference('subtitleBoxPosition',
                      index === 0 ? 'bottom' : 'top');
                  })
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

  private getSubtitleModeIndex(): number {
    const modes = [SubtitleMode.Bilingual, SubtitleMode.Original,
      SubtitleMode.Translation, SubtitleMode.Hidden];
    return modes.indexOf(this.store.preferences.subtitleMode as SubtitleMode);
  }
}