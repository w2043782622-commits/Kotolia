// BrowserPage - Web browser with video detection and inline player
// Matches Android Browser.kt + BrowserChrome.kt architecture

import { LibraryStore } from '../model/LibraryStore';
import { KotoliaTheme } from '../common/Theme';
import { WebAddress } from '../common/Format';
import { webview } from '@kit.ArkWeb';
import { WebVideo, WebSubtitle, BrowserTab } from '../model/DataTypes';
import { I18n } from '../common/I18n';

@ComponentV2
export struct BrowserPage {
  @Require @Param store: LibraryStore;
  @Local showTabsSheet: boolean = false;
  @Local showWebVideoDialog: boolean = false;
  @Local showWebSubtitleDialog: boolean = false;
  @Local inlineUrl: string = '';
  @Local inlineTitle: string = '';
  @Local showInline: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();
  private inlineController: VideoController = new VideoController();

  private openInline(url: string, title: string): void {
    this.inlineUrl = url;
    this.inlineTitle = title;
    this.showInline = true;
  }

  aboutToAppear(): void {
    if (this.store.browserTabs.length === 0) {
      this.store.createBrowserTab(this.store.browserUrl);
    }
  }

  private runUserScripts(): void {
    const url = this.store.browserUrl;
    for (let i = 0; i < this.store.userScripts.length; i++) {
      const script = this.store.userScripts[i];
      if (script.isEnabled && script.isTrusted && script.domain !== '' &&
          url.indexOf(script.domain) >= 0) {
        this.controller.runJavaScript(script.code).catch(() => { /* ignore */ });
      }
    }
  }

  private showWebVideoOptions(): void {
    if (this.store.webVideos.length === 0) {
      this.store.showToast('No videos found on this page', 'info');
      return;
    }
    this.showWebVideoDialog = true;
  }

  private videoMeta(item: WebVideo): string {
    const parts: string[] = [];
    if (item.isCurrent) parts.push(I18n.text(this.store.currentLanguage, 'current'));
    if (item.quality) parts.push(item.quality);
    if (item.format) parts.push(item.format.toUpperCase());
    if (item.source) parts.push(item.source);
    return parts.join(' · ');
  }
  private isDirectMedia(url: string): boolean {
    const lower = url.toLowerCase();
    return lower.indexOf('.mp4') >= 0 || lower.indexOf('.webm') >= 0 ||
      lower.indexOf('.mkv') >= 0 || lower.indexOf('.m3u8') >= 0 ||
      lower.indexOf('.flv') >= 0 || lower.indexOf('.ts') >= 0;
  }

  private buildDirectVideo(url: string): WebVideo {
    const lower = url.toLowerCase();
    const name = url.substring(url.lastIndexOf('/') + 1);
    const video: WebVideo = {
      id: url,
      url: url,
      title: name,
      quality: '',
      format: lower.substring(lower.lastIndexOf('.') + 1),
      source: 'direct',
      isCurrent: true,
      canPlayDirectly: true,
      canDownload: true
    };
    return video;
  }

