// UserScriptsPage - Manage user scripts injected into the browser

import { LibraryStore } from '../model/LibraryStore';
import { UserScript } from '../model/DataTypes';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, GroupCard } from '../common/Components';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';

const SCRIPT_FILE_LIMIT: number = 1024 * 1024;

@ComponentV2
export struct UserScriptsPage {
  @Require @Param store: LibraryStore;

  @Local formVisible: boolean = false;
  @Local editingId: string = '';
  @Local draftName: string = '';
  @Local draftDomain: string = '';
  @Local draftCode: string = '';
  @Local draftTrusted: boolean = false;
  @Local formError: boolean = false;
  @Local deleteId: string = '';

  private openNew(): void {
    this.editingId = '';
    this.draftName = '';
    this.draftDomain = '';
    this.draftCode = '';
    this.draftTrusted = false;
    this.formError = false;
    this.deleteId = '';
    this.formVisible = true;
  }

  private openEdit(script: UserScript): void {
    this.editingId = script.id;
    this.draftName = script.name;
    this.draftDomain = script.domain;
    this.draftCode = script.code;
    this.draftTrusted = script.isTrusted;
    this.formError = false;
    this.deleteId = '';
    this.formVisible = true;
  }

  private closeForm(): void {
    this.formVisible = false;
    this.editingId = '';
  }

  private saveDraft(): void {
    if (this.draftName.trim() === '' || this.draftDomain.trim() === '' ||
      this.draftCode.trim() === '') {
      this.formError = true;
      return;
    }
    if (this.editingId === '') {
      this.store.addUserScript(this.draftName, this.draftDomain, this.draftCode, this.draftTrusted);
    } else {
      this.store.updateUserScript(this.editingId, this.draftName, this.draftDomain,
        this.draftCode, this.draftTrusted);
    }
    this.closeForm();
  }

