// PlaybackSettingsPage - Playback gesture and behavior settings

import { LibraryStore } from '../model/LibraryStore';
import { I18n } from '../common/I18n';
import { KotoliaTheme, ScreenOrientation, VideoFitMode } from '../common/Theme';
import { PageHeader, GroupCard, SwitchRow } from '../common/Components';

@ComponentV2
export struct PlaybackSettingsPage {
  @Require @Param store: LibraryStore;

  build() {
    Column() {
      PageHeader({ title: I18n.text(this.store.currentLanguage, 'playback'), showBack: true,
        onBack: () => { this.store.hideSettings(); } })

      Scroll() {
        Column() {
          // Gestures
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'gestures') }) {
            Column() {
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'doubleTapToSeek'),
                description: I18n.text(this.store.currentLanguage, 'doubleTapSeekDesc'),
                isOn: this.store.preferences.doubleTapSeek,
                onToggle: (v: boolean) => this.store.updatePreference('doubleTapSeek', v)
              })
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'swipeToSeek'),
                description: I18n.text(this.store.currentLanguage, 'swipeSeekDesc'),
                isOn: this.store.preferences.swipeSeek,
                onToggle: (v: boolean) => this.store.updatePreference('swipeSeek', v)
              })
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'longPressFF'),
                description: I18n.text(this.store.currentLanguage, 'longPressFFDesc'),
                isOn: this.store.preferences.longPressSpeed > 1,
                onToggle: (v: boolean) => this.store.updatePreference('longPressSpeed',
                  v ? 2.0 : 1.0)
              })
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'autoPlayNext'),
                description: I18n.text(this.store.currentLanguage, 'autoPlayNextDesc'),
                isOn: this.store.preferences.autoPlayNext,
                onToggle: (v: boolean) => this.store.updatePreference('autoPlayNext', v)
              })
            }
          }

          // Display
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'display') }) {
            Column() {
              SwitchRow({
                label: I18n.text(this.store.currentLanguage, 'autoRotateFullscreen'),
                description: I18n.text(this.store.currentLanguage, 'autoRotateDesc'),
                isOn: this.store.preferences.autoRotateFullscreen,
                onToggle: (v: boolean) => this.store.updatePreference('autoRotateFullscreen', v)
              })

              // Screen orientation
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'screenOrientation'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Select([
                  { value: I18n.text(this.store.currentLanguage, 'orientAuto') },
                  { value: I18n.text(this.store.currentLanguage, 'orientPortrait') },
                  { value: I18n.text(this.store.currentLanguage, 'orientLandscape') }
                ])
                  .fontColor(KotoliaTheme.textPrimary)
                  .selected(this.store.preferences.screenOrientation === ScreenOrientation.Auto ? 0 :
                    this.store.preferences.screenOrientation === ScreenOrientation.Portrait ? 1 : 2)
                  .value(I18n.text(this.store.currentLanguage,
                    this.store.preferences.screenOrientation === 'auto' ? 'orientAuto' :
                      this.store.preferences.screenOrientation === 'portrait' ? 'orientPortrait' : 'orientLandscape'))
                  .onSelect((index: number) => {
                    const orientations = [ScreenOrientation.Auto,
                      ScreenOrientation.Portrait, ScreenOrientation.Landscape];
                    this.store.updatePreference('screenOrientation', orientations[index]);
                  })
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })

              // Video fit mode
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'videoFitMode'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Select([
                  { value: I18n.text(this.store.currentLanguage, 'fit') },
                  { value: I18n.text(this.store.currentLanguage, 'fill') },
                  { value: I18n.text(this.store.currentLanguage, 'stretch') },
                  { value: I18n.text(this.store.currentLanguage, 'widescreen') },
                  { value: I18n.text(this.store.currentLanguage, 'standard') }
                ])
                  .fontColor(KotoliaTheme.textPrimary)
                  .selected(this.getFitModeIndex())
                  .value(I18n.text(this.store.currentLanguage,
                    this.store.preferences.videoFitMode === 'fit' ? 'fit' :
                      this.store.preferences.videoFitMode === 'fill' ? 'fill' :
                        this.store.preferences.videoFitMode === 'stretch' ? 'stretch' :
                          this.store.preferences.videoFitMode === 'widescreen' ? 'widescreen' : 'standard'))
                  .onSelect((index: number) => {
                    const modes = [VideoFitMode.Fit, VideoFitMode.Fill,
                      VideoFitMode.Stretch, VideoFitMode.Widescreen, VideoFitMode.Standard];
                    this.store.updatePreference('videoFitMode', modes[index]);
                  })
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
            }
          }

          // Speed
          GroupCard({ title: I18n.text(this.store.currentLanguage, 'playbackSpeed') }) {
            Column() {
              Row() {
                Text(I18n.text(this.store.currentLanguage, 'defaultSpeed'))
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.textPrimary)
                  .layoutWeight(1)
                Text(`${this.store.preferences.playbackSpeed}x`)
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(KotoliaTheme.primary)
              }
              .width('100%')
              .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              Slider({
                value: this.store.preferences.playbackSpeed,
                min: 0.5,
                max: 2.0,
                step: 0.25,
                style: SliderStyle.InSet
              })
                .width('100%')
                .onChange((value: number) => {
                  this.store.updatePreference('playbackSpeed', Math.round(value * 4) / 4);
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

  private getFitModeIndex(): number {
    const modes = [VideoFitMode.Fit, VideoFitMode.Fill, VideoFitMode.Stretch,
      VideoFitMode.Widescreen, VideoFitMode.Standard];
    return modes.indexOf(this.store.preferences.videoFitMode as VideoFitMode);
  }
}