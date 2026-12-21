// PlaybackPage - Video player with subtitle overlay and controls
// Matches Android PlaybackScreen.kt + PlayerSurface.kt + SubtitleOverlay.kt

import { LibraryStore } from '../model/LibraryStore';
import { SubtitleCue, VideoItem } from '../model/DataTypes';
import { KotoliaTheme, SubtitleMode, VideoFitMode } from '../common/Theme';
import { Format } from '../common/Format';
import { I18n } from '../common/I18n';
import { PlayerEngine, PlayerCallbacks } from '../playback/PlayerEngine';
import { media } from '@kit.MediaKit';

@ComponentV2
export struct PlaybackPage {
  @Require @Param store: LibraryStore;
  @Local showControls: boolean = true;
  @Local seekBarValue: number = 0;
  @Local isSeeking: boolean = false;
  @Local showSpeedMenu: boolean = false;
  @Local showEpisodes: boolean = false;
  @Local volume: number = 1;
  @Local volumeHint: string = '';
  @Local editingCueId: string = '';
  @Local editingText: string = '';
  @Local editingTranslation: string = '';
  @Local holdBoosting: boolean = false;
  private hideTimer: number = -1;
  private boostTimer: number = -1;

  private scheduleBoost(): void {
    this.cancelBoost();
    this.boostTimer = setTimeout(() => {
      this.store.setPlaybackSpeed(this.store.preferences.longPressSpeed);
      if (this.engine !== null) {
        this.engine.setRate(this.store.preferences.longPressSpeed);
      }
      this.holdBoosting = true;
    }, 400);
  }

  private cancelBoost(): void {
    if (this.boostTimer >= 0) {
      clearTimeout(this.boostTimer);
      this.boostTimer = -1;
    }
    if (this.holdBoosting) {
      this.store.setPlaybackSpeed(this.store.preferences.playbackSpeed);
      if (this.engine !== null) {
        this.engine.setRate(this.store.preferences.playbackSpeed);
      }
      this.holdBoosting = false;
    }
  }

  aboutToAppear(): void {
    this.scheduleHide();
  }

  aboutToDisappear(): void {
    if (this.hideTimer >= 0) clearTimeout(this.hideTimer);
    if (this.boostTimer >= 0) clearTimeout(this.boostTimer);
    if (this.engine !== null) {
      this.engine.release();
      this.engine = null;
    }
  }

  @Monitor('store.currentVideoId')
  onCurrentVideoChanged(): void {
    if (this.engine !== null) {
      this.startPlayback();
    }
  }

  private scheduleHide(): void {
    if (this.hideTimer >= 0) clearTimeout(this.hideTimer);
    this.hideTimer = setTimeout(() => {
      if (this.store.isPlaying) this.showControls = false;
    }, 3000);
  }

  private seekBy(deltaMs: number): void {
    const duration = this.store.playbackDurationMs;
    const target = Math.max(0, Math.min(duration > 0 ? duration : Number.MAX_SAFE_INTEGER,
      this.store.playbackPositionMs + deltaMs));
    this.store.updatePlaybackPosition(target);
    if (this.engine !== null) this.engine.seek(target);
  }

  private togglePlayback(): void {
    if (this.store.isPlaying) {
      if (this.engine !== null) this.engine.pause();
      this.store.setPlaying(false);
    } else {
      if (this.engine !== null) this.engine.play();
      this.store.setPlaying(true);
    }
    this.scheduleHide();
  }
  private cycleFit(): void {
    if (this.store.videoFitMode === VideoFitMode.Fit) {
      this.store.setVideoFitMode(VideoFitMode.Fill);
    } else if (this.store.videoFitMode === VideoFitMode.Fill) {
      this.store.setVideoFitMode(VideoFitMode.Stretch);
    } else {
      this.store.setVideoFitMode(VideoFitMode.Fit);
    }
    if (this.engine !== null) this.engine.setScale(this.videoScaleType());
  }
  private videoSurface: XComponentController = new XComponentController();
  private engine: PlayerEngine | null = null;

