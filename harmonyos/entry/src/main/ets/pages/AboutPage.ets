// AboutPage - App version, updates, and license info

import { LibraryStore } from '../model/LibraryStore';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, GroupCard } from '../common/Components';
import { http } from '@kit.NetworkKit';
import { bundleManager, common } from '@kit.AbilityKit';

const RELEASES_API: string =
  'https://api.github.com/repos/QRICHQ/Kotolia/releases?per_page=100&page=1';

@ComponentV2
export struct AboutPage {
  @Require @Param store: LibraryStore;
  @Local isCheckingUpdate: boolean = false;
  @Local updateAvailable: boolean = false;
  @Local availableVersion: string = '';
  @Local installedVersion: string = '';

  private isStableTag(tag: string): boolean {
    if (!tag.startsWith('v') || tag.indexOf('-') >= 0) return false;
    const body = tag.substring(1);
    const parts = body.split('.');
    if (parts.length !== 3) return false;
    for (let i = 0; i < parts.length; i++) {
      if (!/^[0-9]+$/.test(parts[i])) return false;
    }
    return true;
  }

  private compareVersion(left: string, right: string): number {
    const a = left.split('.');
    const b = right.split('.');
    const size = Math.max(a.length, b.length);
    for (let i = 0; i < size; i++) {
      const x = i < a.length ? Number(a[i]) : 0;
      const y = i < b.length ? Number(b[i]) : 0;
      if (x !== y) return x < y ? -1 : 1;
    }
    return 0;
  }

  private checkUpdates(): void {
    if (this.isCheckingUpdate) return;
    this.isCheckingUpdate = true;
    bundleManager.getBundleInfoForSelf(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT)
      .then((info: bundleManager.BundleInfo) => {
        this.installedVersion = info.versionName;
        this.fetchReleases(info.versionName);
      })
      .catch(() => {
        this.isCheckingUpdate = false;
        this.store.showToast('Update check failed', 'error');
      });
  }

  private fetchReleases(installed: string): void {
    const client = http.createHttp();
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.GET,
      expectDataType: http.HttpDataType.STRING,
      header: {
        'User-Agent': 'Kotolia-HarmonyOS',
        'Accept': 'application/vnd.github+json'
      }
    };
    client.request(RELEASES_API, options).then((response: http.HttpResponse) => {
      let best = installed;
      try {
        const items = JSON.parse(String(response.result)) as Record<string, Object>[];
        if (Array.isArray(items)) {
          for (let i = 0; i < items.length; i++) {
            const item = items[i];
            const tag = String(item['tag_name'] ?? '');
            if (item['draft'] === true || item['prerelease'] === true) continue;
            if (!this.isStableTag(tag)) continue;
            const candidate = tag.substring(1);
            if (this.compareVersion(candidate, best) > 0) best = candidate;
          }
        }
      } catch (e) {
        this.isCheckingUpdate = false;
        this.store.showToast('Update check failed', 'error');
        return;
      }
      this.isCheckingUpdate = false;
      if (this.compareVersion(best, installed) > 0) {
        this.availableVersion = best;
        this.updateAvailable = true;
      } else {
        this.availableVersion = '';
        this.updateAvailable = false;
        this.store.showToast('Up to Date', 'info');
      }
    }).catch(() => {
      this.isCheckingUpdate = false;
      this.store.showToast('Update check failed', 'error');
    });
  }

  private openRelease(): void {
    if (this.availableVersion === '') return;
    const url = 'https://github.com/QRICHQ/Kotolia/releases/tag/v' + this.availableVersion;
    const ctx = getContext(this) as common.UIAbilityContext;
    ctx.startAbility({ action: 'ohos.want.action.viewData', uri: url }).catch(() => {
      this.store.showToast('Unable to open release page', 'error');
    });
  }

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'about'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          // App info
          GroupCard({ title: 'Kotolia' }) {
            Column() {
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'version'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text('0.1.0')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textSecondary)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              Row() {
                Text(I18n.text(this.store.currentLanguage, 'platform'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text('HarmonyOS')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textSecondary)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              Row() {
                Text(I18n.text(this.store.currentLanguage, 'license'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text('Apache 2.0')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textSecondary)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
            }
          }

          // Update check
          GroupCard({ title: 'Updates' }) {
            Column() {
              Row() {
                Button('Check for Updates')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(Color.White)
                  .backgroundColor(KotoliaTheme.primary)
                  .borderRadius(KotoliaTheme.cardRadiusSmall)
                  .enabled(!this.isCheckingUpdate)
                  .onClick(() => { this.checkUpdates(); })

                if (this.isCheckingUpdate) {
                  LoadingProgress()
                    .width(KotoliaTheme.iconSmall)
                    .height(KotoliaTheme.iconSmall)
                    .color(KotoliaTheme.primary)
                    .margin({ left: KotoliaTheme.spacingSm })
                }
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              if (this.updateAvailable) {
                Row() {
                  Text('v' + this.availableVersion + ' available')
                    .fontSize(KotoliaTheme.bodyMedium)
                    .fontColor(KotoliaTheme.textPrimary)
                    .layoutWeight(1)
                  Image($r('sys.media.ohos_ic_public_arrow_right'))
                    .width(KotoliaTheme.iconSmall)
                    .height(KotoliaTheme.iconSmall)
                    .fillColor(KotoliaTheme.primary)
                }
                .width('100%')
                .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
                .onClick(() => { this.openRelease(); })
              }
            }
          }

          // Links
          GroupCard({ title: 'Links' }) {
            Column() {
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'githubRepo'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
                  .layoutWeight(1)
                Image($r('sys.media.ohos_ic_public_arrow_right'))
                  .width(KotoliaTheme.iconSmall)
                  .height(KotoliaTheme.iconSmall)
                  .fillColor(KotoliaTheme.textHint)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .onClick(() => {
                this.store.showBrowser('https://github.com/QRICHQ/Kotolia');
              })

              Row() {
                Text(I18n.text(this.store.currentLanguage, 'thirdPartyLicenses'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
                  .layoutWeight(1)
                Image($r('sys.media.ohos_ic_public_arrow_right'))
                  .width(KotoliaTheme.iconSmall)
                  .height(KotoliaTheme.iconSmall)
                  .fillColor(KotoliaTheme.textHint)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .onClick(() => {
                this.store.showSettings('modelLicenses');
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