  private importFile(): void {
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['JavaScript (.js)|.js', 'Text (.txt)|.txt'];
    const viewPicker = new picker.DocumentViewPicker();
    viewPicker.select(options).then((uris: string[]) => {
      if (uris.length === 0) return;
      let content = '';
      try {
        const file = fs.openSync(uris[0], fs.OpenMode.READ_ONLY);
        try {
          const stat = fs.statSync(file.fd);
          if (stat.size <= 0 || stat.size > SCRIPT_FILE_LIMIT) {
            this.store.showToast(I18n.text(this.store.currentLanguage, 'scriptImportFailed'), 'error');
            return;
          }
          const buffer = new ArrayBuffer(stat.size);
          fs.readSync(file.fd, buffer);
          content = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(buffer));
        } finally {
          fs.closeSync(file);
        }
      } catch (e) {
        this.store.showToast(I18n.text(this.store.currentLanguage, 'scriptImportFailed'), 'error');
        return;
      }
      if (content.startsWith('\uFEFF')) content = content.substring(1);
      this.editingId = '';
      this.draftName = '';
      this.draftDomain = '';
      this.draftCode = content;
      this.draftTrusted = false;
      this.formError = false;
      this.deleteId = '';
      this.formVisible = true;
    }).catch(() => {
      this.store.showToast(I18n.text(this.store.currentLanguage, 'scriptImportFailed'), 'error');
    });
  }

  private rowKey(script: UserScript): string {
    return script.id + ':' + script.name + ':' + script.domain + ':' +
      script.isTrusted.toString() + ':' + script.isEnabled.toString();
  }

  build() {
    Column() {
      PageHeader({
        title: I18n.text(this.store.currentLanguage, 'userScripts'),
        showBack: true,
        onBack: () => { this.store.hideSettings(); }
      })

      Scroll() {
        Column() {
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'userScripts') }) {
            Column() {
              Text(I18n.text(this.store.currentLanguage, 'userScriptsHint'))
                .fontSize(KotoliaTheme.bodySmall)
                .fontColor(KotoliaTheme.textSecondary)
                .width('100%')
                .margin({ bottom: KotoliaTheme.spacingMd })

              Row() {
                Button(I18n.text(this.store.currentLanguage, 'importScript'))
                  .fontSize(KotoliaTheme.bodySmall)
                  .fontColor(KotoliaTheme.primary)
                  .backgroundColor(Color.Transparent)
                  .onClick(() => this.importFile())

                Button(I18n.text(this.store.currentLanguage, 'newScript'))
                  .fontSize(KotoliaTheme.bodySmall)
                  .fontColor(Color.White)
                  .backgroundColor(KotoliaTheme.primary)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .margin({ left: KotoliaTheme.spacingSm })
                  .onClick(() => this.openNew())
              }
              .width('100%')

              Text(I18n.text(this.store.currentLanguage, 'userScriptsNotice'))
                .fontSize(KotoliaTheme.caption)
                .fontColor(KotoliaTheme.textHint)
                .width('100%')
                .margin({ top: KotoliaTheme.spacingMd })
            }
          }

          if (this.formVisible) {
            GroupCard({
              title: I18n.text(this.store.currentLanguage,
                this.editingId === '' ? 'newScript' : 'editScript')
            }) {
              Column() {
                TextInput({
                  placeholder: I18n.text(this.store.currentLanguage, 'scriptName'),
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
                  placeholder: I18n.text(this.store.currentLanguage, 'scriptDomain'),
                  text: this.draftDomain
                })
                  .width('100%')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .backgroundColor(KotoliaTheme.surface)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .margin({ top: KotoliaTheme.spacingSm })
                  .onChange((value: string) => {
                    this.draftDomain = value;
                    this.formError = false;
                  })

                TextArea({
                  placeholder: I18n.text(this.store.currentLanguage, 'scriptCode'),
                  text: this.draftCode
                })
                  .width('100%')
                  .height(220)
                  .fontSize(KotoliaTheme.bodySmall)
                  .fontColor(KotoliaTheme.textPrimary)
                  .backgroundColor(KotoliaTheme.surface)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .margin({ top: KotoliaTheme.spacingSm })
                  .onChange((value: string) => {
                    this.draftCode = value;
                    this.formError = false;
                  })

                Row() {
                  Text(I18n.text(this.store.currentLanguage, 'trustScript'))
                    .fontSize(KotoliaTheme.bodyMedium)
                    .fontColor(KotoliaTheme.textPrimary)
                    .layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.draftTrusted })
                    .selectedColor(KotoliaTheme.primary)
                    .onChange((value: boolean) => { this.draftTrusted = value; })
                }
                .width('100%')
                .margin({ top: KotoliaTheme.spacingSm })
                .alignItems(VerticalAlign.Center)

                if (this.formError) {
                  Text(I18n.text(this.store.currentLanguage, 'scriptRequired'))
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
                    .layoutWeight(1)
                    .onClick(() => this.closeForm())

                  Button(I18n.text(this.store.currentLanguage, 'save'))
                    .fontSize(KotoliaTheme.bodyMedium)
                    .fontColor(Color.White)
                    .backgroundColor(KotoliaTheme.primary)
                    .borderRadius(KotoliaTheme.cardRadiusSmall)
                    .layoutWeight(1)
                    .onClick(() => this.saveDraft())
                }
                .width('100%')
                .margin({ top: KotoliaTheme.spacingMd })
              }
            }
          }

          GroupCard({ title: I18n.text(this.store.currentLanguage, 'webVideoScripts') }) {
            Column() {
              if (this.store.userScripts.length === 0) {
                Text(I18n.text(this.store.currentLanguage, 'noScripts'))
                  .fontSize(KotoliaTheme.bodySmall)
                  .fontColor(KotoliaTheme.textSecondary)
                  .width('100%')
              } else {
                ForEach(this.store.userScripts, (script: UserScript) => {
                  Column() {
                    Row() {
                      Column() {
                        Row() {
                          Text(script.name)
                            .fontSize(KotoliaTheme.bodyMedium)
                            .fontColor(KotoliaTheme.textPrimary)
                            .maxLines(1)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })

                          Text(I18n.text(this.store.currentLanguage,
                            script.isTrusted ? 'trusted' : 'untrusted'))
                            .fontSize(KotoliaTheme.caption)
                            .fontColor(script.isTrusted ? Color.White : KotoliaTheme.textHint)
                            .backgroundColor(script.isTrusted ?
                              KotoliaTheme.primary : Color.Transparent)
                            .border({ width: 1, color: script.isTrusted ?
                              KotoliaTheme.primary : KotoliaTheme.divider })
                            .borderRadius(KotoliaTheme.chipRadius)
                            .padding({ left: 8, right: 8, top: 2, bottom: 2 })
                            .margin({ left: KotoliaTheme.spacingSm })
                            .onClick(() => this.store.toggleUserScriptTrust(script.id))
                        }
                        .alignItems(VerticalAlign.Center)

                        Text(script.domain)
                          .fontSize(KotoliaTheme.caption)
                          .fontColor(KotoliaTheme.textSecondary)
                          .margin({ top: 2 })
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      Toggle({ type: ToggleType.Switch, isOn: script.isEnabled })
                        .selectedColor(KotoliaTheme.primary)
                        .onChange((value: boolean) => {
                          this.store.setUserScriptEnabled(script.id, value);
                        })
                    }
                    .width('100%')
                    .alignItems(VerticalAlign.Center)

                    if (this.deleteId === script.id) {
                      Row() {
                        Text(I18n.text(this.store.currentLanguage, 'confirmDeleteScript'))
                          .fontSize(KotoliaTheme.bodySmall)
                          .fontColor(KotoliaTheme.textSecondary)
                          .layoutWeight(1)
                        Button(I18n.text(this.store.currentLanguage, 'cancel'))
                          .fontSize(KotoliaTheme.bodySmall)
                          .fontColor(KotoliaTheme.textSecondary)
                          .backgroundColor(Color.Transparent)
                          .onClick(() => { this.deleteId = ''; })
                        Button(I18n.text(this.store.currentLanguage, 'deleteScript'))
                          .fontSize(KotoliaTheme.bodySmall)
                          .fontColor(KotoliaTheme.error)
                          .backgroundColor(Color.Transparent)
                          .onClick(() => {
                            this.store.removeUserScript(script.id);
                            this.deleteId = '';
                          })
                      }
                      .width('100%')
                      .margin({ top: KotoliaTheme.spacingSm })
                      .alignItems(VerticalAlign.Center)
                    } else {
                      Row() {
                        Button(I18n.text(this.store.currentLanguage, 'edit'))
                          .fontSize(KotoliaTheme.bodySmall)
                          .fontColor(KotoliaTheme.primary)
                          .backgroundColor(Color.Transparent)
                          .onClick(() => this.openEdit(script))
                        Button(I18n.text(this.store.currentLanguage, 'deleteScript'))
                          .fontSize(KotoliaTheme.bodySmall)
                          .fontColor(KotoliaTheme.error)
                          .backgroundColor(Color.Transparent)
                          .onClick(() => {
                            this.deleteId = script.id;
                            this.formVisible = false;
                          })
                      }
                      .width('100%')
                      .justifyContent(FlexAlign.End)
                    }
                  }
                  .width('100%')
                  .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
                }, (script: UserScript) => this.rowKey(script))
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
