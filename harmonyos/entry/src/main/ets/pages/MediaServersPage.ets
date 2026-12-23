// MediaServersPage - Remote media server (NAS) profiles with a browsing entry.

import { LibraryStore } from '../model/LibraryStore';
import { ServerProfile } from '../model/DataTypes';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, GroupCard } from '../common/Components';

@ComponentV2
export struct MediaServersPage {
  @Require @Param store: LibraryStore;

  @Local formVisible: boolean = false;
  @Local editingId: string = '';
  @Local draftName: string = '';
  @Local draftAddress: string = '';
  @Local draftUsername: string = '';
  @Local draftToken: string = '';
  @Local formError: boolean = false;
  @Local deleteId: string = '';

  private openNew(): void {
    this.editingId = '';
    this.draftName = '';
    this.draftAddress = '';
    this.draftUsername = '';
    this.draftToken = '';
    this.formError = false;
    this.deleteId = '';
    this.formVisible = true;
  }

  private openEdit(profile: ServerProfile): void {
    this.editingId = profile.id;
    this.draftName = profile.name;
    this.draftAddress = profile.address;
    this.draftUsername = profile.username;
    this.draftToken = profile.token;
    this.formError = false;
    this.deleteId = '';
    this.formVisible = true;
  }

  private closeForm(): void {
    this.formVisible = false;
    this.editingId = '';
  }

  private saveDraft(): void {
    if (this.draftName.trim() === '' || this.draftAddress.trim() === '') {
      this.formError = true;
      return;
    }
    if (this.editingId === '') {
      this.store.addServerProfile(this.draftName, this.draftAddress,
        this.draftUsername, this.draftToken);
    } else {
      this.store.updateServerProfile(this.editingId, this.draftName, this.draftAddress,
        this.draftUsername, this.draftToken);
    }
    this.closeForm();
  }

  private rowKey(profile: ServerProfile): string {
    return profile.id + ':' + profile.name + ':' + profile.address + ':' + profile.username;
  }

