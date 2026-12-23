// CloudSettingsPage - Cloud translation service configuration

import { LibraryStore } from '../model/LibraryStore';
import { CloudProfile } from '../model/DataTypes';
import { I18n } from '../common/I18n';
import { KotoliaTheme } from '../common/Theme';
import { PageHeader, GroupCard, SwitchRow, EmptyState } from '../common/Components';

@ComponentV2
export struct CloudSettingsPage {
  @Require @Param store: LibraryStore;
  @Local showEditor: boolean = false;
  @Local editingProfile: CloudProfile | null = null;
  @Local newName: string = '';
  @Local newAddress: string = '';
  @Local newModelName: string = '';
  @Local newApiKey: string = '';
  @Local newConcurrent: number = 3;
  @Local newRetryCount: number = 2;
  @Local newContextLines: number = 3;
  @Local newThinkingMode: boolean = false;

  build() {
    Stack({ alignContent: Alignment.Center }) {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'cloud'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          // Consent notice
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'privacyNotice') }) {
            Column() {
              Text(I18n.text(this.store.currentLanguage, 'cloudPrivacy'))
                .fontSize(KotoliaTheme.bodySmall)
                .fontColor(KotoliaTheme.textSecondary)
            }
          }

          // Cloud pause/resume
          if (this.store.cloudProfiles.length > 0) {
            GroupCard({ title: I18n.text(this.store.currentLanguage, 'status') }) {
              Column() {
                SwitchRow({
                  label: I18n.text(this.store.currentLanguage, 'cloud'),
                  description: this.store.isCloudPaused ? I18n.text(this.store.currentLanguage, 'paused') : I18n.text(this.store.currentLanguage, 'active'),
                  isOn: !this.store.isCloudPaused,
                  onToggle: (v: boolean) => {
                    if (v) { this.store.resumeCloud(); }
                    else { this.store.pauseCloud(); }
                  }
                })
              }
            }
          }

          // Service list
          if (this.store.cloudProfiles.length === 0) {
            EmptyState({
              title: I18n.text(this.store.currentLanguage, 'noCloudServices'),
              hint: I18n.text(this.store.currentLanguage, 'cloudEmptyHint'),
              iconResource: $r('sys.media.ohos_ic_public_web')
            }) {
              Button(I18n.text(this.store.currentLanguage, 'addCloudService'))
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(Color.White)
                .backgroundColor(KotoliaTheme.primary)
                .borderRadius(KotoliaTheme.cardRadiusSmall)
                .onClick(() => { this.openCreate(); })
            }
          } else {
            GroupCard({ title: I18n.text(this.store.currentLanguage, 'services') }) {
              Column() {
                ForEach(this.store.cloudProfiles, (profile: CloudProfile) => {
                  Row() {
                    Column() {
                      Text(profile.name)
                        .fontSize(KotoliaTheme.bodyMedium)
                        .fontColor(KotoliaTheme.textPrimary)
                        .fontWeight(FontWeight.Medium)
                      Text(profile.address)
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(KotoliaTheme.textSecondary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(profile.modelName)
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(KotoliaTheme.textSecondary)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    // Enable/disable toggle
                    Toggle({ type: ToggleType.Switch, isOn: profile.isEnabled })
                      .selectedColor(KotoliaTheme.primary)
                      .onChange((value: boolean) => {
                        this.store.setCloudProfileEnabled(profile.id, value);
                      })

                    // Edit button
                    Image($r('sys.media.ohos_ic_public_edit'))
                      .width(KotoliaTheme.iconSmall)
                      .height(KotoliaTheme.iconSmall)
                      .fillColor(KotoliaTheme.textSecondary)
                      .margin({ left: KotoliaTheme.spacingSm })
                      .onClick(() => {
                        this.editingProfile = profile;
                        this.newName = profile.name;
                        this.newAddress = profile.address;
                        this.newModelName = profile.modelName;
                        this.newApiKey = profile.apiKey;
                        this.newConcurrent = profile.concurrentRequests;
                        this.newRetryCount = profile.retryCount;
                        this.newContextLines = profile.contextLines;
                        this.newThinkingMode = profile.thinkingMode;
                        this.showEditor = true;
                      })

                    // Delete button
                    Image($r('sys.media.ohos_ic_public_remove_filled'))
                      .width(KotoliaTheme.iconSmall)
                      .height(KotoliaTheme.iconSmall)
                      .fillColor(KotoliaTheme.textSecondary)
                      .margin({ left: KotoliaTheme.spacingSm })
                      .accessibilityText(I18n.text(this.store.currentLanguage, 'remove'))
                      .onClick(() => {
                        this.store.removeCloudProfile(profile.id);
                      })
                  }
                  .width('100%')
                  .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
                  .alignItems(VerticalAlign.Center)
                }, (profile: CloudProfile) => profile.id)
              }
            }

            // Add new service button
            Button(I18n.text(this.store.currentLanguage, 'addCloudService'))
              .fontSize(KotoliaTheme.bodyMedium)
              .fontColor(Color.White)
              .backgroundColor(KotoliaTheme.primary)
              .borderRadius(KotoliaTheme.cardRadiusSmall)
              .width('90%')
              .margin({ top: KotoliaTheme.spacingLg })
              .onClick(() => { this.openCreate(); })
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

    if (this.showEditor) {
      this.CloudEditor()
    }
    }
  }

  @Builder
  CloudEditor() {
    Column() {
      Row() {
        Text(this.editingProfile ? I18n.text(this.store.currentLanguage, 'editCloudService') :
          I18n.text(this.store.currentLanguage, 'addCloudService'))
          .fontSize(KotoliaTheme.titleMedium)
          .fontColor(KotoliaTheme.textPrimary)
          .layoutWeight(1)
        Text(I18n.text(this.store.currentLanguage, 'cancel'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.primary)
          .onClick(() => { this.showEditor = false; })
      }
      .width('100%')
      .padding({ bottom: KotoliaTheme.spacingMd })

      TextInput({ placeholder: I18n.text(this.store.currentLanguage, 'serviceName'),
        text: this.newName })
        .onChange((value: string) => { this.newName = value; })
        .margin({ bottom: KotoliaTheme.spacingSm })
      TextInput({ placeholder: I18n.text(this.store.currentLanguage, 'endpointUrl'),
        text: this.newAddress })
        .onChange((value: string) => { this.newAddress = value; })
        .margin({ bottom: KotoliaTheme.spacingSm })
      TextInput({ placeholder: I18n.text(this.store.currentLanguage, 'modelNameLabel'),
        text: this.newModelName })
        .onChange((value: string) => { this.newModelName = value; })
        .margin({ bottom: KotoliaTheme.spacingSm })
      TextInput({ placeholder: I18n.text(this.store.currentLanguage, 'apiKeyLabel'),
        text: this.newApiKey })
        .type(InputType.Password)
        .onChange((value: string) => { this.newApiKey = value; })
        .margin({ bottom: KotoliaTheme.spacingSm })

      Row() {
        Text(I18n.text(this.store.currentLanguage, 'concurrency'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textPrimary)
          .layoutWeight(1)
        TextInput({ text: String(this.newConcurrent) })
          .type(InputType.Number)
          .width(80)
          .onChange((value: string) => { this.newConcurrent = Number(value) || 1; })
      }
      .width('100%')
      .margin({ bottom: KotoliaTheme.spacingSm })

      Row() {
        Text(I18n.text(this.store.currentLanguage, 'thinkingMode'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textPrimary)
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.newThinkingMode })
          .onChange((isOn: boolean) => { this.newThinkingMode = isOn; })
      }
      .width('100%')
      .margin({ bottom: KotoliaTheme.spacingMd })

      Button(I18n.text(this.store.currentLanguage, 'save'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(Color.White)
        .backgroundColor(KotoliaTheme.primary)
        .borderRadius(KotoliaTheme.cardRadiusSmall)
        .width('100%')
        .onClick(() => { this.saveProfile(); })
    }
    .width('86%')
    .padding(KotoliaTheme.spacingLg)
    .backgroundColor(KotoliaTheme.cardBg)
    .borderRadius(KotoliaTheme.cardRadius)
    .shadow({ radius: 24, color: '#33000000' })
  }

  private openCreate(): void {
    this.editingProfile = null;
    this.newName = '';
    this.newAddress = '';
    this.newModelName = '';
    this.newApiKey = '';
    this.newConcurrent = 3;
    this.newRetryCount = 2;
    this.newContextLines = 3;
    this.newThinkingMode = false;
    this.showEditor = true;
  }

  private saveProfile(): void {
    if (this.newName.trim().length === 0 || this.newAddress.trim().length === 0) {
      this.store.showToast(I18n.text(this.store.currentLanguage, 'cloudFieldsRequired'), 'error');
      return;
    }
    const profile: CloudProfile = {
      id: this.editingProfile ? this.editingProfile.id : 'cloud-' + Date.now().toString(),
      name: this.newName.trim(),
      address: this.newAddress.trim(),
      modelName: this.newModelName.trim(),
      apiKey: this.newApiKey,
      concurrentRequests: this.newConcurrent,
      retryCount: this.newRetryCount,
      contextLines: this.newContextLines,
      customPrompt: this.editingProfile ? this.editingProfile.customPrompt : '',
      thinkingMode: this.newThinkingMode,
      extraParams: this.editingProfile ? this.editingProfile.extraParams : '',
      isEnabled: true,
      isPaused: false
    };
    this.store.addCloudProfile(profile);
    this.showEditor = false;
    this.editingProfile = null;
  }
}