  private ensureEngine(): PlayerEngine {
    if (this.engine !== null) {
      return this.engine;
    }
    const callbacks: PlayerCallbacks = {
      onDuration: (durationMs: number) => {
        this.store.updatePlaybackDuration(durationMs);
      },
      onPosition: (positionMs: number) => {
        if (!this.isSeeking) {
          this.seekBarValue = positionMs;
          this.store.updatePlaybackPosition(positionMs);
        }
      },
      onPlaying: (playing: boolean) => {
        this.store.setPlaying(playing);
      },
      onCompleted: () => {
        if (!this.store.autoPlayNext()) {
          this.store.setPlaying(false);
        }
      },
      onError: (message: string) => {
        this.store.showToast(message, 'error');
      }
    };
    this.engine = new PlayerEngine(callbacks);
    return this.engine;
  }

  private startPlayback(): void {
    const video = this.store.currentVideo;
    if (!video) return;
    const engine = this.ensureEngine();
    const surfaceId = this.videoSurface.getXComponentSurfaceId();
    engine.setSurface(surfaceId);
    engine.setScale(this.videoScaleType());
    engine.setRate(this.store.playbackSpeed);
    engine.load(this.store.resolveMediaUri(video.uri),
      this.store.playbackPositionMs, true);
  }

  private videoScaleType(): media.VideoScaleType {
    if (this.store.videoFitMode === VideoFitMode.Fill) {
      return media.VideoScaleType.VIDEO_SCALE_TYPE_FIT_CROP;
    }
    if (this.store.videoFitMode === VideoFitMode.Stretch) {
      return media.VideoScaleType.VIDEO_SCALE_TYPE_SCALED_ASPECT;
    }
    return media.VideoScaleType.VIDEO_SCALE_TYPE_FIT;
  }


  private currentCue(): SubtitleCue {
    return this.store.subtitleCues[this.store.currentCueIndex];
  }