  build() {
    Column() {
      PageHeader({
        title: I18n.text(this.store.currentLanguage, 'mediaServers'),
        showBack: true,
        onBack: () => { this.store.hideSettings(); }
      })

      Scroll() {
        Column() {
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'mediaServers') }) {
            Column() {
              Text(I18n.text(this.store.currentLanguage, 'mediaServersHint'))
                .fontSize(KotoliaTheme.bodySmall)
                .fontColor(KotoliaTheme.textSecondary)
                .width('100%')
                .margin({ bottom: KotoliaTheme.spacingMd })

              Button(I18n.text(this.store.currentLanguage, 'addServer'))
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(Color.White)
                .backgroundColor(KotoliaTheme.primary)
                .borderRadius(KotoliaTheme.cardRadiusSmall)
                .height(48)
                .onClick(() => this.openNew())
            }
            .width('100%')
          }

          if (this.formVisible) {
            GroupCard({
              title: I18n.text(this.store.currentLanguage,
                this.editingId === '' ? 'addServer' : 'editServer')
            }) {
              Column() {
                TextInput({
                  placeholder: I18n.text(this.store.currentLanguage, 'serverName'),
                  text: this.draftName
                })
                  .width('100%')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .backgroundColor(KotoliaTheme.surface)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .onChange((value: string) => {
                    this.draftName = value;
                    this.formError = false;
                  })

                TextInput({
                  placeholder: I18n.text(this.store.currentLanguage, 'serverAddress'),
                  text: this.draftAddress
                })
                  .width('100%')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .backgroundColor(KotoliaTheme.surface)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .margin({ top: KotoliaTheme.spacingSm })
                  .onChange((value: string) => {
                    this.draftAddress = value;
                    this.formError = false;
                  })

                TextInput({
                  placeholder: I18n.text(this.store.currentLanguage, 'serverUsername'),
                  text: this.draftUsername
                })
                  .width('100%')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .backgroundColor(KotoliaTheme.surface)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .margin({ top: KotoliaTheme.spacingSm })
                  .onChange((value: string) => { this.draftUsername = value; })

                TextInput({
                  placeholder: I18n.text(this.store.currentLanguage, 'serverToken'),
                  text: this.draftToken
                })
                  .type(InputType.Password)
                  .width('100%')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .backgroundColor(KotoliaTheme.surface)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .margin({ top: KotoliaTheme.spacingSm })
                  .onChange((value: string) => { this.draftToken = value; })

                if (this.formError) {
                  Text(I18n.text(this.store.currentLanguage, 'serverRequired'))
                    .fontSize(KotoliaTheme.bodySmall)
                    .fontColor(KotoliaTheme.error)
                    .width('100%')
                    .margin({ top: KotoliaTheme.spacingSm })
                }

                Row() {
                  Button(I18n.text(this.store.currentLanguage, 'cancel'))
                    .fontSize(KotoliaTheme.bodyMedium)
                    .fontColor(KotoliaTheme.textSecondary)
                    .backgroundColor(Color.Transparent)
                    .height(48)
                    .layoutWeight(1)
                    .onClick(() => this.closeForm())

                  Button(I18n.text(this.store.currentLanguage, 'save'))
                    .fontSize(KotoliaTheme.bodyMedium)
                    .fontColor(Color.White)
                    .backgroundColor(KotoliaTheme.primary)
                    .borderRadius(KotoliaTheme.cardRadiusSmall)
                    .height(48)
                    .layoutWeight(1)
                    .onClick(() => this.saveDraft())
                }
                .width('100%')
                .margin({ top: KotoliaTheme.spacingMd })
              }
            }
          }

          GroupCard({ title: I18n.text(this.store.currentLanguage, 'serverProfiles') }) {
            Column() {
              if (this.store.serverProfiles.length === 0) {
                Text(I18n.text(this.store.currentLanguage, 'noServers'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textSecondary)
                  .width('100%')
              } else {
                ForEach(this.store.serverProfiles, (profile: ServerProfile) => {
                  Column() {
                    Row() {
                      Column() {
                        Text(profile.name)
                          .fontSize(KotoliaTheme.bodyMedium)
                          .fontColor(KotoliaTheme.textPrimary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(profile.address)
                          .fontSize(KotoliaTheme.caption)
                          .fontColor(KotoliaTheme.textSecondary)
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                          .margin({ top: 2 })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Button(I18n.text(this.store.currentLanguage, 'browseServer'))
                        .fontSize(KotoliaTheme.bodyMedium)
                        .fontColor(KotoliaTheme.primary)
                        .backgroundColor(Color.Transparent)
                        .height(48)
                        .constraintSize({ minWidth: 48 })
                        .onClick(() => { this.store.browseServer(profile); })
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    if (this.deleteId === profile.id) {
                      Row() {
                        Text(I18n.text(this.store.currentLanguage, 'confirmDeleteServer'))
                          .fontSize(KotoliaTheme.bodySmall)
                          .fontColor(KotoliaTheme.textSecondary)
                          .layoutWeight(1)
                        Button(I18n.text(this.store.currentLanguage, 'cancel'))
                          .fontSize(KotoliaTheme.bodyMedium)
                          .fontColor(KotoliaTheme.textSecondary)
                          .backgroundColor(Color.Transparent)
                          .height(48)
                          .onClick(() => { this.deleteId = ''; })
                        Button(I18n.text(this.store.currentLanguage, 'remove'))
                          .fontSize(KotoliaTheme.bodyMedium)
                          .fontColor(KotoliaTheme.error)
                          .backgroundColor(Color.Transparent)
                          .height(48)
                          .onClick(() => {
                            this.store.removeServerProfile(profile.id);
                            this.deleteId = '';
                          })
                      }
                      .width('100%')
                      .margin({ top: KotoliaTheme.spacingSm })
                      .alignItems(VerticalAlign.Center)
                    } else {
                      Row() {
                        Button(I18n.text(this.store.currentLanguage, 'edit'))
                          .fontSize(KotoliaTheme.bodyMedium)
                          .fontColor(KotoliaTheme.primary)
                          .backgroundColor(Color.Transparent)
                          .height(48)
                          .onClick(() => this.openEdit(profile))
                        Button(I18n.text(this.store.currentLanguage, 'remove'))
                          .fontSize(KotoliaTheme.bodyMedium)
                          .fontColor(KotoliaTheme.error)
                          .backgroundColor(Color.Transparent)
                          .height(48)
                          .onClick(() => {
                            this.deleteId = profile.id;
                            this.formVisible = false;
                          })
                      }
                      .width('100%')
                      .justifyContent(FlexAlign.End)
                    }
                  }
                  .width('100%')
                  .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
                }, (profile: ServerProfile) => this.rowKey(profile))
              }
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


