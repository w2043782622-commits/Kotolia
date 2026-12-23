// InstalledModelsPage - Read-only overview of downloaded models with removal flow

import { LibraryStore } from '../model/LibraryStore';
import { ModelInfo, ModelPack } from '../model/DataTypes';
import { I18n } from '../common/I18n';
import { KotoliaTheme, TranslationBackend } from '../common/Theme';
import { PageHeader, GroupCard, ProgressIndicator } from '../common/Components';
import { Format } from '../common/Format';

interface InstalledModelCategoryRow {
  categoryKey: string;
  labelKey: string;
}

@ComponentV2
export struct InstalledModelsPage {
  @Require @Param store: LibraryStore;
  @Local pendingRemoveId: string = '';

  private readonly categories: InstalledModelCategoryRow[] = [
    { categoryKey: 'asr', labelKey: 'speechRecognition' },
    { categoryKey: 'vad', labelKey: 'voiceActivity' },
    { categoryKey: 'translation', labelKey: 'translation' },
    { categoryKey: 'separation', labelKey: 'speakerSeparation' }
  ];

  private readonly promptCacheValues: string[] = ['0', '16', '32', '64', '128', '256'];
  private readonly idleValues: string[] = ['0', '1', '5', '10', '30', '60'];

  build() {
    Column() {
      PageHeader({
        title: I18n.text(this.store.currentLanguage, 'installedModels'),
        showBack: true,
        onBack: () => { this.store.hideSettings(); }
      })

      Scroll() {
        Column() {
          if (this.store.downloadingModelId !== '') {
            GroupCard() {
              Column() {
                ProgressIndicator({
                  label: I18n.text(this.store.currentLanguage, 'downloading') +
                    ' ' + this.store.downloadPercent + '%',
                  progress: this.store.downloadPercent
                })
              }
            }
          }

          if (this.installedModels().length === 0) {
            Text(I18n.text(this.store.currentLanguage, 'noDownloadedModels'))
              .fontSize(KotoliaTheme.bodyMedium)
              .fontColor(KotoliaTheme.textSecondary)
              .padding({
                left: KotoliaTheme.spacingLg,
                right: KotoliaTheme.spacingLg,
                top: KotoliaTheme.spacingLg,
                bottom: KotoliaTheme.spacingLg
              })
          } else {
            ForEach(this.store.modelPacks, (pack: ModelPack) => {
              if (this.packInstalledModels(pack).length > 0) {
                GroupCard({ title: pack.name }) {
                  Column() {
                    ForEach(this.packInstalledModels(pack), (model: ModelInfo) => {
                      this.ModelRow(model)
                    }, (model: ModelInfo) => this.modelKey(model))
                  }
                }
              }
            }, (pack: ModelPack) => pack.id)

            ForEach(this.categories, (row: InstalledModelCategoryRow) => {
              if (this.looseModelsForCategory(row.categoryKey).length > 0) {
                GroupCard({ title: I18n.text(this.store.currentLanguage, row.labelKey) }) {
                  Column() {
                    ForEach(this.looseModelsForCategory(row.categoryKey), (model: ModelInfo) => {
                      this.ModelRow(model)
                    }, (model: ModelInfo) => this.modelKey(model))
                  }
                }
              }
            }, (row: InstalledModelCategoryRow) => row.categoryKey)
          }

          this.TranslationPerformance()
        }
        .padding({ bottom: KotoliaTheme.spacingXxl })
      }
      .scrollable(ScrollDirection.Vertical)
        .edgeEffect(EdgeEffect.Spring)
      .scrollBar(BarState.Auto)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }

  @Builder
  ModelRow(model: ModelInfo) {
    Column() {
      Row() {
        Column() {
          Text(model.name)
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.textPrimary)
            .fontWeight(FontWeight.Medium)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          Text(this.categoryLabel(model.category) + ' 路 ' +
            Format.fileSize(model.sizeBytes) + ' 路 ' +
            I18n.text(this.store.currentLanguage, 'installed'))
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.textSecondary)
            .margin({ top: 2 })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.store.isModelActive(model.id)) {
          Text(I18n.text(this.store.currentLanguage, 'defaultModel'))
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.primary)
            .fontWeight(FontWeight.Medium)
        } else if (this.pendingRemoveId === model.id) {
          Row() {
            Button(I18n.text(this.store.currentLanguage, 'cancel'))
              .fontSize(KotoliaTheme.caption)
              .fontColor(KotoliaTheme.textSecondary)
              .backgroundColor(Color.Transparent)
              .height(28)
              .onClick(() => { this.pendingRemoveId = ''; })
            Button(I18n.text(this.store.currentLanguage, 'remove'))
              .fontSize(KotoliaTheme.caption)
              .fontColor(Color.White)
              .backgroundColor(KotoliaTheme.error)
              .borderRadius(KotoliaTheme.cardRadiusSmall)
              .height(28)
              .margin({ left: KotoliaTheme.spacingXs })
              .onClick(() => {
                const id = model.id;
                this.pendingRemoveId = '';
                this.store.removeModel(id);
              })
          }
        } else {
          Button(I18n.text(this.store.currentLanguage, 'remove'))
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.error)
            .backgroundColor(Color.Transparent)
            .height(28)
            .onClick(() => { this.pendingRemoveId = model.id; })
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.pendingRemoveId === model.id) {
        Text(I18n.text(this.store.currentLanguage, 'removeModelHint'))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textSecondary)
          .margin({ top: KotoliaTheme.spacingXs })
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
  }

  @Builder
  TranslationPerformance() {
    GroupCard({ title: I18n.text(this.store.currentLanguage, 'advanced') }) {
      Column() {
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
            .selected(this.backendIndex())
            .value(this.backendLabel())
            .onSelect((index: number) => {
              const backends: TranslationBackend[] = [TranslationBackend.Auto,
                TranslationBackend.CPU, TranslationBackend.OpenCL,
                TranslationBackend.Vulkan, TranslationBackend.Hexagon];
              this.store.updatePreference('translationBackend', backends[index]);
            })
        }
        .width('100%')
        .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingXs })
        .alignItems(VerticalAlign.Center)

        Text(I18n.text(this.store.currentLanguage, 'translationHardwareHint'))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textSecondary)
          .margin({ bottom: KotoliaTheme.spacingMd })

        Row() {
          Text(I18n.text(this.store.currentLanguage, 'promptCacheLimit'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.textPrimary)
            .layoutWeight(1)
          Select(this.promptCacheOptions())
            .fontColor(KotoliaTheme.textPrimary)
            .selected(this.promptCacheIndex())
            .value(this.promptCacheLabel())
            .onSelect((index: number) => {
              this.store.updatePreference('promptCacheLimit',
                Number(this.promptCacheValues[index]));
            })
        }
        .width('100%')
        .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingXs })
        .alignItems(VerticalAlign.Center)

        Text(I18n.text(this.store.currentLanguage, 'promptCacheHint'))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textSecondary)
          .margin({ bottom: KotoliaTheme.spacingMd })

        Row() {
          Text(I18n.text(this.store.currentLanguage, 'idleUnload'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.textPrimary)
            .layoutWeight(1)
          Select(this.idleOptions())
            .fontColor(KotoliaTheme.textPrimary)
            .selected(this.idleIndex())
            .value(this.idleLabel())
            .onSelect((index: number) => {
              this.store.updatePreference('idleUnloadMinutes',
                Number(this.idleValues[index]));
            })
        }
        .width('100%')
        .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
        .alignItems(VerticalAlign.Center)
      }
    }
  }

  private installedModels(): ModelInfo[] {
    return this.store.models.filter((model: ModelInfo): boolean => model.isInstalled);
  }

  private packInstalledModels(pack: ModelPack): ModelInfo[] {
    return this.store.models.filter((model: ModelInfo): boolean =>
      model.isInstalled && pack.models.indexOf(model.id) >= 0);
  }

  private modelInAnyPack(modelId: string): boolean {
    let found = false;
    for (let i = 0; i < this.store.modelPacks.length; i++) {
      if (this.store.modelPacks[i].models.indexOf(modelId) >= 0) {
        found = true;
        break;
      }
    }
    return found;
  }

  private looseModelsForCategory(category: string): ModelInfo[] {
    return this.store.models.filter((model: ModelInfo): boolean =>
      model.isInstalled && model.category === category && !this.modelInAnyPack(model.id));
  }

  private modelKey(model: ModelInfo): string {
    let key = model.id;
    if (this.store.isModelActive(model.id)) key += ':active';
    if (this.pendingRemoveId === model.id) key += ':confirm';
    return key;
  }

  private categoryLabel(category: string): string {
    if (category === 'asr') return I18n.text(this.store.currentLanguage, 'speechRecognition');
    if (category === 'vad') return I18n.text(this.store.currentLanguage, 'voiceActivity');
    if (category === 'translation') return I18n.text(this.store.currentLanguage, 'translation');
    if (category === 'separation') return I18n.text(this.store.currentLanguage, 'speakerSeparation');
    return category;
  }

  private backendLabel(): string {
    const backend = this.store.preferences.translationBackend;
    if (backend === 'cpu') return 'CPU';
    if (backend === 'opencl') return 'OpenCL GPU';
    if (backend === 'vulkan') return 'Vulkan GPU';
    if (backend === 'hexagon') return 'Hexagon DSP';
    return I18n.text(this.store.currentLanguage, 'hwAuto');
  }

  private backendIndex(): number {
    const backends: TranslationBackend[] = [TranslationBackend.Auto,
      TranslationBackend.CPU, TranslationBackend.OpenCL,
      TranslationBackend.Vulkan, TranslationBackend.Hexagon];
    const index = backends.indexOf(
      this.store.preferences.translationBackend as TranslationBackend);
    return index >= 0 ? index : 0;
  }

  private promptCacheOptions(): SelectOption[] {
    const options: SelectOption[] = [];
    for (let i = 0; i < this.promptCacheValues.length; i++) {
      const raw = this.promptCacheValues[i];
      options.push({ value: raw === '0' ?
        I18n.text(this.store.currentLanguage, 'off') : raw + ' MiB' });
    }
    return options;
  }

  private promptCacheIndex(): number {
    const current = String(this.store.preferences.promptCacheLimit);
    const index = this.promptCacheValues.indexOf(current);
    return index >= 0 ? index : 0;
  }

  private promptCacheLabel(): string {
    const current = this.store.preferences.promptCacheLimit;
    return current === 0 ?
      I18n.text(this.store.currentLanguage, 'off') : current + ' MiB';
  }

  private idleOptions(): SelectOption[] {
    return [
      { value: I18n.text(this.store.currentLanguage, 'unloadImmediately') },
      { value: I18n.text(this.store.currentLanguage, 'idleOneMinute') },
      { value: I18n.text(this.store.currentLanguage, 'idleFiveMinutes') },
      { value: I18n.text(this.store.currentLanguage, 'idleTenMinutes') },
      { value: I18n.text(this.store.currentLanguage, 'idleThirtyMinutes') },
      { value: I18n.text(this.store.currentLanguage, 'idleSixtyMinutes') }
    ];
  }

  private idleIndex(): number {
    const index = this.idleValues.indexOf(String(this.store.preferences.idleUnloadMinutes));
    return index >= 0 ? index : 0;
  }

  private idleLabel(): string {
    const minutes = this.store.preferences.idleUnloadMinutes;
    if (minutes <= 0) return I18n.text(this.store.currentLanguage, 'unloadImmediately');
    return minutes + ' min';
  }

}
