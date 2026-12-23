// PlaybackPage - Video player with subtitle overlay and controls
// Matches Android PlaybackScreen.kt + PlayerSurface.kt + SubtitleOverlay.kt

import { LibraryStore } from '../model/LibraryStore';
import { SubtitleCue, SubtitleVersion, SourceTrack, VideoItem } from '../model/DataTypes';
import { KotoliaTheme, SubtitleMode, VideoFitMode } from '../common/Theme';
import { Format } from '../common/Format';
import { I18n } from '../common/I18n';
import { PlayerEngine, PlayerCallbacks } from '../playback/PlayerEngine';
import { media } from '@kit.MediaKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { window, PiPWindow } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { LazySource } from '../common/LazyData';

const STUDIO_NONE: string = '';
const STUDIO_MENU: string = 'menu';
const STUDIO_VERSIONS: string = 'versions';
const STUDIO_REGENERATE: string = 'regenerate';
const STUDIO_OFFSET: string = 'offset';
const STUDIO_POLICY: string = 'policy';
const STUDIO_TRACKS: string = 'tracks';
const STUDIO_EXPORT: string = 'export';
const STUDIO_CLEAR: string = 'clear';

@ComponentV2
export struct PlaybackPage {
  @Require @Param store: LibraryStore;
  @Local showControls: boolean = true;
  @Local seekBarValue: number = 0;
  @Local isSeeking: boolean = false;
  @Local showSpeedMenu: boolean = false;
  @Local showEpisodes: boolean = false;
  private episodeSource: LazySource<VideoItem> = new LazySource<VideoItem>();
  @Local volume: number = 1;
  @Local volumeHint: string = '';
  @Local screenBrightness: number = 1;
  @Local screenBrightnessHint: string = '';
  @Local panIsBrightness: boolean = false;
  @Local screenLandscape: boolean = false;
  @Local previewFrame: image.PixelMap | undefined = undefined;
  @Local previewTimeMs: number = 0;
  @Local showFramePreview: boolean = false;
  private windowObj: window.Window | null = null;
  private frameGenerator: media.AVImageGenerator | null = null;
  private frameFile: fs.File | null = null;
  private frameUri: string = '';
  private frameSeq: number = 0;
  private lastFrameAt: number = 0;
  @Local editingCueId: string = '';
  @Local editingText: string = '';
  @Local editingTranslation: string = '';
  @Local holdBoosting: boolean = false;
  @Local studioSheet: string = STUDIO_NONE;
  @Local offsetDraft: number = 0;
  private hideTimer: number = -1;
  private boostTimer: number = -1;
  private disposed: boolean = false;
  private pipController: PiPWindow.PiPController | null = null;

  private enterPiP(): void {
    if (!canIUse('SystemCapability.Window.SessionManager')) return;
    if (!PiPWindow.isPiPEnabled()) return;
    if (this.pipController !== null) return;
    const config: PiPWindow.PiPConfiguration = {
      context: getContext(this),
      componentController: this.videoSurface,
      templateType: PiPWindow.PiPTemplateType.VIDEO_PLAY
    };
    PiPWindow.create(config).then((controller: PiPWindow.PiPController) => {
      this.pipController = controller;
      controller.startPiP().catch(() => {
        this.pipController = null;
      });
    }).catch(() => {
    });
  }

