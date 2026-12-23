// BrowserPage - Web browser with video detection and inline player
// Matches Android Browser.kt + BrowserChrome.kt architecture

import { LibraryStore } from '../model/LibraryStore';
import { KotoliaTheme } from '../common/Theme';
import { WebAddress } from '../common/Format';
import { webview } from '@kit.ArkWeb';
import { WebVideo, WebSubtitle, BrowserTab } from '../model/DataTypes';
import { I18n } from '../common/I18n';
import { util } from '@kit.ArkTS';
import { pasteboard } from '@kit.BasicServicesKit';
import { LazySource } from '../common/LazyData';

@ComponentV2
export struct BrowserPage {
  @Require @Param store: LibraryStore;
  @Local showTabsSheet: boolean = false;
  private tabSource: LazySource<BrowserTab> = new LazySource<BrowserTab>();
  @Local showWebVideoDialog: boolean = false;
  @Local showWebSubtitleDialog: boolean = false;
  @Local inlineUrl: string = '';
  @Local inlineTitle: string = '';
  @Local showInline: boolean = false;
  @Local canGoBack: boolean = false;
  @Local canGoForward: boolean = false;
  @Local pageTitle: string = '';
  @Local showFind: boolean = false;
  @Local findQuery: string = '';
  @Local findCurrent: number = 0;
  @Local findTotal: number = 0;
  @Local showLinkSheet: boolean = false;
  @Local linkUrl: string = '';
  private controller: webview.WebviewController = new webview.WebviewController();
  private inlineController: VideoController = new VideoController();
  private adHosts: string[] = [];

  private loadAdHosts(): void {
    if (this.adHosts.length > 0) return;
    const ctx = this.getUIContext().getHostContext();
    if (!ctx) return;
    ctx.resourceManager.getRawFileContent('ad-hosts.txt').then((data: Uint8Array) => {
      const text = util.TextDecoder.create('utf-8').decodeToString(data);
      const lines = text.split('\n');
      const hosts: string[] = [];
      for (let i = 0; i < lines.length; i++) {
        const host = lines[i].trim().toLowerCase();
        if (host !== '' && !host.startsWith('#')) hosts.push(host);
      }
      this.adHosts = hosts;
    }).catch(() => { /* ignore */ });
  }

  private hostOf(url: string): string {
    const scheme = url.indexOf('://');
    if (scheme < 0) return '';
    const rest = url.substring(scheme + 3);
    let end = rest.length;
    const stops = ['/', '?', '#', ':'];
    for (let i = 0; i < stops.length; i++) {
      const at = rest.indexOf(stops[i]);
      if (at >= 0 && at < end) end = at;
    }
    return rest.substring(0, end).toLowerCase();
  }

  private isBlockedHost(host: string): boolean {
    for (let i = 0; i < this.adHosts.length; i++) {
      const blocked = this.adHosts[i];
      if (host === blocked || host.endsWith('.' + blocked)) return true;
    }
    return false;
  }

  private updateNavigationState(): void {
    try {
      this.canGoBack = this.controller.accessBackward();
      this.canGoForward = this.controller.accessForward();
    } catch (e) {
      this.canGoBack = false;
      this.canGoForward = false;
    }
  }

  private navigateTo(raw: string): void {
    const url = WebAddress.normalize(raw.trim());
    if (!WebAddress.isValid(url)) {
      this.store.showToast('Invalid URL', 'error');
      return;
    }
    this.store.setBrowserUrl(url);
    try {
      this.controller.loadUrl(url);
    } catch (e) {
      this.store.showToast('Failed to open page', 'error');
    }
  }

  private openInline(url: string, title: string): void {
    this.inlineUrl = url;
    this.inlineTitle = title;
    this.showInline = true;
  }

