// ModelLicensesPage - Read-only third-party model license notices
// Mirrors Android settings/ModelLicenses.kt; notices sourced from
// native/resources/MODELS_MANIFEST.json (separation model).

import { LibraryStore } from '../model/LibraryStore';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, GroupCard } from '../common/Components';

interface ModelLicense {
  name: string;
  url: string;
}

interface ModelNotice {
  title: string;
  author: string;
  url: string;
  licenses: ModelLicense[];
}

const MODEL_NOTICES: ModelNotice[] = [
  {
    title: 'Conv-TasNet SepClean · ONNX',
    author: 'welcomyou',
    url: 'https://huggingface.co/welcomyou/convtasnet-libri2mix-16k-onnx',
    licenses: [
      {
        name: 'CC BY-SA 4.0',
        url: 'https://creativecommons.org/licenses/by-sa/4.0/'
      }
    ]
  },
  {
    title: 'ConvTasNet_Libri2Mix_sepclean_16k',
    author: 'Joris Cosentino',
    url: 'https://huggingface.co/JorisCos/ConvTasNet_Libri2Mix_sepclean_16k',
    licenses: [
      {
        name: 'CC BY-SA 3.0',
        url: 'https://creativecommons.org/licenses/by-sa/3.0/'
      },
      {
        name: 'CC BY-SA 4.0',
        url: 'https://creativecommons.org/licenses/by-sa/4.0/'
      }
    ]
  },
  {
    title: 'LibriSpeech ASR corpus',
    author: 'Vassil Panayotov et al.',
    url: 'https://www.openslr.org/12/',
    licenses: [
      {
        name: 'CC BY 4.0',
        url: 'https://creativecommons.org/licenses/by/4.0/'
      }
    ]
  }
];

@ComponentV2
export struct ModelLicensesPage {
  @Require @Param store: LibraryStore;

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'thirdPartyLicenses'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          ForEach(MODEL_NOTICES, (notice: ModelNotice) => {
            GroupCard({ title: notice.title }) {
              Column() {
                Text(notice.author)
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textSecondary)
                  .width('100%')
                  .margin({ bottom: KotoliaTheme.spacingXs })

                Text(notice.url)
                  .fontSize(KotoliaTheme.bodySmall)
                  .fontColor(KotoliaTheme.primary)
                  .width('100%')

                Divider()
                  .color(KotoliaTheme.divider)
                  .margin({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

                ForEach(notice.licenses, (license: ModelLicense) => {
                  Column() {
                    Text(license.name)
                      .fontSize(KotoliaTheme.bodyMedium)
                      .fontColor(KotoliaTheme.textPrimary)
                      .width('100%')
                    Text(license.url)
                      .fontSize(KotoliaTheme.bodySmall)
                      .fontColor(KotoliaTheme.primary)
                      .width('100%')
                  }
                  .width('100%')
                  .padding({ top: KotoliaTheme.spacingXs, bottom: KotoliaTheme.spacingXs })
                }, (license: ModelLicense) => license.url)
              }
              .width('100%')
            }
          }, (notice: ModelNotice) => notice.title)

          Text(I18n.text(this.store.currentLanguage, 'sepcleanNotice'))
            .fontSize(KotoliaTheme.bodySmall)
            .fontColor(KotoliaTheme.textHint)
            .width('100%')
            .padding({ left: KotoliaTheme.spacingXs, right: KotoliaTheme.spacingXs })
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
