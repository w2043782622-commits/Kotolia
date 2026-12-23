// CoreClient - NAPI bridge to C++ core, matching Android CoreClient.kt

import kotolia from 'libkotolia.so';
import { CoreError } from '../model/DataTypes';
import { util } from '@kit.ArkTS';

class CoreException extends Error {
  code: string;
  isUserFacing: boolean;

  constructor(error: CoreError) {
    super(error.message);
    this.code = error.code;
    this.isUserFacing = error.isUserFacing;
  }
}

export class CoreClient {
  private appSupportDir: string = '';
  private static instance: CoreClient | null = null;

  static getInstance(): CoreClient {
    if (!CoreClient.instance) {
      CoreClient.instance = new CoreClient();
    }
    return CoreClient.instance;
  }

  setAppSupportDir(dir: string): void {
    this.appSupportDir = dir;
  }

  getAppSupportDir(): string {
    return this.appSupportDir;
  }

  // Call core with JSON request (no media file)
  call(request: string): string {
    try {
      return kotolia.ktCall(this.appSupportDir, request);
    } catch (e) {
      throw new CoreException(this.toError(e));
    }
  }

  remote(request: string, output?: ArrayBuffer): string {
    try {
      const encoded = new util.TextEncoder().encodeInto(request);
      const buffer = encoded.buffer as ArrayBuffer;
      if (output !== undefined) {
        return kotolia.ktRemote(buffer, output);
      }
      return kotolia.ktRemote(buffer);
    } catch (e) {
      throw new CoreException(this.toError(e));
    }
  }

  callAsync(request: string): Promise<string> {
    return kotolia.ktCallAsync(this.appSupportDir, request);
  }

  // Call core with media file descriptor
  callMedia(request: string, fd: number, offset: number, length: number): string {
    try {
      return kotolia.ktCallMedia(this.appSupportDir, request, fd, offset, length);
    } catch (e) {
      throw new CoreException(this.toError(e));
    }
  }

  // Push streaming data
  streamPush(session: string, bytes: ArrayBuffer, count: number): number {
    try {
      return kotolia.ktStreamPush(session, bytes, count);
    } catch (e) {
      throw new CoreException(this.toError(e));
    }
  }

  // Get audio waveform
  audioWaveform(fd: number, offset: number, length: number, format: number): Float32Array {
    try {
      return kotolia.ktAudioWaveform(fd, offset, length, format);
    } catch (e) {
      throw new CoreException(this.toError(e));
    }
  }

  // Parse core response JSON
  parseResponse(response: string): Record<string, Object> {
    if (!response || response.trim() === '') {
      return {};
    }
    try {
      return JSON.parse(response);
    } catch {
      return { 'error': 'Invalid JSON response from core' };
    }
  }

  // Check if response indicates error
  hasError(response: Record<string, Object>): boolean {
    return response['error'] !== undefined || response['errorCode'] !== undefined;
  }

  // Extract error from response
  getError(response: Record<string, Object>): CoreError | null {
    if (response['errorCode'] !== undefined) {
      return {
        code: String(response['errorCode'] || ''),
        message: String(response['error'] || response['message'] || ''),
        isUserFacing: Boolean(response['userError'] || false)
      };
    }
    if (response['error'] !== undefined) {
      return {
        code: 'unknown',
        message: String(response['error'] || ''),
        isUserFacing: false
      };
    }
    return null;
  }

  // Build request JSON
  buildRequest(op: string, params: Record<string, Object> = {}): string {
    const request: Record<string, Object> = {};
    request['op'] = op;
    const keys: string[] = Object.keys(params);
    for (let i = 0; i < keys.length; i++) {
      const key: string = keys[i];
      request[key] = params[key];
    }
    return JSON.stringify(request);
  }

  // Convert exception to CoreError
  private toError(e: Object): CoreError {
    const msg = String(e);
    return {
      code: 'native_error',
      message: msg,
      isUserFacing: false
    };
  }
}

// Core message mapping (error code to user-facing message)
export class CoreMessages {
  private static messageMap: Record<string, string> = {
    'video_not_found': 'Video not found',
    'cannot_open_video': 'Cannot open video',
    'audio_extract_failed': 'Audio extraction failed',
    'model_not_found': 'Model not found',
    'model_corrupted': 'Model corrupted',
    'inference_failed': 'Inference failed',
    'database_error': 'Database error',
    'disk_full': 'Disk full',
    'already_exists': 'Already exists',
    'invalid_request': 'Invalid request',
    'not_ready': 'Not ready',
    'aborted': 'Aborted',
    'unsupported': 'Unsupported',
    'out_of_memory': 'Out of memory',
    'version_mismatch': 'Version mismatch',
    'checksum_failed': 'Checksum verification failed',
    'download_canceled': 'Download canceled',
    'no_accelerator': 'No hardware accelerator available',
    'stream_ended': 'Stream ended',
    'stream_error': 'Stream error',
    'hls_parse_error': 'HLS parse error',
    'segment_download_error': 'Segment download error',
    'key_fetch_error': 'Encryption key fetch error',
    'merge_error': 'Merge error',
    'range_not_available': 'Range not available',
    'live_not_supported': 'Live stream not supported for download',
    'already_downloading': 'Already downloading',
    'not_downloading': 'Not downloading'
  };

  static getMessage(code: string): string {
    return CoreMessages.messageMap[code] || code;
  }

  static isUserError(code: string): boolean {
    return ['video_not_found', 'cannot_open_video', 'model_not_found',
            'model_corrupted', 'already_exists', 'invalid_request',
            'not_ready', 'aborted', 'unsupported', 'live_not_supported',
            'already_downloading', 'not_downloading'].includes(code);
  }
}