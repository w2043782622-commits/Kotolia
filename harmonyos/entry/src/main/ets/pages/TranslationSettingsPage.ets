// TranslationSettingsPage - Translation style and options

import { LibraryStore } from '../model/LibraryStore';
import { I18n } from '../common/I18n';
import { KotoliaTheme, TranslationStyle } from '../common/Theme';
import { PageHeader, GroupCard, SwitchRow } from '../common/Components';

interface TranslationStyleOption {
  style: TranslationStyle;
  label: string;
  desc: string;
}

@ComponentV2
export struct TranslationSettingsPage {
  @Require @Param store: LibraryStore;

  private styleOptions(): TranslationStyleOption[] {
    return [
      { style: TranslationStyle.Natural, label: I18n.text(this.store.currentLanguage, 'styleNatural'),
        desc: I18n.text(this.store.currentLanguage, 'styleNaturalDesc') },
      { style: TranslationStyle.Literal, label: I18n.text(this.store.currentLanguage, 'styleLiteral'),
        desc: I18n.text(this.store.currentLanguage, 'styleLiteralDesc') },
      { style: TranslationStyle.Concise, label: I18n.text(this.store.currentLanguage, 'styleConcise'),
        desc: I18n.text(this.store.currentLanguage, 'styleConciseDesc') }
    ];
  }

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'translation'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          // Translation style
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'translationStyle') }) {
            Column() {
              ForEach(this.styleOptions(), (item: TranslationStyleOption) => {
                Row() {
                  Column() {
                    Text(item.label)
                      .fontSize(KotoliaTheme.bodyMedium)
                      .fontColor(KotoliaTheme.textPrimary)
                    Text(item.desc)
                      .fontSize(KotoliaTheme.caption)
                      .fontColor(KotoliaTheme.textSecondary)
                      .margin({ top: 2 })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  Radio({ value: String(item.style), group: 'translationStyle' })
                    .checked(this.store.preferences.translationStyle === item.style)
                    .onChange((isChecked: boolean) => {
                      if (isChecked) {
                        this.store.updatePreference('translationStyle', item.style);
                      }
                    })
                }
                .width('100%')
                .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              }, (item: TranslationStyleOption) => String(item.style))
            }
          }

          // Options
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'options') }) {
            Column() {
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'onlyTranslateForeign'),
                description: I18n.text(this.store.currentLanguage, 'onlyTranslateForeignDesc'),
                isOn: this.store.preferences.onlyTranslateForeign,
                onToggle: (v: boolean) => this.store.updatePreference('onlyTranslateForeign', v)
              })

              // Context lines
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'contextLines'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text(`${this.store.preferences.contextLines}`)
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
                Slider({
                  value: this.store.preferences.contextLines,
                  min: 0, max: 10, step: 1,
                  style: SliderStyle.InSet
                })
                  .width(100)
                  .trackColor(KotoliaTheme.progressTrack)
                  .selectedColor(KotoliaTheme.primary)
                  .onChange((value: number) => {
                    this.store.updatePreference('contextLines', value);
                  })
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .alignItems(VerticalAlign.Center)
            }
          }

          // Custom prompt
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'customPrompt') }) {
            Column() {
              TextArea({ placeholder: I18n.text(this.store.currentLanguage, 'customPromptPlaceholder'),
                text: this.store.preferences.customPrompt })
                .width('100%')
                .height(120)
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.textPrimary)
                .backgroundColor(KotoliaTheme.surface)
                .borderRadius(KotoliaTheme.cardRadiusSmall)
                .onChange((value: string) => {
                  this.store.updatePreference('customPrompt', value);
                })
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