  aboutToAppear(): void {
    this.loadAdHosts();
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

  private sameUrl(a: string, b: string): boolean {
    let x = a !== '' ? a : '/';
    let y = b !== '' ? b : '/';
    if (x.length > 1 && x.charAt(x.length - 1) === '/') x = x.substring(0, x.length - 1);
    if (y.length > 1 && y.charAt(y.length - 1) === '/') y = y.substring(0, y.length - 1);
    return x === y;
  }

  private currentBookmarkId(): string {
    const url = this.store.browserUrl;
    for (let i = 0; i < this.store.bookmarks.length; i++) {
      if (this.sameUrl(this.store.bookmarks[i].url, url)) return this.store.bookmarks[i].id;
    }
    return '';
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

  private shareCurrentUrl(): void {
    const url = this.store.browserUrl;
    if (url === '') {
      this.store.showToast('Nothing to share', 'info');
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
      const board = pasteboard.getSystemPasteboard();
      board.setData(data).then(() => {
        this.store.showToast(I18n.text(this.store.currentLanguage, 'linkCopied'), 'success');
      }).catch(() => {
        this.store.showToast('Copy failed', 'error');
      });
    } catch (e) {
      this.store.showToast('Copy failed', 'error');
    }
  }

  private openLinkInNewTab(): void {
    const url = this.linkUrl;
    this.showLinkSheet = false;
    if (url === '') return;
    this.store.createBrowserTab(url);
    try {
      this.controller.loadUrl(url);
    } catch (e) {
      this.store.showToast('Failed to open page', 'error');
    }
  }

  private openLinkHere(): void {
    const url = this.linkUrl;
    this.showLinkSheet = false;
    if (url === '') return;
    this.store.setBrowserUrl(url);
    try {
      this.controller.loadUrl(url);
    } catch (e) {
      this.store.showToast('Failed to open page', 'error');
    }
  }

  private buildFindScript(cmd: string, query: string): string {
    const encCmd = encodeURIComponent(cmd);
    const encQuery = encodeURIComponent(query);
    return '(function(){' +
      'var CMD=decodeURIComponent("' + encCmd + '");' +
      'var Q=decodeURIComponent("' + encQuery + '");' +
      'var KEY="__ktFind";' +
      'function clearAll(){' +
        'var st=window[KEY];' +
        'if(st&&st.marks){for(var i=0;i<st.marks.length;i++){var m=st.marks[i];' +
          'var p=m.parentNode;if(p){p.replaceChild(document.createTextNode(m.textContent||""),m);p.normalize();}}}' +
        'window[KEY]={marks:[],index:-1};' +
      '}' +
      'function activate(i){' +
        'var st=window[KEY];if(!st||st.marks.length===0)return 0;' +
        'if(i<0)i=st.marks.length-1;if(i>=st.marks.length)i=0;st.index=i;' +
        'for(var j=0;j<st.marks.length;j++){st.marks[j].style.backgroundColor="#FFEB3B";' +
          'st.marks[j].style.outline="none";}' +
        'var m=st.marks[i];m.style.backgroundColor="#FF9800";m.style.outline="2px solid #E65100";' +
        'if(m.scrollIntoView)m.scrollIntoView({block:"center",inline:"nearest"});return i+1;' +
      '}' +
      'function doSearch(){' +
        'clearAll();if(!Q)return 0;var root=document.body;if(!root)return 0;' +
        'var lq=Q.toLowerCase();' +
        'var walker=document.createTreeWalker(root,NodeFilter.SHOW_TEXT,null);' +
        'var nodes=[];var n;while((n=walker.nextNode())){nodes.push(n);}' +
        'var marks=[];' +
        'for(var k=0;k<nodes.length;k++){' +
          'var node=nodes[k];var text=node.nodeValue||"";var lower=text.toLowerCase();' +
          'var parent=node.parentNode;if(!parent)continue;var tag=parent.nodeName;' +
          'if(tag==="SCRIPT"||tag==="STYLE"||tag==="NOSCRIPT"||tag==="TEXTAREA"||tag==="MARK")continue;' +
          'var idx=lower.indexOf(lq);if(idx<0)continue;' +
          'var frag=document.createDocumentFragment();var last=0;' +
          'while(idx>=0){' +
            'if(idx>last)frag.appendChild(document.createTextNode(text.substring(last,idx)));' +
            'var mk=document.createElement("mark");mk.setAttribute("data-kt-find","1");' +
            'mk.style.backgroundColor="#FFEB3B";mk.style.color="#000000";' +
            'mk.textContent=text.substring(idx,idx+Q.length);frag.appendChild(mk);marks.push(mk);' +
            'last=idx+Q.length;idx=lower.indexOf(lq,last);' +
          '}' +
          'if(last<text.length)frag.appendChild(document.createTextNode(text.substring(last)));' +
          'parent.replaceChild(frag,node);' +
        '}' +
        'window[KEY]={marks:marks,index:-1};if(marks.length===0)return 0;return activate(0);' +
      '}' +
      'if(CMD==="search")return doSearch();' +
      'if(CMD==="next"){var s1=window[KEY];if(!s1||s1.marks.length===0)return 0;return activate(s1.index+1);}' +
      'if(CMD==="prev"){var s2=window[KEY];if(!s2||s2.marks.length===0)return 0;return activate(s2.index-1);}' +
      'if(CMD==="clear"){clearAll();return 0;}' +
      'return 0;' +
      '})()';
  }

  private runFind(cmd: string, query: string): void {
    const script = this.buildFindScript(cmd, query);
    this.controller.runJavaScript(script).then((result: string) => {
      const value = Number(result);
      const count = Number.isNaN(value) ? 0 : value;
      if (cmd === 'search') {
        this.findTotal = count;
        this.findCurrent = count > 0 ? 1 : 0;
      } else if (cmd === 'next' || cmd === 'prev') {
        this.findCurrent = count;
      } else {
        this.findTotal = 0;
        this.findCurrent = 0;
      }
    }).catch(() => {
      this.findTotal = 0;
      this.findCurrent = 0;
    });
  }

  private toggleFind(): void {
    if (this.showFind) {
      this.closeFind();
      return;
    }
    this.showFind = true;
    this.findQuery = '';
    this.findCurrent = 0;
    this.findTotal = 0;
  }

  private closeFind(): void {
    this.showFind = false;
    this.findQuery = '';
    this.findCurrent = 0;
    this.findTotal = 0;
    this.runFind('clear', '');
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
            this.updateNavigationState();
          })
          .onPageEnd((e) => {
            this.store.setBrowserLoading(false);
            this.store.setBrowserUrl(e.url);
            this.store.visitPage(e.url, this.pageTitle !== '' ? this.pageTitle : e.url);
            if (this.store.currentBrowserTabId) {
              this.store.updateBrowserTab(this.store.currentBrowserTabId, {
                title: this.pageTitle !== '' ? this.pageTitle : e.url,
                url: e.url
              });
            }
            this.updateNavigationState();
            this.detectVideos();
            this.runUserScripts();
          })
          .onInterceptRequest((event: OnInterceptRequestEvent) => {
            if (!this.store.preferences.adBlockEnabled) return null;
            const request = event.request;
            if (request.isMainFrame()) return null;
            const host = this.hostOf(request.getRequestUrl());
            if (host === '' || !this.isBlockedHost(host)) return null;
            const response = new WebResourceResponse();
            response.setResponseCode(204);
            response.setReasonMessage('No Content');
            response.setResponseMimeType('text/plain');
            response.setResponseEncoding('utf-8');
            const headers: Header[] = [];
            response.setResponseHeader(headers);
            return response;
          })
          .onTitleReceive((e) => {
            this.pageTitle = e.title;
            if (this.store.currentBrowserTabId) {
              this.store.updateBrowserTab(this.store.currentBrowserTabId, {
                title: e.title,
                url: this.store.browserUrl
              });
            }
          })
          .onContextMenuShow((event: OnContextMenuShowEvent) => {
            let link = '';
            try {
              link = event.param.getLinkUrl();
            } catch (e) {
              link = '';
            }
            if (link === '' ||
                (link.indexOf('http://') !== 0 && link.indexOf('https://') !== 0)) {
              return false;
            }
            event.result.closeContextMenu();
            this.linkUrl = link;
            this.showLinkSheet = true;
            return true;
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
                .onClick(() => { this.store.createBrowserTab('');
                  this.tabSource.setItems(this.store.browserTabs); })
              Text(I18n.text(this.store.currentLanguage, 'done'))
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.primary)
                .onClick(() => { this.showTabsSheet = false; })
            }
            .width('100%')
            .padding(KotoliaTheme.spacingLg)

            List() {
              LazyForEach(this.tabSource, (tab: BrowserTab) => {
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
                      .height(48)
                      .textAlign(TextAlign.Center)
                      .accessibilityText(I18n.text(this.store.currentLanguage, 'close'))
                      .onClick(() => { this.store.closeBrowserTab(tab.id);
                        this.tabSource.setItems(this.store.browserTabs); })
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

        // Link long-press bottom sheet
        if (this.showLinkSheet) {
          Column() {
            Blank()
              .width('100%')
              .layoutWeight(1)
              .onClick(() => { this.showLinkSheet = false; })

            Column() {
              Text(I18n.text(this.store.currentLanguage, 'linkActions'))
                .fontSize(KotoliaTheme.titleSmall)
                .fontWeight(FontWeight.Medium)
                .fontColor(KotoliaTheme.textPrimary)
                .width('100%')
              Text(this.linkUrl)
                .fontSize(KotoliaTheme.caption)
                .fontColor(KotoliaTheme.textSecondary)
                .maxLines(2)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .margin({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingLg })
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'openInNewTab'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
                  .layoutWeight(1)
                  .onClick(() => { this.openLinkInNewTab(); })
                Text(I18n.text(this.store.currentLanguage, 'openHere'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
                  .layoutWeight(1)
                  .textAlign(TextAlign.End)
                  .onClick(() => { this.openLinkHere(); })
              }
              .width('100%')
              .margin({ bottom: KotoliaTheme.spacingMd })
              Text(I18n.text(this.store.currentLanguage, 'cancel'))
                .fontSize(KotoliaTheme.bodyMedium)
                .fontColor(KotoliaTheme.textSecondary)
                .width('100%')
                .textAlign(TextAlign.Center)
                .onClick(() => { this.showLinkSheet = false; })
            }
            .width('100%')
            .padding(KotoliaTheme.spacingLg)
            .backgroundColor(KotoliaTheme.cardBg)
            .borderRadius({ topLeft: KotoliaTheme.dialogRadius, topRight: KotoliaTheme.dialogRadius })
          }
          .width('100%')
          .height('100%')
          .backgroundColor(KotoliaTheme.overlayBg)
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

      if (this.showFind) {
        this.FindBar()
      }

      // Bottom toolbar (browser chrome)
      this.BrowserToolbar()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }

  @Builder
  FindBar() {
    Row() {
      TextInput({ text: this.findQuery,
                  placeholder: I18n.text(this.store.currentLanguage, 'findPlaceholder') })
        .layoutWeight(1)
        .height(32)
        .fontSize(KotoliaTheme.bodySmall)
        .fontColor(KotoliaTheme.textPrimary)
        .backgroundColor(KotoliaTheme.surface)
        .borderRadius(KotoliaTheme.cardRadiusSmall)
        .padding({ left: KotoliaTheme.spacingSm, right: KotoliaTheme.spacingSm })
        .onChange((value: string) => {
          this.findQuery = value;
          this.runFind('search', value);
        })
        .onSubmit((enterKey: EnterKeyType) => {
          this.runFind('next', this.findQuery);
        })

      Text(this.findQuery !== '' ? (this.findCurrent + '/' + this.findTotal) : '')
        .fontSize(KotoliaTheme.caption)
        .fontColor(KotoliaTheme.textSecondary)
        .width(48)
        .textAlign(TextAlign.Center)

      Image($r('sys.media.ohos_ic_public_arrow_left'))
        .width(KotoliaTheme.iconSmall)
        .height(KotoliaTheme.iconSmall)
        .fillColor(this.findTotal > 0 ? KotoliaTheme.textPrimary : KotoliaTheme.textHint)
        .onClick(() => {
          if (this.findTotal > 0) this.runFind('prev', this.findQuery);
        })

      Image($r('sys.media.ohos_ic_public_arrow_right'))
        .width(KotoliaTheme.iconSmall)
        .height(KotoliaTheme.iconSmall)
        .fillColor(this.findTotal > 0 ? KotoliaTheme.textPrimary : KotoliaTheme.textHint)
        .margin({ left: KotoliaTheme.spacingSm, right: KotoliaTheme.spacingSm })
        .onClick(() => {
          if (this.findTotal > 0) this.runFind('next', this.findQuery);
        })

      Image($r('sys.media.ohos_ic_public_close'))
        .width(KotoliaTheme.iconSmall)
        .height(KotoliaTheme.iconSmall)
        .fillColor(KotoliaTheme.textSecondary)
        .onClick(() => { this.closeFind(); })
    }
    .width('100%')
    .padding({ left: KotoliaTheme.spacingSm, right: KotoliaTheme.spacingSm,
      top: 4, bottom: 4 })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(KotoliaTheme.bottomBarBg)
    .border({ width: { top: 1 }, color: KotoliaTheme.divider })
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
          .fillColor(this.canGoBack ? KotoliaTheme.textPrimary : KotoliaTheme.textHint)
          .onClick(() => {
            if (this.canGoBack) this.controller.backward();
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
          .onSubmit((enterKey: EnterKeyType) => {
            this.navigateTo(this.store.browserUrl);
          })

        // Forward button
        Image($r('sys.media.ohos_ic_public_arrow_right'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(this.canGoForward ? KotoliaTheme.textPrimary : KotoliaTheme.textHint)
          .onClick(() => {
            if (this.canGoForward) this.controller.forward();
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
            try {
              this.controller.refresh();
            } catch (e) { /* ignore */ }
          })

        // Find in page
        Image($r('sys.media.ohos_ic_public_search_filled'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(this.showFind ? KotoliaTheme.primary : KotoliaTheme.textSecondary)
          .onClick(() => { this.toggleFind(); })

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

        // Bookmark (reflects whether the current page is already saved)
        Image($r('sys.media.ohos_ic_public_albums'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(this.currentBookmarkId() !== '' ?
            KotoliaTheme.primary : KotoliaTheme.textSecondary)
          .onClick(() => {
            const existingId = this.currentBookmarkId();
            if (existingId !== '') {
              this.store.removeBookmark(existingId);
              this.store.showToast('Bookmark removed', 'info');
              return;
            }
            if (this.store.browserUrl === '') return;
            this.store.addBookmark(this.store.browserUrl,
              this.pageTitle !== '' ? this.pageTitle : this.store.browserUrl);
          })

        // Share (copy link)
        Image($r('sys.media.ohos_ic_public_share'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textSecondary)
          .onClick(() => { this.shareCurrentUrl(); })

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
        .onClick(() => { this.showTabsSheet = true;
              this.tabSource.setItems(this.store.browserTabs); })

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

