// EditCuePage - Subtitle cue editor

import { LibraryStore } from '../model/LibraryStore';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, GroupCard } from '../common/Components';
import { Format } from '../common/Format';

@ComponentV2
export struct EditCuePage {
  @Require @Param store: LibraryStore;
  @Local cueId: string = '';
  @Local editText: string = '';
  @Local editTranslatedText: string = '';
  @Local editSpeaker: string = '';
  @Local editStartMs: number = 0;
  @Local editEndMs: number = 0;

  aboutToAppear(): void {
    const cue = this.store.subtitleCues.find(c => c.id === this.cueId);
    if (cue) {
      this.editText = cue.text;
      this.editTranslatedText = cue.translatedText || '';
      this.editSpeaker = cue.speaker || '';
      this.editStartMs = cue.startMs;
      this.editEndMs = cue.endMs;
    }
  }

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'editSubtitle'), showBack: true,
        onBack: () => { /* Navigate back */ } })

      Scroll() {
        Column() {
          // Text
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'textLabel') }) {
            Column() {
              TextArea({ placeholder: 'Original text', text: this.editText })
                .width('100%')
                .height(80)
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.textPrimary)
                .backgroundColor(KotoliaTheme.surface)
                .borderRadius(KotoliaTheme.cardRadiusSmall)
                .onChange((value: string) => { this.editText = value; })
            }
          }

          // Translation
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'translation') }) {
            Column() {
              TextArea({ placeholder: 'Translated text', text: this.editTranslatedText })
                .width('100%')
                .height(80)
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.textPrimary)
                .backgroundColor(KotoliaTheme.surface)
                .borderRadius(KotoliaTheme.cardRadiusSmall)
                .onChange((value: string) => { this.editTranslatedText = value; })
            }
          }

          // Speaker
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'speaker') }) {
            Column() {
              TextInput({ placeholder: 'Speaker label', text: this.editSpeaker })
                .width('100%')
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.textPrimary)
                .backgroundColor(KotoliaTheme.surface)
                .borderRadius(KotoliaTheme.cardRadiusSmall)
                .onChange((value: string) => { this.editSpeaker = value; })
            }
          }

          // Timing
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'timing') }) {
            Column() {
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'startLabel'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text(Format.srtTime(this.editStartMs))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              Row() {
                Text(I18n.text(this.store.currentLanguage, 'endLabel'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text(Format.srtTime(this.editEndMs))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
            }
          }

          // Save buttons
          Row() {
            Button(I18n.text(this.store.currentLanguage, 'saveNewVersion'))
              .fontSize(KotoliaTheme.bodyMedium)
              .fontColor(Color.White)
              .backgroundColor(KotoliaTheme.primary)
              .borderRadius(KotoliaTheme.cardRadiusSmall)
              .layoutWeight(1)
              .onClick(() => {
                this.store.editCue(this.cueId, this.editText,
                  this.editTranslatedText, this.editSpeaker,
                  this.editStartMs, this.editEndMs);
                this.store.showToast('Saved as new version', 'success');
              })

            Button(I18n.text(this.store.currentLanguage, 'overwriteCurrent'))
              .fontSize(KotoliaTheme.bodyMedium)
              .fontColor(KotoliaTheme.textSecondary)
              .backgroundColor(KotoliaTheme.surface)
              .borderRadius(KotoliaTheme.cardRadiusSmall)
              .layoutWeight(1)
              .margin({ left: KotoliaTheme.spacingSm })
              .onClick(() => {
                this.store.editCue(this.cueId, this.editText,
                  this.editTranslatedText, this.editSpeaker,
                  this.editStartMs, this.editEndMs);
                this.store.showToast('Saved', 'success');
              })
          }
          .width('100%')
          .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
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