  build() {
    Column() {
      // Video surface area
      Stack() {
        // Video surface
        Column() {
          if (this.store.currentVideo) {
            XComponent({
              id: 'kotolia-video-surface',
              type: XComponentType.SURFACE,
              controller: this.videoSurface
            })
              .width('100%')
              .height('100%')
              .onLoad(() => {
                this.startPlayback();
              })
          }
        }
        .width('100%')
        .height('100%')

        // Touch layer above the native surface, below the control overlays
        Column()
          .width('100%')
          .height('100%')
          .backgroundColor('#00000000')
          .onClick(() => {
            this.showControls = !this.showControls;
            if (this.showControls) this.scheduleHide();
          })
          .onTouch((event: TouchEvent) => {
            if (event.type === TouchType.Down) {
              this.scheduleBoost();
            } else if (event.type === TouchType.Up ||
                       event.type === TouchType.Cancel) {
              this.cancelBoost();
            }
          })
          .gesture(
            GestureGroup(GestureMode.Exclusive,
              TapGesture({ count: 2 }).onAction((event: GestureEvent) => {
                const width = this.getUIContext().px2vp(1280);
                let x = width / 2;
                if (event.fingerList.length > 0) {
                  x = event.fingerList[0].localX;
                }
                if (x < width / 3) {
                  this.seekBy(-10000);
                } else if (x > width * 2 / 3) {
                  this.seekBy(10000);
                } else {
                  this.togglePlayback();
                }
              }),
              PanGesture({ direction: PanDirection.Vertical, distance: 12 })
                .onActionStart(() => {
                  this.volumeHint = `${Math.round(this.volume * 100)}%`;
                })
                .onActionUpdate((event: GestureEvent) => {
                  const next = this.volume - event.offsetY / 600;
                  this.volume = Math.max(0, Math.min(1, next));
                  this.volumeHint = `${Math.round(this.volume * 100)}%`;
                  if (this.engine !== null) this.engine.setVolume(this.volume);
                })
                .onActionEnd(() => {
                  this.volumeHint = '';
                })
            )
          )

        if (this.holdBoosting) {
          Row() {
            Text(`${this.store.preferences.longPressSpeed}x`)
              .fontSize(KotoliaTheme.titleLarge)
              .fontWeight(FontWeight.Bold)
              .fontColor(Color.White)
            Text('>>')
              .fontSize(KotoliaTheme.caption)
              .fontColor(Color.White)
              .margin({ left: 6 })
          }
          .padding({ left: 16, right: 16, top: 8, bottom: 8 })
          .backgroundColor('#99000000')
          .borderRadius(20)
          .hitTestBehavior(HitTestMode.Transparent)
        }

        if (this.store.subtitleMode !== SubtitleMode.Hidden &&
            this.store.currentCueIndex >= 0) {
          this.SubtitleOverlay()
        }

        // Playback controls overlay
        if (this.showControls) {
          this.PlaybackControls()
        }

        if (this.showEpisodes) {
          this.EpisodeDrawer()
        }

        // Caption status indicator
        if (this.store.captionStatus.isGenerating ||
            this.store.captionStatus.isTranslating) {
          this.CaptionStatusBadge()
        }
      }
      .width('100%')
      .layoutWeight(1)

      // Subtitle panel (below video)
      if (this.store.isSubtitlePanelVisible) {
        this.SubtitlePanel()
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#000000')
  }

  @Builder
  SubtitleOverlay() {
    Column() {
      // Get current cue
      if (this.store.currentCueIndex >= 0 &&
          this.store.currentCueIndex < this.store.subtitleCues.length) {

        // Original text
        if (this.store.subtitleMode === SubtitleMode.Bilingual ||
            this.store.subtitleMode === SubtitleMode.Original) {
          Text(this.currentCue().text)
            .fontSize(this.store.subtitleFontSize)
            .fontColor(KotoliaTheme.subtitleText)
            .textAlign(TextAlign.Center)
            .backgroundColor(KotoliaTheme.subtitleBg)
            .borderRadius(4)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .maxLines(2)
        }

        // Translated text
        if ((this.store.subtitleMode === SubtitleMode.Bilingual ||
            this.store.subtitleMode === SubtitleMode.Translation) &&
            this.currentCue().translatedText) {
          Text(this.currentCue().translatedText)
            .fontSize(this.store.subtitleFontSize)
            .fontColor(KotoliaTheme.subtitleText)
            .textAlign(TextAlign.Center)
            .backgroundColor(KotoliaTheme.subtitleBg)
            .borderRadius(4)
            .padding({ left: 8, right: 8, top: 4, bottom: 4 })
            .maxLines(2)
            .margin({ top: 4 })
        }

        // Speaker label
        if (this.currentCue().speaker) {
          Text(this.currentCue().speaker)
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.speakerColors[0])
            .margin({ top: 2 })
        }
      }
    }
    .position({ x: '10%', y: this.store.subtitleBoxPosition === 'top' ? '5%' : '75%' })
    .width('80%')
    .alignItems(HorizontalAlign.Center)
    .hitTestBehavior(HitTestMode.None)
  }

  @Builder
  PlaybackControls() {
    Column() {
      // Top bar: back button, title, fullscreen
      Row() {
        Image($r('sys.media.ohos_ic_public_arrow_left'))
          .width(KotoliaTheme.iconMedium)
          .height(KotoliaTheme.iconMedium)
          .fillColor(Color.White)
          .onClick(() => { this.store.hidePlayback(); })

        Text(this.store.currentVideo?.title || '')
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(Color.White)
          .layoutWeight(1)
          .margin({ left: KotoliaTheme.spacingMd })
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(this.store.currentVideo?.isFavorite ? '\u2605' : '\u2606')
          .fontSize(24)
          .fontColor(this.store.currentVideo?.isFavorite ? '#FFCC00' : Color.White)
          .margin({ right: KotoliaTheme.spacingMd })
          .onClick(() => {
            if (this.store.currentVideo) this.store.toggleFavorite(this.store.currentVideo.id);
          })

        // Fullscreen toggle
        Image(this.store.isFullscreen ?
            $r('sys.media.ohos_ic_public_video_off') :
            $r('sys.media.ohos_ic_public_video'))
          .width(KotoliaTheme.iconMedium)
          .height(KotoliaTheme.iconMedium)
          .fillColor(Color.White)
          .onClick(() => { this.store.toggleFullscreen(); })
      }
      .width('100%')
      .padding({ left: KotoliaTheme.spacingMd, right: KotoliaTheme.spacingMd })
      .alignItems(VerticalAlign.Center)

      // Center play/pause button
      Column() {
        Image(this.store.isPlaying ?
            $r('sys.media.ohos_ic_public_pause') :
            $r('sys.media.ohos_ic_public_play'))
          .width(KotoliaTheme.iconXLarge)
          .height(KotoliaTheme.iconXLarge)
          .fillColor(Color.White)
          .onClick(() => {
            if (this.store.isPlaying) {
              if (this.engine !== null) this.engine.pause();
            } else {
              if (this.engine !== null) this.engine.play();
            }
          })
      }
      .layoutWeight(1)
      .justifyContent(FlexAlign.Center)

      // Bottom controls: seek bar, time, speed, subtitle mode
      Column() {
        if (this.showSpeedMenu) {
          Row() {
            ForEach([0.75, 1, 1.25, 1.5, 2], (speed: number) => {
              Text(`${speed}x`)
                .fontSize(KotoliaTheme.bodySmall)
                .fontColor(this.store.playbackSpeed === speed ? KotoliaTheme.primary : Color.White)
                .backgroundColor(this.store.playbackSpeed === speed ? '#33FFFFFF' : Color.Transparent)
                .borderRadius(12)
                .padding({ left: 10, right: 10, top: 4, bottom: 4 })
                .margin({ right: KotoliaTheme.spacingSm })
                .onClick(() => {
                  this.store.setPlaybackSpeed(speed);
                  this.store.updatePreference('playbackSpeed', speed);
                  if (this.engine !== null) this.engine.setRate(speed);
                  this.showSpeedMenu = false;
                })
            }, (speed: number) => `${speed}`)
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ bottom: KotoliaTheme.spacingSm })
        }

        // Seek bar
        Row() {
          Text(Format.clock(this.isSeeking ? this.seekBarValue : this.store.playbackPositionMs))
            .fontSize(KotoliaTheme.caption)
            .fontColor(Color.White)
            .width(60)

          Slider({
            value: this.isSeeking ? this.seekBarValue :
              this.store.playbackPositionMs,
            min: 0,
            max: this.store.playbackDurationMs || 1,
            step: 1000,
            style: SliderStyle.OutSet
          })
          .layoutWeight(1)
          .trackColor('#666666')
          .selectedColor(KotoliaTheme.primary)
          .blockColor(KotoliaTheme.primary)
          .onChange((value: number, mode: SliderChangeMode) => {
            if (mode === SliderChangeMode.Begin) {
              this.isSeeking = true;
              this.seekBarValue = value;
            } else if (mode === SliderChangeMode.Moving) {
              this.seekBarValue = value;
            } else if (mode === SliderChangeMode.End ||
                       mode === SliderChangeMode.Click) {
              this.isSeeking = false;
              if (this.engine !== null) this.engine.seek(value);
              this.store.updatePlaybackPosition(value);
            }
          })

          Text(Format.clock(this.store.playbackDurationMs))
            .fontSize(KotoliaTheme.caption)
            .fontColor(Color.White)
            .width(60)
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: KotoliaTheme.spacingMd, right: KotoliaTheme.spacingMd })

        // Action buttons row
        Row() {
          // Seek backward 10s
          Image($r('sys.media.ohos_ic_public_play_last'))
            .width(KotoliaTheme.iconMedium)
            .height(KotoliaTheme.iconMedium)
            .fillColor(Color.White)
            .onClick(() => {
              const newPos = Math.max(0, this.store.playbackPositionMs - 10000);
              this.store.updatePlaybackPosition(newPos);
              if (this.engine !== null) this.engine.seek(newPos);
            })

          // Speed
          Text(`${this.store.playbackSpeed}x`)
            .fontSize(KotoliaTheme.caption)
            .fontColor(Color.White)
            .margin({ left: KotoliaTheme.spacingMd })
            .onClick(() => { this.showSpeedMenu = !this.showSpeedMenu; })

          // Subtitle mode
          Text(this.getSubtitleModeLabel())
            .fontSize(KotoliaTheme.caption)
            .fontColor(Color.White)
            .margin({ left: KotoliaTheme.spacingMd })
            .onClick(() => { this.cycleSubtitleMode(); })

          // Generate or translate subtitles
          Text(I18n.text(this.store.currentLanguage, this.store.captionStatus.isGenerating ? 'generating' :
            (this.store.subtitleCues.length === 0 ? 'generate' : 'translate')))
            .fontSize(KotoliaTheme.caption)
            .fontColor(KotoliaTheme.primary)
            .margin({ left: KotoliaTheme.spacingMd })
            .onClick(() => {
              if (!this.store.currentVideoId) return;
              if (this.store.subtitleCues.length === 0) {
                this.store.generateSubtitles(this.store.currentVideoId, 'auto', false);
              } else {
                this.store.translateSubtitles(this.store.currentVideoId,
                  this.store.currentSubtitleVersionId,
                  this.store.preferences.translationTarget, 'bilingual');
              }
            })

          // Subtitle panel toggle
          Image($r('sys.media.ohos_ic_public_text'))
            .width(KotoliaTheme.iconMedium)
            .height(KotoliaTheme.iconMedium)
            .fillColor(Color.White)
            .margin({ left: KotoliaTheme.spacingMd })
            .onClick(() => { this.store.toggleSubtitlePanel(); })

          // Episode drawer
          if (this.store.getEpisodes().length > 1) {
            Text('☰')
              .fontSize(KotoliaTheme.titleMedium)
              .fontColor(Color.White)
              .margin({ left: KotoliaTheme.spacingMd })
              .onClick(() => { this.showEpisodes = !this.showEpisodes; })
          }

          // Video fit mode
          Text(this.store.videoFitMode === VideoFitMode.Fit ? I18n.text(this.store.currentLanguage, 'fit')
            : this.store.videoFitMode === VideoFitMode.Fill ? I18n.text(this.store.currentLanguage, 'fill')
              : I18n.text(this.store.currentLanguage, 'stretch'))
            .fontSize(KotoliaTheme.caption)
            .fontColor(Color.White)
            .margin({ left: KotoliaTheme.spacingMd })
            .onClick(() => { this.cycleFit(); })

          // Mute
          Image(this.store.isMuted ?
              $r('sys.media.ohos_ic_public_sound_off') :
              $r('sys.media.ohos_ic_public_sound'))
            .width(KotoliaTheme.iconMedium)
            .height(KotoliaTheme.iconMedium)
            .fillColor(Color.White)
            .margin({ left: KotoliaTheme.spacingMd })
            .onClick(() => { this.store.toggleMute();
              if (this.engine !== null) this.engine.setMuted(this.store.isMuted); })

          // Seek forward 10s
          Image($r('sys.media.ohos_ic_public_play_next'))
            .width(KotoliaTheme.iconMedium)
            .height(KotoliaTheme.iconMedium)
            .fillColor(Color.White)
            .onClick(() => {
              const newPos = Math.min(this.store.playbackDurationMs,
                this.store.playbackPositionMs + 10000);
              this.store.updatePlaybackPosition(newPos);
              if (this.engine !== null) this.engine.seek(newPos);
            })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceAround)
        .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.overlayBg)
  }

