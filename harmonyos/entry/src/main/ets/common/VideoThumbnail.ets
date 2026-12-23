// VideoThumbnail - renders a cached poster frame for a local video file.

import { image } from '@kit.ImageKit';
import { KotoliaTheme } from './Theme';
import { ThumbnailCache } from '../library/ThumbnailCache';

@ComponentV2
export struct VideoThumbnail {
  @Require @Param uri: string;
  @Param coverPath: string = '';
  @Local frame: image.PixelMap | undefined = undefined;

  aboutToAppear(): void {
    this.resolve();
  }

  @Monitor('uri', 'coverPath')
  onUriChanged(): void {
    this.frame = undefined;
    this.resolve();
  }

  private resolve(): void {
    if (this.coverPath !== '') {
      ThumbnailCache.loadFile(this.coverPath).then((frame: image.PixelMap | null) => {
        if (frame) {
          this.frame = frame;
        } else {
          this.resolveFrame();
        }
      });
      return;
    }
    this.resolveFrame();
  }

  private resolveFrame(): void {
    const cached = ThumbnailCache.peek(this.uri);
    if (cached) {
      this.frame = cached;
      return;
    }
    ThumbnailCache.load(this.uri).then((frame: image.PixelMap | null) => {
      if (frame) {
        this.frame = frame;
      }
    });
  }

  build() {
    Stack() {
      if (this.frame) {
        Image(this.frame)
          .width('100%')
          .height('100%')
          .objectFit(ImageFit.Cover)
      } else {
        Column() {
          Image($r('sys.media.ohos_ic_public_video'))
            .width(KotoliaTheme.iconLarge)
            .height(KotoliaTheme.iconLarge)
            .fillColor(KotoliaTheme.textHint)
        }
        .width('100%')
        .height('100%')
        .backgroundColor(KotoliaTheme.surface)
        .justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .borderRadius(KotoliaTheme.thumbnailRadius)
    .clip(true)
  }
}
