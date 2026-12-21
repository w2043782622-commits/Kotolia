// PlayerEngine - AVPlayer based media engine for the Kotolia playback screen.
// Uses an XComponent surface so playback rate, seeking and streaming share one
// native pipeline instead of the limited Video component.

import { media } from '@kit.MediaKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';

export interface PlayerCallbacks {
  onDuration: (durationMs: number) => void;
  onPosition: (positionMs: number) => void;
  onPlaying: (playing: boolean) => void;
  onCompleted: () => void;
  onError: (message: string) => void;
}

export class PlayerEngine {
  private player: media.AVPlayer | null = null;
  private callbacks: PlayerCallbacks;
  private surfaceId: string = '';
  private sourceFd: fs.File | null = null;
  private pendingUri: string = '';
  private nextStartMs: number = 0;
  private nextAutoPlay: boolean = true;
  private ready: boolean = false;
  private rate: number = 1;
  private scale: media.VideoScaleType = media.VideoScaleType.VIDEO_SCALE_TYPE_FIT;

  constructor(callbacks: PlayerCallbacks) {
    this.callbacks = callbacks;
  }

  setSurface(surfaceId: string): void {
    this.surfaceId = surfaceId;
    if (this.player !== null && surfaceId !== '') {
      this.player.surfaceId = surfaceId;
    }
    if (surfaceId !== '' && this.pendingUri !== '' && !this.ready) {
      this.startPending();
    }
  }

  load(uri: string, startMs: number, autoPlay: boolean): void {
    this.pendingUri = uri;
    this.nextStartMs = startMs;
    this.nextAutoPlay = autoPlay;
    this.ready = false;
    if (this.surfaceId !== '') {
      this.startPending();
    }
  }

  private startPending(): void {
    this.openSource(this.pendingUri, this.nextStartMs, this.nextAutoPlay)
      .catch((error: BusinessError) => {
        this.callbacks.onError('Playback failed: ' + error.code);
      });
  }

  private async openSource(uri: string, startMs: number, autoPlay: boolean): Promise<void> {
    const player = await this.ensurePlayer();
    this.nextStartMs = startMs;
    this.nextAutoPlay = autoPlay;
    this.closeSource();
    if (uri.startsWith('http://') || uri.startsWith('https://')) {
      player.url = uri;
    } else {
      const path = uri.startsWith('file://') ? uri.substring(7) : uri;
      this.sourceFd = fs.openSync(path, fs.OpenMode.READ_ONLY);
      const size = fs.statSync(path).size;
      const descriptor: media.AVFileDescriptor = {
        fd: this.sourceFd.fd,
        offset: 0,
        length: size
      };
      player.fdSrc = descriptor;
    }
  }

  private async ensurePlayer(): Promise<media.AVPlayer> {
    if (this.player !== null) {
      return this.player;
    }
    const player = await media.createAVPlayer();
    this.player = player;
    player.on('error', (error: BusinessError) => {
      this.callbacks.onError('Playback error: ' + error.code);
    });
    player.on('timeUpdate', (time: number) => {
      this.callbacks.onPosition(Math.round(time));
    });
    player.on('durationUpdate', (duration: number) => {
      this.callbacks.onDuration(Math.round(duration));
    });
    player.on('stateChange', (state: media.AVPlayerState) => {
      this.handleState(state);
    });
    return player;
  }

  private handleState(state: media.AVPlayerState): void {
    const player = this.player;
    if (player === null) {
      return;
    }
    if (state === 'initialized') {
      if (this.surfaceId !== '') {
        player.surfaceId = this.surfaceId;
      }
      player.videoScaleType = this.scale;
      player.prepare().catch((error: BusinessError) => {
        this.callbacks.onError('Prepare failed: ' + error.code);
      });
    } else if (state === 'prepared') {
      this.ready = true;
      if (this.surfaceId !== '') {
        player.surfaceId = this.surfaceId;
      }
      player.setPlaybackRate(this.rate);
      let startMs = this.nextStartMs;
      const durationMs = player.duration;
      if (durationMs > 0 && startMs > durationMs) {
        startMs = 0;
      }
      if (startMs > 0) {
        player.seek(Math.round(startMs));
      }
      if (this.nextAutoPlay) {
        player.play().catch((error: BusinessError) => {
          this.callbacks.onError('Play failed: ' + error.code);
        });
      }
    } else if (state === 'playing') {
      this.callbacks.onPlaying(true);
    } else if (state === 'paused') {
      this.callbacks.onPlaying(false);
    } else if (state === 'completed') {
      this.callbacks.onPlaying(false);
      this.callbacks.onCompleted();
    }
  }

  play(): void {
    const player = this.player;
    if (player === null || !this.ready) {
      return;
    }
    player.play().catch((error: BusinessError) => {
      this.callbacks.onError('Play failed: ' + error.code);
    });
  }

  pause(): void {
    const player = this.player;
    if (player === null || !this.ready) {
      return;
    }
    player.pause().catch((error: BusinessError) => {
      this.callbacks.onError('Pause failed: ' + error.code);
    });
  }

  seek(positionMs: number): void {
    const player = this.player;
    if (player === null || !this.ready) {
      return;
    }
    this.nextStartMs = positionMs;
    player.seek(Math.max(0, Math.round(positionMs)));
  }

  setRate(rate: number): void {
    this.rate = rate;
    const player = this.player;
    if (player === null || !this.ready) {
      return;
    }
    try {
      player.setPlaybackRate(rate);
    } catch (error) {
    }
  }

  setMuted(muted: boolean): void {
    const player = this.player;
    if (player === null) {
      return;
    }
    player.setVolume(muted ? 0 : 1);
  }

  setVolume(volume: number): void {
    const player = this.player;
    if (player === null) {
      return;
    }
    player.setVolume(Math.max(0, Math.min(1, volume)));
  }

  setScale(scale: media.VideoScaleType): void {
    this.scale = scale;
    const player = this.player;
    if (player !== null) {
      player.videoScaleType = scale;
    }
  }

  release(): void {
    const player = this.player;
    this.player = null;
    this.ready = false;
    this.closeSource();
    if (player !== null) {
      player.release().catch(() => {
      });
    }
  }

  private closeSource(): void {
    if (this.sourceFd !== null) {
      try {
        fs.closeSync(this.sourceFd);
      } catch (error) {
      }
      this.sourceFd = null;
    }
  }
}




