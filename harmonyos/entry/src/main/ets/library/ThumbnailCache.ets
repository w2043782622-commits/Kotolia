// ThumbnailCache - lazily extracts the first video frame with AVImageGenerator
// so library cards can show real poster images instead of a placeholder icon.

import { media } from '@kit.MediaKit';
import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';

export class ThumbnailCache {
  private static frames: Map<string, image.PixelMap> = new Map();
  private static pending: Map<string, Promise<image.PixelMap | null>> = new Map();

  static peek(uri: string): image.PixelMap | undefined {
    return ThumbnailCache.frames.get(uri);
  }

  static loadFile(path: string): Promise<image.PixelMap | null> {
    const key = path.startsWith('file://') ? path : 'file://' + path;
    const cached = ThumbnailCache.frames.get(key);
    if (cached) {
      return Promise.resolve(cached);
    }
    return ThumbnailCache.generate(key).then((frame: image.PixelMap | null) => {
      if (frame) ThumbnailCache.frames.set(key, frame);
      return frame;
    }).catch(() => null);
  }

  static load(uri: string): Promise<image.PixelMap | null> {
    const cached = ThumbnailCache.frames.get(uri);
    if (cached) {
      return Promise.resolve(cached);
    }
    const running = ThumbnailCache.pending.get(uri);
    if (running) {
      return running;
    }
    const task = ThumbnailCache.generate(uri).then((frame: image.PixelMap | null) => {
      if (frame) {
        if (ThumbnailCache.frames.size > 60) {
          ThumbnailCache.frames.clear();
        }
        ThumbnailCache.frames.set(uri, frame);
      }
      ThumbnailCache.pending.delete(uri);
      return frame;
    }).catch(() => {
      ThumbnailCache.pending.delete(uri);
      return null;
    });
    ThumbnailCache.pending.set(uri, task);
    return task;
  }

  private static async generate(uri: string): Promise<image.PixelMap | null> {
    if (uri.startsWith('http://') || uri.startsWith('https://')) {
      return null;
    }
    const path = uri.startsWith('file://') ? uri.substring(7) : uri;
    const file = fs.openSync(path, fs.OpenMode.READ_ONLY);
    try {
      const size = fs.statSync(path).size;
      const descriptor: media.AVFileDescriptor = { fd: file.fd, offset: 0, length: size };
      const generator = await media.createAVImageGenerator();
      try {
        generator.fdSrc = descriptor;
        const params: media.PixelMapParams = { width: 320, height: 180 };
        return await generator.fetchFrameByTime(1000000,
          media.AVImageQueryOptions.AV_IMAGE_QUERY_CLOSEST, params);
      } finally {
        generator.release();
      }
    } finally {
      fs.closeSync(file);
    }
  }
}