  private exitPiP(): void {
    if (this.pipController === null) return;
    const controller = this.pipController;
    this.pipController = null;
    controller.stopPiP().catch(() => {
    });
  }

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
    this.disposed = false;
    this.showControls = true;
    this.ensureWindow();
  }

  private ensureWindow(): void {
    if (this.windowObj !== null) return;
    window.getLastWindow(getContext(this)).then((win: window.Window) => {
      if (this.disposed) {
        return;
      }
      this.windowObj = win;
      this.applyWindowMode();
    }).catch(() => {
    });
  }

  private applyBrightness(value: number): void {
    const next = Math.max(0.01, Math.min(1, value));
    this.screenBrightness = next;
    this.screenBrightnessHint = `${Math.round(next * 100)}%`;
    if (this.windowObj !== null) {
      this.windowObj.setWindowBrightness(next).catch(() => {
      });
    }
  }

  private releaseFrameGenerator(): void {
    if (this.frameGenerator !== null) {
      this.frameGenerator.release().catch(() => {
      });
      this.frameGenerator = null;
    }
    if (this.frameFile !== null) {
      try {
        fs.closeSync(this.frameFile);
      } catch (e) { /* ignore */ }
      this.frameFile = null;
    }
    this.frameUri = '';
  }

  private releasePreviewFrame(): void {
    const frame = this.previewFrame;
    this.previewFrame = undefined;
    if (frame !== undefined) {
      frame.release().catch(() => {
      });
    }
  }

  private requestPreviewFrame(timeMs: number): void {
    this.previewTimeMs = timeMs;
    const now = Date.now();
    if (now - this.lastFrameAt < 140) return;
    this.lastFrameAt = now;
    const video = this.store.currentVideo;
    if (video === null) return;
    const uri = this.store.resolveMediaUri(video.uri);
    if (uri === '' || uri.startsWith('http') || uri.startsWith('data:')) {
      return;
    }
    const seq = ++this.frameSeq;
    const prepare = this.frameGenerator !== null && this.frameUri === uri
      ? Promise.resolve(this.frameGenerator)
      : this.openFrameGenerator(uri);
    prepare.then((gen: media.AVImageGenerator | null) => {
      if (gen === null) return;
      const param: media.PixelMapParams = { width: 320, height: 180 };
      gen.fetchFrameByTime(timeMs * 1000,
        media.AVImageQueryOptions.AV_IMAGE_QUERY_NEXT_SYNC, param)
        .then((pixelMap: image.PixelMap) => {
          if (seq === this.frameSeq) {
            const previous = this.previewFrame;
            this.previewFrame = pixelMap;
            if (previous !== undefined && previous !== pixelMap) {
              previous.release().catch(() => {
              });
            }
          } else {
            pixelMap.release().catch(() => {
            });
          }
        })
        .catch(() => { /* ignore */ });
    }).catch(() => {
      this.releaseFrameGenerator();
    });
  }

  private openFrameGenerator(uri: string): Promise<media.AVImageGenerator | null> {
    return new Promise<media.AVImageGenerator | null>((resolve, reject) => {
      this.releaseFrameGenerator();
      media.createAVImageGenerator().then((gen: media.AVImageGenerator) => {
        if (this.disposed) {
          gen.release().catch(() => {
          });
          reject(new Error('disposed'));
          return;
        }
        try {
          const path = uri.startsWith('file://') ? uri.substring(7) : uri;
          const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
          const size = fs.statSync(path).size;
          gen.fdSrc = { fd: file.fd, offset: 0, length: size };
          this.frameGenerator = gen;
          this.frameFile = file;
          this.frameUri = uri;
          resolve(gen);
        } catch (e) {
          gen.release().catch(() => {
          });
          reject(e);
        }
      }).catch((e: BusinessError) => {
        reject(e);
      });
    });
  }

  private applyWindowMode(): void {
    if (this.windowObj === null) return;
    const full = this.store.isFullscreen;
    this.windowObj.setWindowSystemBarEnable(
      full ? [] : ['status', 'navigation']).catch(() => {
    });
    this.windowObj.setWindowLayoutFullScreen(full).catch(() => {
    });
    if (this.store.rotateLock) {
      this.windowObj.setPreferredOrientation(
        this.screenLandscape ? window.Orientation.LANDSCAPE : window.Orientation.PORTRAIT)
        .catch(() => {
        });
    } else if (!full) {
      this.windowObj.setPreferredOrientation(window.Orientation.UNSPECIFIED)
        .catch(() => {
        });
    }
  }

  private toggleFullscreenMode(): void {
    this.store.toggleFullscreen();
    if (this.store.isFullscreen && !this.store.rotateLock) {
      this.screenLandscape = true;
      if (this.windowObj !== null) {
        this.windowObj.setPreferredOrientation(window.Orientation.LANDSCAPE)
          .catch(() => {
          });
      }
    }
    this.applyWindowMode();
  }

  private rotateScreen(): void {
    if (this.windowObj === null) return;
    this.screenLandscape = !this.screenLandscape;
    this.windowObj.setPreferredOrientation(
      this.screenLandscape ? window.Orientation.LANDSCAPE : window.Orientation.PORTRAIT)
      .catch(() => {
      });
  }

  private toggleRotationLock(): void {
    this.store.rotateLock = !this.store.rotateLock;
    if (this.windowObj === null) return;
    this.windowObj.setPreferredOrientation(this.store.rotateLock
      ? (this.screenLandscape ? window.Orientation.LANDSCAPE : window.Orientation.PORTRAIT)
      : window.Orientation.UNSPECIFIED).catch(() => {
    });
  }

  private resetWindowMode(): void {
    if (this.windowObj === null) return;
    this.windowObj.setPreferredOrientation(window.Orientation.UNSPECIFIED).catch(() => {
    });
    this.windowObj.setWindowSystemBarEnable(['status', 'navigation']).catch(() => {
    });
    this.windowObj.setWindowLayoutFullScreen(false).catch(() => {
    });
  }

  private stopPlaybackSession(): void {
    if (this.hideTimer >= 0) {
      clearTimeout(this.hideTimer);
      this.hideTimer = -1;
    }
    this.exitPiP();
    this.cancelBoost();
    this.resetWindowMode();
    if (this.windowObj !== null) {
      this.windowObj.setWindowBrightness(-1).catch(() => {
      });
    }
    this.screenBrightness = 1;
    this.frameSeq++;
    this.releaseFrameGenerator();
    this.releasePreviewFrame();
    this.store.releasePlaybackSession();
    this.store.savePlaybackPosition();
    const engine = this.engine;
    this.engine = null;
    if (engine !== null) {
      engine.detach();
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    this.stopPlaybackSession();
    if (this.windowObj !== null) {
      this.windowObj.setWindowBrightness(-1).catch(() => {
      });
    }
    this.windowObj = null;
  }

  @Monitor('store.isPlaybackVisible')
  onVisibilityChanged(): void {
    if (this.store.isPlaybackVisible) {
      this.disposed = false;
      this.showControls = true;
      this.ensureWindow();
      this.startPlayback();
    } else {
      this.stopPlaybackSession();
    }
  }

  @Monitor('store.currentVideoId')
  onCurrentVideoChanged(): void {
    this.releaseFrameGenerator();
    this.releasePreviewFrame();
    this.showFramePreview = false;
    if (this.store.isPlaybackVisible && this.store.currentVideo !== null) {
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
        if (!this.store.preferences.autoPlayNext || !this.store.autoPlayNext()) {
          this.store.setPlaying(false);
        }
      },
      onError: (message: string) => {
        this.store.showToast(message, 'error');
      }
    };
    const engine = PlayerEngine.shared();
    engine.setCallbacks(callbacks);
    this.engine = engine;
    return engine;
  }

  private async startPlayback(): Promise<void> {
    const video = this.store.currentVideo;
    if (!video || this.disposed) return;
    await this.store.preparePlaybackUri(video);
    if (this.disposed || this.store.currentVideo !== video) return;
    const engine = this.ensureEngine();
    const surfaceId = this.videoSurface.getXComponentSurfaceId();
    engine.setSurface(surfaceId);
    engine.setScale(this.videoScaleType());
    engine.setRate(this.store.playbackSpeed);
    engine.load(this.store.playbackUri(video),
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
    Stack({ alignContent: Alignment.Bottom }) {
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
                .onActionStart((event: GestureEvent) => {
                  const width = this.getUIContext().px2vp(1280);
                  let x = width / 2;
                  if (event.fingerList.length > 0) {
                    x = event.fingerList[0].localX;
                  }
                  this.panIsBrightness = x < width / 2;
                  if (this.panIsBrightness) {
                    this.screenBrightnessHint = `${Math.round(this.screenBrightness * 100)}%`;
                  } else {
                    this.volumeHint = `${Math.round(this.volume * 100)}%`;
                  }
                })
                .onActionUpdate((event: GestureEvent) => {
                  if (this.panIsBrightness) {
                    this.applyBrightness(this.screenBrightness - event.offsetY / 600);
                  } else {
                    const next = this.volume - event.offsetY / 600;
                    this.volume = Math.max(0, Math.min(1, next));
                    this.volumeHint = `${Math.round(this.volume * 100)}%`;
                    if (this.engine !== null) this.engine.setVolume(this.volume);
                  }
                })
                .onActionEnd(() => {
                  this.volumeHint = '';
                  this.screenBrightnessHint = '';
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

        if (this.volumeHint !== '' || this.screenBrightnessHint !== '') {
          Row() {
            Text(I18n.text(this.store.currentLanguage,
              this.panIsBrightness ? 'brightness' : 'volume'))
              .fontSize(KotoliaTheme.bodyLarge)
              .fontColor(Color.White)
            Text(this.panIsBrightness ? this.screenBrightnessHint : this.volumeHint)
              .fontSize(KotoliaTheme.bodyMedium)
              .fontColor(Color.White)
              .margin({ left: 8 })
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

      if (this.studioSheet !== STUDIO_NONE) {
        this.StudioOverlay()
      }
    }
    .width('100%')
    .height('100%')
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
    Stack({ alignContent: Alignment.End }) {
    Column() {
      // Top bar: back button, title, fullscreen
      Row() {
        Image($r('sys.media.ohos_ic_public_arrow_left'))
          .width(48)
          .height(48)
          .padding(12)
          .fillColor(Color.White)
          .accessibilityText(I18n.text(this.store.currentLanguage, 'back'))
          .accessibilityDescription(I18n.text(this.store.currentLanguage, 'back'))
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
          .width(48)
          .height(48)
          .textAlign(TextAlign.Center)
          .margin({ right: KotoliaTheme.spacingXs })
          .accessibilityText(I18n.text(this.store.currentLanguage,
            this.store.currentVideo?.isFavorite ? 'removeFromFavorites' : 'addToFavorites'))
          .onClick(() => {
            if (this.store.currentVideo) this.store.toggleFavorite(this.store.currentVideo.id);
          })

        if (this.store.isFullscreen) {
          Text(I18n.text(this.store.currentLanguage, 'rotate'))
            .fontSize(KotoliaTheme.caption)
            .fontColor(Color.White)
            .margin({ right: KotoliaTheme.spacingMd })
            .onClick(() => { this.rotateScreen(); })

          Text(I18n.text(this.store.currentLanguage,
            this.store.rotateLock ? 'unlock' : 'lock'))
            .fontSize(KotoliaTheme.caption)
            .fontColor(this.store.rotateLock ? '#FFCC00' : Color.White)
            .margin({ right: KotoliaTheme.spacingMd })
            .onClick(() => { this.toggleRotationLock(); })
        }

        // Fullscreen toggle
        Image(this.store.isFullscreen ?
            $r('sys.media.ohos_ic_public_video_off') :
            $r('sys.media.ohos_ic_public_video'))
          .width(48)
          .height(48)
          .padding(12)
          .fillColor(Color.White)
          .accessibilityText(I18n.text(this.store.currentLanguage, 'fullscreen'))
          .accessibilityDescription(I18n.text(this.store.currentLanguage, 'fullscreen'))
          .onClick(() => { this.toggleFullscreenMode(); })
      }
      .width('100%')
      .padding({ left: KotoliaTheme.spacingMd, right: KotoliaTheme.spacingMd })
      .alignItems(VerticalAlign.Center)

      // Center transport: rewind 15s / play-pause / forward 15s
      Row({ space: KotoliaTheme.spacingXl }) {
        Stack() {
          Image($r('sys.media.ohos_ic_public_play_last'))
            .width(28)
            .height(28)
            .fillColor(Color.White)
            .margin({ bottom: 12 })
          Text('15')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .margin({ top: 26 })
        }
        .width(64)
        .height(64)
        .borderRadius(32)
        .backgroundColor('#4D000000')
        .accessibilityText(I18n.text(this.store.currentLanguage, 'rewind15'))
        .accessibilityDescription(I18n.text(this.store.currentLanguage, 'rewind15'))
        .onClick(() => { this.seekBy(-15000); })

        Stack() {
          Image(this.store.isPlaying ?
              $r('sys.media.ohos_ic_public_pause') :
              $r('sys.media.ohos_ic_public_play'))
            .width(36)
            .height(36)
            .fillColor(KotoliaTheme.textPrimary)
        }
        .width(80)
        .height(80)
        .borderRadius(40)
        .backgroundColor('#E6FFFFFF')
        .accessibilityText(I18n.text(this.store.currentLanguage,
          this.store.isPlaying ? 'pause' : 'play'))
        .accessibilityDescription(I18n.text(this.store.currentLanguage,
          this.store.isPlaying ? 'pause' : 'play'))
        .onClick(() => { this.togglePlayback(); })

        Stack() {
          Image($r('sys.media.ohos_ic_public_play_next'))
            .width(28)
            .height(28)
            .fillColor(Color.White)
            .margin({ bottom: 12 })
          Text('15')
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(Color.White)
            .margin({ top: 26 })
        }
        .width(64)
        .height(64)
        .borderRadius(32)
        .backgroundColor('#4D000000')
        .accessibilityText(I18n.text(this.store.currentLanguage, 'forward15'))
        .accessibilityDescription(I18n.text(this.store.currentLanguage, 'forward15'))
        .onClick(() => { this.seekBy(15000); })
      }
      .layoutWeight(1)
      .width('100%')
      .justifyContent(FlexAlign.Center)
      .alignItems(VerticalAlign.Center)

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

        // Frame preview while dragging
        if (this.showFramePreview) {
          Column() {
            if (this.previewFrame !== undefined) {
              Image(this.previewFrame)
                .width(160)
                .height(90)
                .objectFit(ImageFit.Contain)
                .borderRadius(8)
                .backgroundColor('#000000')
            } else {
              Row()
                .width(160)
                .height(90)
                .borderRadius(8)
                .backgroundColor('#33000000')
            }
            Text(Format.clock(this.previewTimeMs))
              .fontSize(KotoliaTheme.caption)
              .fontColor(Color.White)
              .margin({ top: 4 })
          }
          .padding({ bottom: KotoliaTheme.spacingSm })
          .hitTestBehavior(HitTestMode.None)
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
              this.showFramePreview = true;
              this.requestPreviewFrame(value);
            } else if (mode === SliderChangeMode.Moving) {
              this.seekBarValue = value;
              this.showFramePreview = true;
              this.requestPreviewFrame(value);
            } else if (mode === SliderChangeMode.End ||
                       mode === SliderChangeMode.Click) {
              this.isSeeking = false;
              this.showFramePreview = false;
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
          // Speed
          Text(`${this.store.playbackSpeed}x`)
            .fontSize(KotoliaTheme.caption)
            .fontColor(Color.White)
            .width(48)
            .height(48)
            .textAlign(TextAlign.Center)
            .accessibilityText(`${this.store.playbackSpeed}x`)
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

          // Episode drawer
          if (this.store.getEpisodes().length > 1) {
            Text('☰')
              .fontSize(KotoliaTheme.titleMedium)
              .fontColor(Color.White)
              .width(48)
              .height(48)
              .textAlign(TextAlign.Center)
              .accessibilityText(I18n.text(this.store.currentLanguage, 'episodes'))
              .onClick(() => { this.showEpisodes = !this.showEpisodes;
              this.episodeSource.setItems(this.store.getEpisodes()); })
          }

          // Mute
          Image(this.store.isMuted ?
              $r('sys.media.ohos_ic_public_sound_off') :
              $r('sys.media.ohos_ic_public_sound'))
            .width(KotoliaTheme.iconMedium)
            .height(KotoliaTheme.iconMedium)
            .fillColor(Color.White)
            .margin({ left: KotoliaTheme.spacingMd })
            .accessibilityText(I18n.text(this.store.currentLanguage, 'volume'))
            .accessibilityDescription(I18n.text(this.store.currentLanguage, 'volume'))
            .onClick(() => { this.store.toggleMute();
              if (this.engine !== null) this.engine.setMuted(this.store.isMuted); })
        }
        .width('100%')
        .justifyContent(FlexAlign.SpaceAround)
        .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
      }
      .width('100%')
    }
    .width('100%')
    .height('100%')

      this.ToolColumn()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(KotoliaTheme.overlayBg)
  }

  private fitLabel(): string {
    if (this.store.videoFitMode === VideoFitMode.Fit) {
      return I18n.text(this.store.currentLanguage, 'fit');
    }
    if (this.store.videoFitMode === VideoFitMode.Fill) {
      return I18n.text(this.store.currentLanguage, 'fill');
    }
    return I18n.text(this.store.currentLanguage, 'stretch');
  }

  // Right-side vertical tool column (subtitles / fit / picture-in-picture)
  @Builder
  ToolColumn() {
    Column({ space: KotoliaTheme.spacingXl }) {
      Stack() {
        Text('CC')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(Color.White)
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .backgroundColor('#4D000000')
      .accessibilityText(I18n.text(this.store.currentLanguage, 'subtitles'))
      .accessibilityDescription(I18n.text(this.store.currentLanguage, 'subtitles'))
      .onClick(() => { this.store.toggleSubtitlePanel(); })

      Stack() {
        Text(this.fitLabel())
          .fontSize(13)
          .fontColor(Color.White)
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .backgroundColor('#4D000000')
      .accessibilityText(I18n.text(this.store.currentLanguage, 'videoFitMode'))
      .accessibilityDescription(this.fitLabel())
      .onClick(() => { this.cycleFit(); })

      Stack() {
        Text('⧉')
          .fontSize(20)
          .fontColor(Color.White)
      }
      .width(48)
      .height(48)
      .borderRadius(24)
      .backgroundColor('#4D000000')
      .accessibilityText(I18n.text(this.store.currentLanguage, 'pictureInPicture'))
      .accessibilityDescription(I18n.text(this.store.currentLanguage, 'pictureInPicture'))
      .onClick(() => { this.enterPiP(); })
    }
    .padding({ right: KotoliaTheme.spacingSm })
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
          LazyForEach(this.episodeSource, (episode: VideoItem) => {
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

        // Studio actions
        Text('⋯')
          .fontSize(20)
          .fontColor(KotoliaTheme.textSecondary)
          .margin({ right: KotoliaTheme.spacingMd })
          .onClick(() => { this.openStudio(); })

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

  // ===== Subtitle studio =====

  private openStudio(): void {
    if (this.store.currentVideoId === '') return;
    this.studioSheet = STUDIO_MENU;
  }

  private closeStudio(): void {
    this.studioSheet = STUDIO_NONE;
  }

  private openVersions(): void {
    this.studioSheet = STUDIO_VERSIONS;
  }

  private openOffset(): void {
    this.offsetDraft = this.store.subtitleOffsetMs;
    this.studioSheet = STUDIO_OFFSET;
  }

  private openTracks(): void {
    this.store.loadSourceTracks(this.store.currentVideoId);
    this.studioSheet = STUDIO_TRACKS;
  }

  private currentPolicy(): string {
    const video = this.store.currentVideo;
    return video ? (video.captionPolicy ?? 'inherit') : 'inherit';
  }

  private importSrtFile(): void {
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['SRT subtitle|.srt'];
    const viewPicker = new picker.DocumentViewPicker();
    viewPicker.select(options).then((uris: string[]) => {
      if (uris.length === 0) return;
      try {
        const file = fs.openSync(uris[0], fs.OpenMode.READ_ONLY);
        let content = '';
        try {
          const stat = fs.statSync(file.fd);
          const buffer = new ArrayBuffer(stat.size);
          fs.readSync(file.fd, buffer);
          const decoder = util.TextDecoder.create('utf-8');
          content = decoder.decodeToString(new Uint8Array(buffer));
        } finally {
          fs.closeSync(file);
        }
        if (this.store.currentVideoId !== '') {
          this.store.importSubtitleText(this.store.currentVideoId, content);
        }
      } catch (e) {
        this.store.showToast('Unable to read subtitle file', 'error');
      }
    }).catch(() => {
      this.store.showToast('Import cancelled', 'info');
    });
  }

  @Builder
  StudioOverlay() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor('#66000000')
        .onClick(() => { this.closeStudio(); })

      Column() {
        this.StudioBody()
      }
      .width('100%')
      .alignItems(HorizontalAlign.Start)
      .backgroundColor(KotoliaTheme.cardBg)
      .borderRadius({ topLeft: 21, topRight: 21 })
      .padding({
        left: KotoliaTheme.spacingLg, right: KotoliaTheme.spacingLg,
        top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingXl
      })
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  StudioBody() {
    if (this.studioSheet === STUDIO_MENU) {
      this.StudioMenuSheet()
    } else if (this.studioSheet === STUDIO_VERSIONS) {
      this.VersionSheet()
    } else if (this.studioSheet === STUDIO_REGENERATE) {
      this.RegenerateSheet()
    } else if (this.studioSheet === STUDIO_OFFSET) {
      this.OffsetSheet()
    } else if (this.studioSheet === STUDIO_POLICY) {
      this.PolicySheet()
    } else if (this.studioSheet === STUDIO_TRACKS) {
      this.TracksSheet()
    } else if (this.studioSheet === STUDIO_EXPORT) {
      this.ExportSheet()
    } else if (this.studioSheet === STUDIO_CLEAR) {
      this.ClearTranslationSheet()
    }
  }

  @Builder
  StudioTitle(label: string) {
    Text(label)
      .fontSize(KotoliaTheme.titleSmall)
      .fontWeight(FontWeight.Medium)
      .fontColor(KotoliaTheme.textPrimary)
      .width('100%')
      .padding({ top: KotoliaTheme.spacingSm, bottom: KotoliaTheme.spacingSm })
  }

  @Builder
  StudioRow(label: string, action: string, danger: boolean, selected: boolean) {
    Row() {
      Text(label)
        .fontSize(KotoliaTheme.bodyLarge)
        .fontColor(danger ? KotoliaTheme.error : KotoliaTheme.textPrimary)
        .layoutWeight(1)
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (selected) {
        Text('✓')
          .fontSize(KotoliaTheme.bodyLarge)
          .fontColor(KotoliaTheme.primary)
      }
    }
    .width('100%')
    .padding({ top: 13, bottom: 13 })
    .alignItems(VerticalAlign.Center)
    .onClick(() => { this.runStudioRow(action); })
  }

  @Builder
  StudioMenuSheet() {
    Column() {
      this.StudioTitle(I18n.text(this.store.currentLanguage, 'subtitles'))
      if (this.store.subtitleVersions.length > 0 ||
          this.store.subtitleTranslations.length > 0) {
        this.StudioRow(I18n.text(this.store.currentLanguage, 'switchVersion'),
          'versions', false, false)
      }
      if (this.store.subtitleCues.length > 0) {
        this.StudioRow(I18n.text(this.store.currentLanguage, 'adjustTiming'),
          'offset', false, false)
      }
      if (this.store.currentVideoId !== '') {
        this.StudioRow(I18n.text(this.store.currentLanguage, 'regenerate'),
          'regenerate', false, false)
      }
      if (this.store.subtitleCues.length > 0) {
        this.StudioRow(I18n.text(this.store.currentLanguage, 'translate'),
          'translateAll', false, false)
      }
      if (this.store.currentTranslationId !== '') {
        this.StudioRow(I18n.text(this.store.currentLanguage, 'clearTranslation'),
          'clearTranslation', true, false)
      }
      this.StudioRow(I18n.text(this.store.currentLanguage, 'export'),
        'export', false, false)
      this.StudioRow(I18n.text(this.store.currentLanguage, 'importSrt'),
        'importSrt', false, false)
      this.StudioRow(I18n.text(this.store.currentLanguage, 'sourceTracks'),
        'tracks', false, false)
      this.StudioRow(I18n.text(this.store.currentLanguage, 'filmSettings'),
        'policy', false, false)
      if (this.store.captionStatus.isGenerating ||
          this.store.captionStatus.isTranslating) {
        this.StudioRow(I18n.text(this.store.currentLanguage, 'cancel'),
          'cancelTask', true, false)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  VersionSheet() {
    Column() {
      this.StudioTitle(I18n.text(this.store.currentLanguage, 'switchVersion'))
      List() {
        ForEach(this.store.subtitleVersions, (version: SubtitleVersion, index?: number) => {
          ListItem() {
            this.StudioRow(I18n.text(this.store.currentLanguage, 'original') + ' · ' +
              (version.name !== '' ? version.name : I18n.text(this.store.currentLanguage, 'version')) +
              ' · ' + ((index ?? 0) + 1),
              'run:' + version.id,
              false, version.id === this.store.currentSubtitleVersionId)
          }
        }, (version: SubtitleVersion) => 'run-' + version.id)
        ForEach(this.store.subtitleTranslations, (version: SubtitleVersion, index?: number) => {
          ListItem() {
            this.StudioRow(I18n.text(this.store.currentLanguage, 'translation') + ' · ' +
              (version.language !== '' ? version.language : version.name) +
              ' · ' + ((index ?? 0) + 1),
              'tr:' + version.id,
              false, version.id === this.store.currentTranslationId)
          }
        }, (version: SubtitleVersion) => 'tr-' + version.id)
      }
      .width('100%')
      .height(300)
      .scrollBar(BarState.Auto)

      if (this.store.currentSubtitleVersionId !== '') {
        this.StudioRow(I18n.text(this.store.currentLanguage, 'deleteCurrentVersion'),
          'deleteRun', true, false)
      }
      if (this.store.currentTranslationId !== '') {
        this.StudioRow(I18n.text(this.store.currentLanguage, 'deleteCurrentTranslation'),
          'deleteTranslation', true, false)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  RegenerateSheet() {
    Column() {
      this.StudioTitle(I18n.text(this.store.currentLanguage, 'regenerate'))
      Text(I18n.text(this.store.currentLanguage, 'regenerateDetail'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textSecondary)
        .margin({ bottom: KotoliaTheme.spacingSm })
      this.StudioRow(I18n.text(this.store.currentLanguage, 'regenerate'),
        'confirmRegenerate', true, false)
      this.StudioRow(I18n.text(this.store.currentLanguage, 'cancel'),
        'close', false, false)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  OffsetSheet() {
    Column() {
      this.StudioTitle(I18n.text(this.store.currentLanguage, 'adjustTiming'))
      Text(I18n.text(this.store.currentLanguage, 'timeOffset') + ': ' +
        (this.offsetDraft > 0 ? '+' : '') + this.offsetDraft + ' ms')
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textPrimary)
        .margin({ bottom: KotoliaTheme.spacingSm })
      Row() {
        Text(I18n.text(this.store.currentLanguage, 'earlier'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.primary)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .padding({ top: 10, bottom: 10 })
          .onClick(() => { this.offsetDraft = this.offsetDraft - 100; })
        Text(I18n.text(this.store.currentLanguage, 'later'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.primary)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .padding({ top: 10, bottom: 10 })
          .onClick(() => { this.offsetDraft = this.offsetDraft + 100; })
        Text(I18n.text(this.store.currentLanguage, 'reset'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textSecondary)
          .layoutWeight(1)
          .textAlign(TextAlign.Center)
          .padding({ top: 10, bottom: 10 })
          .onClick(() => { this.offsetDraft = 0; })
      }
      .width('100%')
      this.StudioRow(I18n.text(this.store.currentLanguage, 'apply'),
        'applyOffset', false, false)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  PolicySheet() {
    Column() {
      this.StudioTitle(I18n.text(this.store.currentLanguage, 'filmSettings'))
      Text(I18n.text(this.store.currentLanguage, 'autoGenerateSubs'))
        .fontSize(KotoliaTheme.bodySmall)
        .fontColor(KotoliaTheme.textSecondary)
        .margin({ bottom: KotoliaTheme.spacingXs })
      this.StudioRow(I18n.text(this.store.currentLanguage, 'inherit'),
        'policy:inherit', false, this.currentPolicy() === 'inherit')
      this.StudioRow(I18n.text(this.store.currentLanguage, 'on'),
        'policy:on', false, this.currentPolicy() === 'on')
      this.StudioRow(I18n.text(this.store.currentLanguage, 'off'),
        'policy:off', false, this.currentPolicy() === 'off')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  TracksSheet() {
    Column() {
      this.StudioTitle(I18n.text(this.store.currentLanguage, 'sourceTracks'))
      if (this.store.sourceTracks.length === 0) {
        Text(I18n.text(this.store.currentLanguage, 'noSourceTracks'))
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textSecondary)
          .margin({ bottom: KotoliaTheme.spacingMd })
      } else {
        List() {
          ForEach(this.store.sourceTracks, (track: SourceTrack, index?: number) => {
            ListItem() {
              this.StudioRow((track.type === 'image' ?
                I18n.text(this.store.currentLanguage, 'bitmapTrack') :
                I18n.text(this.store.currentLanguage, 'videoTrack')) +
                (track.language !== '' ? ' · ' + track.language : '') +
                ' · ' + ((index ?? 0) + 1),
                'track:' + track.id, false, false)
            }
          }, (track: SourceTrack) => 'track-' + track.id)
        }
        .width('100%')
        .height(260)
        .scrollBar(BarState.Auto)
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  ExportSheet() {
    Column() {
      this.StudioTitle(I18n.text(this.store.currentLanguage, 'export'))
      this.StudioRow('SRT', 'exportSrt', false, false)
      this.StudioRow('ASS', 'exportAss', false, false)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  ClearTranslationSheet() {
    Column() {
      this.StudioTitle(I18n.text(this.store.currentLanguage, 'clearTranslation'))
      Text(I18n.text(this.store.currentLanguage, 'clearTranslationDetail'))
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textSecondary)
        .margin({ bottom: KotoliaTheme.spacingSm })
      this.StudioRow(I18n.text(this.store.currentLanguage, 'remove'),
        'confirmClearTranslation', true, false)
      this.StudioRow(I18n.text(this.store.currentLanguage, 'cancel'),
        'close', false, false)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private runStudioRow(action: string): void {
    if (action === 'close') {
      this.closeStudio();
      return;
    }
    if (action === 'versions') { this.openVersions(); return; }
    if (action === 'offset') { this.openOffset(); return; }
    if (action === 'tracks') { this.openTracks(); return; }
    if (action === 'policy') { this.studioSheet = STUDIO_POLICY; return; }
    if (action === 'export') { this.studioSheet = STUDIO_EXPORT; return; }
    if (action === 'regenerate') { this.studioSheet = STUDIO_REGENERATE; return; }
    if (action === 'clearTranslation') { this.studioSheet = STUDIO_CLEAR; return; }
    if (action === 'importSrt') {
      this.closeStudio();
      this.importSrtFile();
      return;
    }
    if (action === 'cancelTask') {
      this.store.cancelCaptionTask();
      this.closeStudio();
      return;
    }
    if (action === 'translateAll') {
      this.store.translateSubtitles(this.store.currentVideoId,
        this.store.currentSubtitleVersionId,
        this.store.preferences.translationTarget, 'bilingual');
      this.closeStudio();
      return;
    }
    if (action === 'confirmRegenerate') {
      const id = this.store.currentVideoId;
      this.closeStudio();
      this.store.regenerateSubtitles(id);
      return;
    }
    if (action === 'applyOffset') {
      this.store.applySubtitleOffset(this.offsetDraft);
      this.closeStudio();
      return;
    }
    if (action === 'exportSrt' || action === 'exportAss') {
      const format = action === 'exportSrt' ? 'srt' : 'ass';
      this.closeStudio();
      this.store.exportSubtitlesToFile(this.store.currentVideoId, format);
      return;
    }
    if (action === 'deleteRun') {
      this.store.deleteSubtitleRun();
      this.closeStudio();
      return;
    }
    if (action === 'deleteTranslation') {
      this.store.deleteSubtitleTranslation();
      this.closeStudio();
      return;
    }
    if (action === 'confirmClearTranslation') {
      this.store.clearSubtitleTranslation();
      this.closeStudio();
      return;
    }
    if (action.indexOf('policy:') === 0) {
      this.store.setCaptionPolicy(this.store.currentVideoId, action.substring(7));
      this.closeStudio();
      return;
    }
    if (action.indexOf('run:') === 0) {
      this.store.selectSubtitleVersion(this.store.currentVideoId, action.substring(4));
      this.closeStudio();
      return;
    }
    if (action.indexOf('tr:') === 0) {
      this.store.selectSubtitleTranslation(this.store.currentVideoId, action.substring(3));
      this.closeStudio();
      return;
    }
    if (action.indexOf('track:') === 0) {
      const trackId = action.substring(6);
      const found = this.store.sourceTracks.filter((track: SourceTrack) => track.id === trackId);
      if (found.length > 0) this.store.chooseSourceTrack(found[0]);
      this.closeStudio();
      return;
    }
    this.closeStudio();
  }
}



