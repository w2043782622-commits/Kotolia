// SubtitlePage - Standalone subtitle management page
// Used when viewing subtitles outside of the playback context

import { LibraryStore } from '../model/LibraryStore';
import { SubtitleCue, SubtitleVersion } from '../model/DataTypes';
import { KotoliaTheme } from '../common/Theme';
import { I18n } from '../common/I18n';
import { PageHeader, EmptyState } from '../common/Components';
import { Format } from '../common/Format';
import { LazySource } from '../common/LazyData';

@ComponentV2
export struct SubtitlePage {
  @Require @Param store: LibraryStore;
  @Local searchQuery: string = '';
  @Local showVersionDialog: boolean = false;
  private cueSource: LazySource<SubtitleCue> = new LazySource<SubtitleCue>();

  aboutToAppear(): void {
    this.cueSource.setItems(this.getFilteredCues());
  }

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'subtitles'), showBack: true,
        onBack: () => { /* Navigate back */ } })

      // Search bar
      Row() {
        Image($r('sys.media.ohos_ic_public_search_filled'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textHint)
          .margin({ right: KotoliaTheme.spacingSm })
        TextInput({ placeholder: I18n.text(this.store.currentLanguage, 'searchSubtitles'), text: this.searchQuery })
          .layoutWeight(1)
          .fontSize(KotoliaTheme.bodyMedium)
          .onChange((value: string) => { this.searchQuery = value;
            this.cueSource.setItems(this.getFilteredCues()); })
      }
      .width('100%')
      .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
                top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

      // Version selector
      if (this.store.subtitleVersions.length > 0) {
        Row() {
          Text(I18n.text(this.store.currentLanguage, 'versionLabel'))
            .fontSize(KotoliaTheme.bodySmall)
            .fontColor(KotoliaTheme.textSecondary)
          Select(this.store.subtitleVersions.map((v: SubtitleVersion): SelectOption => {
            return { value: v.name };
          }))
            .selected(0)
            .onSelect((index: number) => {
              if (this.store.subtitleVersions[index]) {
                this.store.selectSubtitleVersion(this.store.currentVideoId,
                  this.store.subtitleVersions[index].id);
              }
            })
        }
        .width('100%')
        .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg })
      }

      // Subtitle list
      if (this.store.subtitleCues.length === 0) {
        EmptyState({
          title: I18n.text(this.store.currentLanguage, 'noSubtitles'),
          hint: 'Generate subtitles from audio or import an SRT file',
          iconResource: $r('sys.media.ohos_ic_public_text')
        }) {
          Column() {
            Button(I18n.text(this.store.currentLanguage, 'createSubtitles'))
              .fontSize(KotoliaTheme.bodyMedium)
              .fontColor(Color.White)
              .backgroundColor(KotoliaTheme.primary)
              .borderRadius(KotoliaTheme.cardRadiusSmall)
              .onClick(() => {
                if (this.store.currentVideoId) {
                  this.store.generateSubtitles(
                    this.store.currentVideoId, 'auto', false);
                }
              })
          }
        }
      } else {
        List() {
          LazyForEach(this.cueSource, (cue: SubtitleCue) => {
            ListItem() {
              this.CueRow(cue)
            }
          }, (cue: SubtitleCue) => cue.id)
        }
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.background)
  }

  @Builder
  CueRow(cue: SubtitleCue) {
    Row() {
      // Time
      Column() {
        Text(Format.clock(cue.startMs))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textSecondary)
        Text(Format.clock(cue.endMs))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textHint)
      }
      .width(60)

      // Content
      Column() {
        if (cue.speaker) {
          Text(cue.speaker)
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.speakerColors[0])
        }
        Text(cue.text)
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (cue.translatedText) {
          Text(cue.translatedText)
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.primary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .margin({ top: 2 })
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: KotoliaTheme.spacingSm })
    }
    .width('100%')
    .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
              top: KotoliaTheme.spacingXs, bottom: KotoliaTheme.spacingXs })
    .alignItems(VerticalAlign.Top)
  }

  private getFilteredCues(): SubtitleCue[] {
    if (this.searchQuery) {
      const query = this.searchQuery.toLowerCase();
      return this.store.subtitleCues.filter(c =>
        c.text.toLowerCase().includes(query) ||
        (c.translatedText && c.translatedText.toLowerCase().includes(query))
      );
    }
    return this.store.subtitleCues;
  }
}
