import { curves } from '@kit.ArkUI';

const PAGE_DURATION: number = 250;

export function pageFade(): TransitionEffect {
  return TransitionEffect.OPACITY.animation({
    duration: PAGE_DURATION,
    curve: curves.springCurve(0.35, 0.8, 0, 0)
  });
}

export function overlayFade(): TransitionEffect {
  return TransitionEffect.OPACITY.animation({
    duration: PAGE_DURATION,
    curve: curves.springCurve(0.35, 0.8, 0, 0)
  });
}
