// AppearanceSettingsPage - Theme and language settings

import { LibraryStore } from '../model/LibraryStore';
import { I18n } from '../common/I18n';
import { KotoliaTheme, ThemeMode, AppLanguage } from '../common/Theme';
import { PageHeader, GroupCard, SwitchRow } from '../common/Components';

interface ThemeOption {
  mode: ThemeMode;
  label: string;
}

interface LanguageOption {
  lang: AppLanguage;
  label: string;
}

@ComponentV2
export struct AppearanceSettingsPage {
  @Require @Param store: LibraryStore;

  private themeOptions(): ThemeOption[] {
    return [
      { mode: ThemeMode.System, label: I18n.text(this.store.currentLanguage, 'followSystem') },
      { mode: ThemeMode.Light, label: I18n.text(this.store.currentLanguage, 'themeLight') },
      { mode: ThemeMode.Dark, label: I18n.text(this.store.currentLanguage, 'themeDark') }
    ];
  }

  private languageOptions: LanguageOption[] = [
    { lang: AppLanguage.English, label: 'English' },
    { lang: AppLanguage.Chinese, label: '\u7b80\u4f53\u4e2d\u6587' },
    { lang: AppLanguage.Japanese, label: '\u65e5\u672c\u8a9e' }
  ];

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'appearance'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          // Theme
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'theme') }) {
            Column() {
              ForEach(this.themeOptions(), (item: ThemeOption) => {
                Row() {
                  Text(item.label)
                    .fontSize(KotoliaTheme.bodyMedium)
                    .fontColor(KotoliaTheme.textPrimary)
                    .layoutWeight(1)
                  Radio({ value: String(item.mode), group: 'theme' })
                    .checked(this.store.preferences.themeMode === item.mode)
                    .onChange((isChecked: boolean) => {
                      if (isChecked) {
                        this.store.updatePreference('themeMode', item.mode);
                      }
                    })
                }
                .width('100%')
                .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              }, (item: ThemeOption) => String(item.mode))
            }
          }

          // Language
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'interfaceLanguage') }) {
            Column() {
              ForEach(this.languageOptions, (item: LanguageOption) => {
                Row() {
                  Text(item.label)
                    .fontSize(KotoliaTheme.bodyMedium)
                    .fontColor(KotoliaTheme.textPrimary)
                    .layoutWeight(1)
                  Radio({ value: String(item.lang), group: 'language' })
                    .checked(this.store.preferences.appLanguage === item.lang)
                    .onChange((isChecked: boolean) => {
                      if (isChecked) {
                        this.store.updatePreference('appLanguage', item.lang);
                      }
                    })
                }
                .width('100%')
                .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              }, (item: LanguageOption) => String(item.lang))

              Text(I18n.text(this.store.currentLanguage, 'languageNote'))
                .fontSize(KotoliaTheme.caption)
                .fontColor(KotoliaTheme.textSecondary)
                .margin({ top: KotoliaTheme.spacingSm })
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
