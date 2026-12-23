// ModelSettingsPage - AI model management and download

import { LibraryStore } from '../model/LibraryStore';
import { ModelInfo, ModelPack } from '../model/DataTypes';
import { I18n } from '../common/I18n';
import { KotoliaTheme, TranslationBackend } from '../common/Theme';
import { PageHeader, GroupCard, ProgressIndicator, EmptyState } from '../common/Components';
import { Format } from '../common/Format';

@ComponentV2
export struct ModelSettingsPage {
  @Require @Param store: LibraryStore;

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'models'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          GroupCard() {
            Row() {
              Column() {
                Text(I18n.text(this.store.currentLanguage, 'installedModels'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .fontWeight(FontWeight.Medium)
                Text(I18n.text(this.store.currentLanguage, 'installedModelsDesc'))
                  .fontSize(KotoliaTheme.caption)
                  .fontColor(KotoliaTheme.textSecondary)
                  .margin({ top: 2 })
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
            .onClick(() => { this.store.showSettings('installedModels'); })
          }

          // Model packs (presets)
          if (this.store.modelPacks.length > 0) {
            GroupCard({ title: I18n.text(this.store.currentLanguage, 'modelPresets') }) {
              Column() {
                ForEach(this.store.modelPacks, (pack: ModelPack) => {
                  Row() {
                    Column() {
                      Text(pack.name)
                        .fontSize(KotoliaTheme.bodyMedium)
                        .fontColor(KotoliaTheme.textPrimary)
                        .fontWeight(FontWeight.Medium)
                      if (pack.isRecommended) {
                        Text(I18n.text(this.store.currentLanguage, 'recommended'))
                          .fontSize(KotoliaTheme.caption)
                          .fontColor(KotoliaTheme.primary)
                      }
                      Text(pack.description)
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(KotoliaTheme.textSecondary)
                        .margin({ top: 2 })
                      Text(Format.fileSize(pack.totalSizeBytes))
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(KotoliaTheme.textSecondary)
                        .margin({ top: 2 })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    if (pack.isInstalled) {
                      Text(I18n.text(this.store.currentLanguage, 'installed'))
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(KotoliaTheme.success)
                    } else {
                      Button(I18n.text(this.store.currentLanguage, 'install'))
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(Color.White)
                        .backgroundColor(KotoliaTheme.primary)
                        .borderRadius(KotoliaTheme.cardRadiusSmall)
                        .height(28)
                        .onClick(() => {
                          pack.models.forEach((modelId: string) => {
                            this.store.downloadModel(modelId);
                          });
                        })
                    }
                  }
                  .width('100%')
                  .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
                  .alignItems(VerticalAlign.Center)
                }, (pack: ModelPack) => pack.id)
              }
            }
          }

          // Individual models by category
          this.ModelCategorySection(I18n.text(this.store.currentLanguage, 'speechRecognition'), 'asr')
          this.ModelCategorySection(I18n.text(this.store.currentLanguage, 'voiceActivity'), 'vad')
          this.ModelCategorySection('Translation', 'translation')
          this.ModelCategorySection('Speaker Separation', 'separation')

          // Advanced settings
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'advanced') }) {
            Column() {
              // Translation hardware backend
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'translationHardware'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Select([
                  { value: I18n.text(this.store.currentLanguage, 'hwAuto') },
                  { value: 'CPU' },
                  { value: 'OpenCL GPU' },
                  { value: 'Vulkan GPU' },
                  { value: 'Hexagon DSP' }
                ])
                  .fontColor(KotoliaTheme.textPrimary)
                  .selected(this.getBackendIndex())
                  .value(this.store.preferences.translationBackend === 'auto' ? I18n.text(this.store.currentLanguage, 'hwAuto') :
                    this.store.preferences.translationBackend === 'cpu' ? 'CPU' :
                      this.store.preferences.translationBackend === 'opencl' ? 'OpenCL GPU' :
                        this.store.preferences.translationBackend === 'vulkan' ? 'Vulkan GPU' : 'Hexagon DSP')
                  .onSelect((index: number) => {
                    const backends = [TranslationBackend.Auto, TranslationBackend.CPU,
                      TranslationBackend.OpenCL, TranslationBackend.Vulkan,
                      TranslationBackend.Hexagon];
                    this.store.updatePreference('translationBackend', backends[index]);
                  })
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              // Idle unload time
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'idleUnload'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text(`${this.store.preferences.idleUnloadMinutes} min`)
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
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

  private modelsForCategory(category: string): ModelInfo[] {
    return this.store.models.filter(m => m.category === category);
  }

  @Builder
  ModelCategorySection(title: string, category: string) {
    if (this.modelsForCategory(category).length > 0) {
      GroupCard({ title: title }) {
        Column() {
          ForEach(this.modelsForCategory(category), (model: ModelInfo) => {
            Row() {
              Column() {
                Text(model.name)
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .fontWeight(FontWeight.Medium)
                Text(model.description)
                  .fontSize(KotoliaTheme.caption)
                  .fontColor(KotoliaTheme.textSecondary)
                  .margin({ top: 2 })
                Text(`${Format.fileSize(model.sizeBytes)} · v${model.version}`)
                  .fontSize(KotoliaTheme.caption)
                  .fontColor(KotoliaTheme.textSecondary)
                  .margin({ top: 2 })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              if (this.store.isModelActive(model.id)) {
                Text(I18n.text(this.store.currentLanguage, 'active'))
                  .fontSize(KotoliaTheme.caption)
                  .fontColor(KotoliaTheme.success)
                  .fontWeight(FontWeight.Medium)
              } else if (model.isInstalled) {
                Row() {
                  Button(I18n.text(this.store.currentLanguage, 'activate'))
                    .fontSize(KotoliaTheme.caption)
                    .fontColor(Color.White)
                    .backgroundColor(KotoliaTheme.primaryLight)
                    .borderRadius(KotoliaTheme.cardRadiusSmall)
                    .height(28)
                    .onClick(() => { this.store.activateModel(model.id); })
                  Button(I18n.text(this.store.currentLanguage, 'remove'))
                    .fontSize(KotoliaTheme.caption)
                    .fontColor(KotoliaTheme.error)
                    .backgroundColor(Color.Transparent)
                    .height(28)
                    .margin({ left: 4 })
                    .onClick(() => { this.store.removeModel(model.id); })
                }
              } else if (this.store.downloadingModelId === model.id) {
                ProgressIndicator({
                  progress: this.store.downloadPercent,
                  label: `Downloading ${this.store.downloadPercent}%`
                })
              } else {
                Button(I18n.text(this.store.currentLanguage, 'download'))
                  .fontSize(KotoliaTheme.caption)
                  .fontColor(Color.White)
                  .backgroundColor(KotoliaTheme.primary)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .height(28)
                  .onClick(() => { this.store.downloadModel(model.id); })
              }
            }
            .width('100%')
            .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
            .alignItems(VerticalAlign.Center)
          }, (model: ModelInfo) => model.id + (model.isInstalled ? ':ready' : ':missing') +
            (this.store.isModelActive(model.id) ? ':active' : ''))
        }
      }
    }
  }

  private getBackendIndex(): number {
    const backends = [TranslationBackend.Auto, TranslationBackend.CPU,
      TranslationBackend.OpenCL, TranslationBackend.Vulkan, TranslationBackend.Hexagon];
    return backends.indexOf(this.store.preferences.translationBackend as TranslationBackend);
  }
}