  @Builder
  CaptionStatusBadge() {
    Row() {
      LoadingProgress()
        .width(16)
        .height(16)
        .color(KotoliaTheme.primary)
        .margin({ right: KotoliaTheme.spacingXs })
      Text(this.store.captionStatus.statusText)
        .fontSize(KotoliaTheme.caption)
        .fontColor(Color.White)

      Text(I18n.text(this.store.currentLanguage, 'cancel'))
        .fontSize(KotoliaTheme.caption)
        .fontColor(KotoliaTheme.primary)
        .margin({ left: KotoliaTheme.spacingSm })
        .onClick(() => { this.store.cancelCaptionTask(); })
    }
    .backgroundColor(KotoliaTheme.overlayBg)
    .borderRadius(12)
    .padding({ left: KotoliaTheme.spacingSm, right: KotoliaTheme.spacingSm,
              top: 4, bottom: 4 })
    .position({ x: '5%', y: '5%' })
  }

  @Builder
  EpisodeDrawer() {
    Column() {
      Blank()
      Column() {
        Row() {
          Text(I18n.text(this.store.currentLanguage, 'episodes'))
            .fontSize(KotoliaTheme.titleMedium)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .layoutWeight(1)
          Text(I18n.text(this.store.currentLanguage, 'done'))
            .fontSize(KotoliaTheme.bodyMedium)
            .fontColor(KotoliaTheme.primary)
            .onClick(() => { this.showEpisodes = false; })
        }
        .width('100%')
        .padding(KotoliaTheme.spacingLg)

        List() {
          ForEach(this.store.getEpisodes(), (episode: VideoItem) => {
            ListItem() {
              Row() {
                Text(episode.episodeNumber ?
                  I18n.episode(this.store.currentLanguage, episode.episodeNumber) : '')
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(episode.id === this.store.currentVideoId ?
                    KotoliaTheme.primary : Color.White)
                  .width(64)
                Text(episode.title)
                  .fontSize(KotoliaTheme.bodyMedium)
                  .fontColor(episode.id === this.store.currentVideoId ?
                    KotoliaTheme.primary : Color.White)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)
              }
              .width('100%')
              .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
                top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
              .onClick(() => {
                this.showEpisodes = false;
                if (episode.id !== this.store.currentVideoId) {
                  this.store.startPlayback(episode.id);
                }
              })
            }
          }, (episode: VideoItem) => episode.id)
        }
        .layoutWeight(1)
      }
      .width('100%')
      .height('45%')
      .backgroundColor('#F2000000')
      .borderRadius({ topLeft: 16, topRight: 16 })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  SubtitlePanel() {
    Column() {
      // Panel header
      Row() {
        Text(I18n.text(this.store.currentLanguage, 'subtitles'))
          .fontSize(KotoliaTheme.titleSmall)
          .fontWeight(FontWeight.Medium)
          .fontColor(KotoliaTheme.textPrimary)
          .layoutWeight(1)

        // Search
        TextInput({ placeholder: I18n.text(this.store.currentLanguage, 'searchSubtitles') })
          .width(120)
          .fontSize(KotoliaTheme.bodySmall)
          .onChange((value: string) => {
            this.store.subtitleSearchQuery = value;
          })

        // Export subtitles
        Text(I18n.text(this.store.currentLanguage, 'export'))
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.primary)
          .margin({ right: KotoliaTheme.spacingMd })
          .onClick(() => {
            if (this.store.currentVideoId) {
              this.store.exportSubtitlesToFile(this.store.currentVideoId, 'srt');
            }
          })

        // Close panel
        Image($r('sys.media.ohos_ic_public_close'))
          .width(KotoliaTheme.iconSmall)
          .height(KotoliaTheme.iconSmall)
          .fillColor(KotoliaTheme.textSecondary)
          .onClick(() => { this.store.toggleSubtitlePanel(); })
      }
      .width('100%')
      .padding({ left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
                top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
      .alignItems(VerticalAlign.Center)

      // Subtitle list
      List() {
        ForEach(this.getFilteredCues(), (cue: SubtitleCue, index?: number) => {
          ListItem() {
            this.CueRow(cue, index ?? 0)
          }
        }, (cue: SubtitleCue) => cue.id + (this.editingCueId === cue.id ? ':edit' : '') +
          (cue.translatedText ? ':t' : '') + (cue.isEdited ? ':e' : ''))
      }
      .layoutWeight(1)
      .scrollBar(BarState.Auto)
    }
    .width('100%')
    .height(KotoliaTheme.subtitlePanelHeight)
    .backgroundColor(KotoliaTheme.cardBg)
    .borderRadius({ topLeft: KotoliaTheme.cardRadiusLarge,
                    topRight: KotoliaTheme.cardRadiusLarge })
  }

  @Builder
  CueRow(cue: SubtitleCue, index: number) {
    Row() {
      // Time indicator
      Column() {
        Text(Format.clock(cue.startMs))
          .fontSize(KotoliaTheme.caption)
          .fontColor(index === this.store.currentCueIndex ?
            KotoliaTheme.primary : KotoliaTheme.textSecondary)
      }
      .width(50)

      // Text content
      Column() {
        if (this.editingCueId === cue.id) {
          TextInput({ placeholder: 'Original text', text: this.editingText })
            .fontSize(KotoliaTheme.bodySmall)
            .onChange((value: string) => { this.editingText = value; })
          TextInput({ placeholder: 'Translation', text: this.editingTranslation })
            .fontSize(KotoliaTheme.bodySmall)
            .margin({ top: 4 })
            .onChange((value: string) => { this.editingTranslation = value; })
          Row() {
            Text(I18n.text(this.store.currentLanguage, 'save'))
              .fontSize(KotoliaTheme.caption)
              .fontColor(KotoliaTheme.primary)
              .margin({ right: 16 })
              .onClick(() => {
                this.store.editCue(cue.id, this.editingText, this.editingTranslation,
                  cue.speaker ?? '', cue.startMs, cue.endMs);
                this.editingCueId = '';
              })
            Text(I18n.text(this.store.currentLanguage, 'cancel'))
              .fontSize(KotoliaTheme.caption)
              .fontColor(KotoliaTheme.textSecondary)
              .onClick(() => { this.editingCueId = ''; })
          }
          .margin({ top: 6 })
        } else {
          if (cue.speaker) {
            Text(cue.speaker)
              .fontSize(KotoliaTheme.caption)
              .fontColor(KotoliaTheme.speakerColors[0])
          }
          Text(cue.text)
            .fontSize(KotoliaTheme.bodySmall)
            .fontColor(index === this.store.currentCueIndex ?
              KotoliaTheme.primary : KotoliaTheme.textPrimary)
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          if (cue.translatedText) {
            Text(cue.translatedText)
              .fontSize(KotoliaTheme.bodySmall)
              .fontColor(index === this.store.currentCueIndex ?
                KotoliaTheme.primaryLight : KotoliaTheme.textSecondary)
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .margin({ top: 2 })
          }
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
      .padding({ left: KotoliaTheme.spacingSm })

      Image($r('sys.media.ohos_ic_public_edit'))
        .width(18)
        .height(18)
        .fillColor(KotoliaTheme.textHint)
        .onClick(() => {
          this.editingCueId = cue.id;
          this.editingText = cue.text;
          this.editingTranslation = cue.translatedText ?? '';
        })
    }
    .width('100%')
    .padding({
      left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingXs, bottom: KotoliaTheme.spacingXs
    })
    .alignItems(VerticalAlign.Top)
    .onClick(() => {
      this.store.updatePlaybackPosition(cue.startMs);
      if (this.engine !== null) this.engine.seek(cue.startMs);
    })
  }

  private getSubtitleModeLabel(): string {
    switch (this.store.subtitleMode) {
      case SubtitleMode.Bilingual: return 'Bi';
      case SubtitleMode.Original: return 'Orig';
      case SubtitleMode.Translation: return 'Trans';
      case SubtitleMode.Hidden: return 'Off';
      default: return '';
    }
  }

  private cycleSubtitleMode(): void {
    const modes = [SubtitleMode.Bilingual, SubtitleMode.Original,
                   SubtitleMode.Translation, SubtitleMode.Hidden];
    const currentIndex = modes.indexOf(this.store.subtitleMode);
    const nextIndex = (currentIndex + 1) % modes.length;
    this.store.setSubtitleMode(modes[nextIndex]);
  }

  private getFilteredCues(): SubtitleCue[] {
    if (this.store.subtitleSearchQuery) {
      const query = this.store.subtitleSearchQuery.toLowerCase();
      return this.store.subtitleCues.filter(c =>
        c.text.toLowerCase().includes(query) ||
        (c.translatedText && c.translatedText.toLowerCase().includes(query))
      );
    }
    return this.store.subtitleCues;
  }
}