  private detectVideos(showAfter: boolean = false): void {
    const script = `(function(){` +
      `var out=[];var subs=[];var seen={};var seenSub={};` +
      `function add(u,t){if(!u||seen[u])return;seen[u]=1;` +
      `out.push({url:u,title:t||document.title,quality:'',format:'',source:'page',` +
      `isCurrent:false,canPlayDirectly:true,canDownload:true});}` +
      `function addSub(u,l,f){if(!u||seenSub[u])return;seenSub[u]=1;` +
      `subs.push({url:u,language:l||'',format:f||'',fileName:'',source:'page'});}` +
      `document.querySelectorAll('video').forEach(function(v){` +
      `add(v.currentSrc||v.src,document.title);` +
      `v.querySelectorAll('track').forEach(function(t){` +
      `var h=t.src||'';var f=h.split('.').pop().split('?')[0];` +
      `addSub(h,t.srclang||'',f);});});` +
      `document.querySelectorAll('a[href]').forEach(function(a){` +
      `var h=a.href||'';var f=h.split('.').pop().split('?')[0];` +
      `if(/\\.(mp4|mkv|webm|m3u8|flv|ts)(\\?|$)/i.test(h))add(h,a.textContent||document.title);` +
      `if(/\\.(vtt|srt|ass)(\\?|$)/i.test(h))addSub(h,'',f);});` +
      `return JSON.stringify({videos:out.slice(0,20),subtitles:subs.slice(0,20)});})()`;
    this.controller.runJavaScript(script).then((result: string) => {
      let videos: WebVideo[] = [];
      const pageUrl = this.store.browserUrl;
      if (this.isDirectMedia(pageUrl)) {
        videos.push(this.buildDirectVideo(pageUrl));
      }
      const subtitles: WebSubtitle[] = [];
      try {
        const parsed = JSON.parse(result) as Record<string, Object>;
        const rawVideos = parsed['videos'] as Record<string, Object>[];
        if (Array.isArray(rawVideos)) {
          const parsedVideos: WebVideo[] = rawVideos.map((item: Record<string, Object>) => {
            const video: WebVideo = {
              id: String(item['url'] ?? ''),
              url: String(item['url'] ?? ''),
              title: String(item['title'] ?? ''),
              quality: String(item['quality'] ?? ''),
              format: String(item['format'] ?? ''),
              source: String(item['source'] ?? ''),
              isCurrent: Boolean(item['isCurrent'] ?? false),
              canPlayDirectly: Boolean(item['canPlayDirectly'] ?? true),
              canDownload: Boolean(item['canDownload'] ?? true)
            };
            return video;
          });
          for (let i = 0; i < parsedVideos.length; i++) {
            videos.push(parsedVideos[i]);
          }
        }
        const rawSubs = parsed['subtitles'] as Record<string, Object>[];
        if (Array.isArray(rawSubs)) {
          rawSubs.forEach((item: Record<string, Object>) => {
            const subtitle: WebSubtitle = {
              id: String(item['url'] ?? ''),
              url: String(item['url'] ?? ''),
              language: String(item['language'] ?? ''),
              format: String(item['format'] ?? ''),
              fileName: String(item['fileName'] ?? ''),
              source: String(item['source'] ?? '')
            };
            subtitles.push(subtitle);
          });
        }
      } catch (e) { /* keep empty */ }
      this.store.updateWebVideos(videos);
      this.store.updateWebSubtitles(subtitles);
      if (showAfter) {
        this.showWebVideoOptions();
      }
    }).catch(() => {
      if (!showAfter) {
        return;
      }
      if (this.isDirectMedia(this.store.browserUrl)) {
        this.store.updateWebVideos([this.buildDirectVideo(this.store.browserUrl)]);
        this.showWebVideoOptions();
      } else {
        this.store.showToast('Page is not ready', 'info');
      }
    });
  }
  build() {
    Column() {
      // WebView area
      Stack() {
        // Web component (HarmonyOS Web)
        Web({ src: this.store.browserUrl, controller: this.controller })
          .width('100%')
          .layoutWeight(1)
          .domStorageAccess(true)
          .fileAccess(true)
          .onlineImageAccess(true)
          .javaScriptAccess(true)
          .mixedMode(MixedMode.All)
          .onPageBegin((e) => {
            this.store.setBrowserLoading(true);
          })
          .onPageEnd((e) => {
            this.store.setBrowserLoading(false);
            this.store.setBrowserUrl(e.url);
            this.store.visitPage(e.url, this.store.browserUrl);
            this.detectVideos();
            this.runUserScripts();
          })
          .onTitleReceive((e) => {
            if (this.store.currentBrowserTabId) {
              this.store.updateBrowserTab(this.store.currentBrowserTabId, {
                title: e.title,
                url: this.store.browserUrl
              });
            }
          })

        // Loading indicator
        if (this.store.isBrowserLoading) {
          Row() {
            LoadingProgress()
              .width(KotoliaTheme.iconMedium)
              .height(KotoliaTheme.iconMedium)
              .color(KotoliaTheme.primary)
          }
          .position({ x: '45%', y: '5%' })
        }

        // Tabs sheet
        if (this.showTabsSheet) {
          Column() {
            Row() {
              Text(I18n.text(this.store.currentLanguage, 'tabs'))
                .fontSize(KotoliaTheme.titleMedium)
                .fontWeight(FontWeight.Medium)
                .fontColor(KotoliaTheme.textPrimary)
                .layoutWeight(1)
              Text(I18n.text(this.store.currentLanguage, 'newTab'))
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.primary)
                .margin({ right: KotoliaTheme.spacingLg })
                .onClick(() => { this.store.createBrowserTab(''); })
              Text(I18n.text(this.store.currentLanguage, 'done'))
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.primary)
                .onClick(() => { this.showTabsSheet = false; })
            }
            .width('100%')
            .padding(KotoliaTheme.spacingLg)

            List() {
              ForEach(this.store.browserTabs, (tab: BrowserTab) => {
                ListItem() {
                  Row() {
                    Column() {
                      Text(tab.title || tab.url)
                        .fontSize(KotoliaTheme.bodyMedium)
                        .fontColor(KotoliaTheme.textPrimary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(tab.url)
                        .fontSize(KotoliaTheme.caption)
                        .fontColor(KotoliaTheme.textSecondary)
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    Text(I18n.text(this.store.currentLanguage, 'close'))
                      .fontSize(KotoliaTheme.caption)
                      .fontColor(KotoliaTheme.error)
                      .onClick(() => { this.store.closeBrowserTab(tab.id); })
                  }
                  .width('100%')
                  .padding(KotoliaTheme.spacingMd)
                  .onClick(() => {
                    this.store.selectBrowserTab(tab.id);
                    this.showTabsSheet = false;
                  })
                }
              }, (tab: BrowserTab) => tab.id)
            }
            .layoutWeight(1)
          }
          .width('90%')
          .height('70%')
          .backgroundColor(KotoliaTheme.cardBg)
          .borderRadius(KotoliaTheme.dialogRadius)
          .position({ x: '5%', y: '10%' })
        }

        // Web video panel
        if (this.showWebVideoDialog) {
          Column() {
            Row() {
              Text(I18n.text(this.store.currentLanguage, 'webVideos') + ' (' + this.store.webVideos.length + ')')
                .fontSize(KotoliaTheme.titleMedium)
                .fontWeight(FontWeight.Medium)
                .fontColor(KotoliaTheme.textPrimary)
                .layoutWeight(1)
              Text(I18n.text(this.store.currentLanguage, 'done'))
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.primary)
                .onClick(() => { this.showWebVideoDialog = false; })
            }
            .width('100%')
            .padding(KotoliaTheme.spacingLg)

            List() {
              ForEach(this.store.webVideos, (item: WebVideo) => {
                ListItem() {
                  Column() {
                    Text(item.title !== '' ? item.title : item.url)
                      .fontSize(KotoliaTheme.bodyMedium)
                      .fontColor(KotoliaTheme.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Text(this.videoMeta(item))
                      .fontSize(KotoliaTheme.caption)
                      .fontColor(KotoliaTheme.textSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Text(item.url)
                      .fontSize(10)
                      .fontColor(KotoliaTheme.textHint)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Row() {
                      Text(I18n.text(this.store.currentLanguage, 'play'))
                        .fontSize(KotoliaTheme.bodySmall)
                        .fontColor(KotoliaTheme.primary)
                        .onClick(() => {
                          this.showWebVideoDialog = false;
                          this.openInline(item.url, item.title);
                        })
                      Text(I18n.text(this.store.currentLanguage, 'download'))
                        .fontSize(KotoliaTheme.bodySmall)
                        .fontColor(KotoliaTheme.primary)
                        .margin({ left: KotoliaTheme.spacingLg })
                        .onClick(() => {
                          this.showWebVideoDialog = false;
                          this.store.startDownload(item.url, item.title);
                        })
                    }
                    .width('100%')
                    .margin({ top: KotoliaTheme.spacingSm })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')
                  .padding(KotoliaTheme.spacingMd)
                }
              }, (item: WebVideo) => item.url)
            }
            .layoutWeight(1)
          }
          .width('90%')
          .height('60%')
          .backgroundColor(KotoliaTheme.cardBg)
          .borderRadius(KotoliaTheme.dialogRadius)
          .position({ x: '5%', y: '10%' })
        }

        // Web subtitle panel
        if (this.showWebSubtitleDialog) {
          Column() {
            Row() {
              Text(I18n.text(this.store.currentLanguage, 'webSubtitles') + ' (' + this.store.webSubtitles.length + ')')
                .fontSize(KotoliaTheme.titleMedium)
                .fontWeight(FontWeight.Medium)
                .fontColor(KotoliaTheme.textPrimary)
                .layoutWeight(1)
              Text(I18n.text(this.store.currentLanguage, 'done'))
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.primary)
                .onClick(() => { this.showWebSubtitleDialog = false; })
            }
            .width('100%')
            .padding(KotoliaTheme.spacingLg)

            List() {
              ForEach(this.store.webSubtitles, (item: WebSubtitle) => {
                ListItem() {
                  Column() {
                    Text(item.language !== '' ? item.language : item.url)
                      .fontSize(KotoliaTheme.bodyMedium)
                      .fontColor(KotoliaTheme.textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Text(item.url)
                      .fontSize(KotoliaTheme.caption)
                      .fontColor(KotoliaTheme.textSecondary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .width('100%')
                    Text(I18n.text(this.store.currentLanguage, 'import'))
                      .fontSize(KotoliaTheme.bodySmall)
                      .fontColor(KotoliaTheme.primary)
                      .margin({ top: KotoliaTheme.spacingSm })
                      .onClick(() => {
                        this.showWebSubtitleDialog = false;
                        this.store.importWebSubtitle(item.url, item.language);
                      })
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')
                  .padding(KotoliaTheme.spacingMd)
                }
              }, (item: WebSubtitle) => item.url)
            }
            .layoutWeight(1)
          }
          .width('90%')
          .height('50%')
          .backgroundColor(KotoliaTheme.cardBg)
          .borderRadius(KotoliaTheme.dialogRadius)
          .position({ x: '5%', y: '15%' })
        }

        // Inline player
        if (this.showInline) {
          Column() {
            Video({
              src: this.store.resolveMediaUri(this.inlineUrl),
              controller: this.inlineController
            })
              .width('100%')
              .layoutWeight(1)
              .autoPlay(true)
              .controls(true)
            Row() {
              Text(this.inlineTitle)
                .fontSize(KotoliaTheme.caption)
                .fontColor(Color.White)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)
              Text(I18n.text(this.store.currentLanguage, 'full'))
                .fontSize(KotoliaTheme.caption)
                .fontColor(KotoliaTheme.primary)
                .margin({ left: KotoliaTheme.spacingMd })
                .onClick(() => {
                  this.showInline = false;
                  this.store.playWebVideo(this.inlineUrl, this.inlineTitle);
                })
              Text(I18n.text(this.store.currentLanguage, 'close'))
                .fontSize(KotoliaTheme.caption)
                .fontColor(Color.White)
                .margin({ left: KotoliaTheme.spacingMd })
                .onClick(() => { this.showInline = false; })
            }
            .width('100%')
            .padding(KotoliaTheme.spacingSm)
          }
          .width('90%')
          .height('40%')
          .backgroundColor(Color.Black)
          .borderRadius(KotoliaTheme.cardRadius)
          .position({ x: '5%', y: '52%' })
        }
      }
      .width('100%')
      .layoutWeight(1)

      // Bottom toolbar (browser chrome)
      this.BrowserToolbar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }

  @Builder
  BrowserToolbar() {
    Column() {
      // URL bar
      Row() {
        // Back button
        Image($r('sys.media.ohos_ic_public_arrow_left'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textSecondary)
          .onClick(() => {
            // Web backward navigation - handled by Web component
          })

        // URL display/input
        TextInput({ text: this.store.browserUrl,
                    placeholder: 'Enter URL or video link' })
          .layoutWeight(1)
          .fontSize(KotoliaTheme.bodySmall)
          .fontColor(KotoliaTheme.textPrimary)
          .backgroundColor(KotoliaTheme.surface)
          .borderRadius(KotoliaTheme.cardRadiusSmall)
          .height(32)
          .margin({ left: KotoliaTheme.spacingSm, right: KotoliaTheme.spacingSm })
          .onChange((value: string) => {
            this.store.setBrowserUrl(value);
          })

        // Forward button
        Image($r('sys.media.ohos_ic_public_arrow_right'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textSecondary)
          .onClick(() => {
            // Web forward navigation
          })
      }
      .width('100%')
      .padding({ left: KotoliaTheme.spacingSm, right: KotoliaTheme.spacingSm })
      .alignItems(VerticalAlign.Center)

      // Action buttons row
      Row() {
        // Refresh
        Image($r('sys.media.ohos_ic_public_restore'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textSecondary)
          .onClick(() => {
            // Refresh page
          })

        // Web video detection
        Image($r('sys.media.ohos_ic_public_video'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(this.store.webVideos.length > 0 ?
            KotoliaTheme.primary : KotoliaTheme.textSecondary)
          .onClick(() => {
            this.detectVideos(true);
          })

        // Web subtitle detection
        Text('CC')
          .fontSize(KotoliaTheme.caption)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.store.webSubtitles.length > 0 ?
            KotoliaTheme.primary : KotoliaTheme.textSecondary)
          .margin({ left: KotoliaTheme.spacingMd })
          .onClick(() => {
            if (this.store.webSubtitles.length === 0) {
              this.store.showToast('No subtitles found on this page', 'info');
              return;
            }
            this.showWebSubtitleDialog = true;
          })

        // Bookmark
        Image($r('sys.media.ohos_ic_public_albums'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textSecondary)
          .onClick(() => {
            this.store.addBookmark(this.store.browserUrl, this.store.browserUrl);
          })

        // Tabs
        Row() {
          Image($r('sys.media.ohos_ic_public_more'))
            .width(KotoliaTheme.iconSmall)
            .height(KotoliaTheme.iconSmall)
            .fillColor(KotoliaTheme.textSecondary)
          if (this.store.browserTabs.length > 1) {
            Text(`${this.store.browserTabs.length}`)
              .fontSize(10)
              .fontColor(KotoliaTheme.primary)
              .fontWeight(FontWeight.Bold)
          }
        }
        .onClick(() => { this.showTabsSheet = true; })

        // Close browser
        Image($r('sys.media.ohos_ic_public_close'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textSecondary)
          .onClick(() => { this.store.hideBrowser(); })
      }
      .width('100%')
      .justifyContent(FlexAlign.SpaceAround)
      .padding({ top: 4, bottom: 4 })
    }
    .width('100%')
    .backgroundColor(KotoliaTheme.bottomBarBg)
    .border({ width: { top: 1 }, color: KotoliaTheme.divider })
  }
}