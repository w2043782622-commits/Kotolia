// Common reusable ArkUI components for Kotolia

import { KotoliaTheme } from './Theme';

// Page header with large title
@Component
export struct PageHeader {
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop showBack: boolean = false;
  onBack?: () => void;

  build() {
    Row() {
      if (this.showBack) {
        Row() {
          Image($r('sys.media.ohos_ic_public_arrow_left'))
            .width(KotoliaTheme.iconMedium)
            .height(KotoliaTheme.iconMedium)
            .fillColor(KotoliaTheme.primary)
        }
        .width(48)
        .height(48)
        .justifyContent(FlexAlign.Center)
        .margin({ left: -KotoliaTheme.spacingMd, right: KotoliaTheme.spacingSm })
        .accessibilityText('Back')
        .accessibilityDescription('Back')
        .onClick(() => {
          if (this.onBack) this.onBack();
        })
      }
      Column() {
        Text(this.title)
          .fontSize(31)
          .fontWeight(FontWeight.Bold)
          .fontColor(KotoliaTheme.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.subtitle) {
          Text(this.subtitle)
            .fontSize(KotoliaTheme.bodySmall)
            .fontColor(KotoliaTheme.textSecondary)
            .margin({ top: KotoliaTheme.spacingXs })
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .padding({
      left: KotoliaTheme.spacingLg,
      right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingLg,
      bottom: KotoliaTheme.spacingSm
    })
    .alignItems(VerticalAlign.Center)
  }
}

// Rounded card container
@Component
export struct GroupCard {
  @Prop title: string = '';
  @Prop showTitle: boolean = true;
  @BuilderParam content: () => void;

  build() {
    Column() {
      if (this.showTitle && this.title) {
        Text(this.title)
          .fontSize(KotoliaTheme.titleSmall)
          .fontWeight(FontWeight.Medium)
          .fontColor(KotoliaTheme.textPrimary)
          .margin({ bottom: KotoliaTheme.spacingSm })
          .padding({ left: KotoliaTheme.spacingLg })
      }
      Column() {
        this.content()
      }
      .width('100%')
      .backgroundColor(KotoliaTheme.cardBg)
      .borderRadius(KotoliaTheme.cardRadiusLarge)
      .padding(KotoliaTheme.spacingLg)
    }
    .width('100%')
    .padding({
      left: KotoliaTheme.spacingLg,
      right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingSm,
      bottom: KotoliaTheme.spacingSm
    })
  }
}

// Switch row with label
@Component
export struct SwitchRow {
  @Prop label: string = '';
  @Prop description: string = '';
  @Prop isOn: boolean = false;
  onToggle?: (value: boolean) => void;

  build() {
    Row() {
      Column() {
        Text(this.label)
          .fontSize(KotoliaTheme.bodyLarge)
          .fontColor(KotoliaTheme.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (this.description) {
          Text(this.description)
            .fontSize(KotoliaTheme.bodySmall)
            .fontColor(KotoliaTheme.textSecondary)
            .margin({ top: KotoliaTheme.spacingXs })
            .maxLines(2)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: this.isOn })
        .selectedColor(KotoliaTheme.primary)
        .onChange((value: boolean) => {
          if (this.onToggle) this.onToggle(value);
        })
    }
    .width('100%')
    .padding({
      left: KotoliaTheme.spacingLg,
      right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingMd,
      bottom: KotoliaTheme.spacingMd
    })
    .alignItems(VerticalAlign.Center)
  }
}

// Confirm dialog
@CustomDialog
export struct ConfirmDialog {
  controller: CustomDialogController;
  @Prop title: string = '';
  @Prop message: string = '';
  @Prop confirmText: string = 'OK';
  @Prop cancelText: string = 'Cancel';
  onConfirm?: () => void;
  onCancel?: () => void;

  build() {
    Column() {
      Text(this.title)
        .fontSize(KotoliaTheme.titleMedium)
        .fontWeight(FontWeight.Medium)
        .fontColor(KotoliaTheme.textPrimary)
        .margin({ bottom: KotoliaTheme.spacingMd })

      Text(this.message)
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textSecondary)
        .margin({ bottom: KotoliaTheme.spacingLg })

      Row() {
        Button(this.cancelText)
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textSecondary)
          .backgroundColor(Color.Transparent)
          .layoutWeight(1)
          .onClick(() => {
            if (this.onCancel) this.onCancel();
            this.controller.close();
          })

        Button(this.confirmText)
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.primary)
          .backgroundColor(Color.Transparent)
          .layoutWeight(1)
          .onClick(() => {
            if (this.onConfirm) this.onConfirm();
            this.controller.close();
          })
      }
      .width('100%')
    }
    .padding(KotoliaTheme.spacingLg)
    .backgroundColor(KotoliaTheme.cardBg)
    .borderRadius(KotoliaTheme.dialogRadius)
  }
}

// Progress bar with label
@Component
export struct ProgressIndicator {
  @Prop label: string = '';
  @Prop progress: number = 0; // 0-100
  @Prop totalSize: string = '';
  @Prop downloadedSize: string = '';
  @Prop speed: string = '';

  build() {
    Column() {
      if (this.label) {
        Text(this.label)
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      Row() {
        Progress({ value: this.progress, total: 100, type: ProgressType.Linear })
          .color(KotoliaTheme.primary)
          .backgroundColor(KotoliaTheme.progressTrack)
          .layoutWeight(1)
          .height(KotoliaTheme.progressHeight)
      }
      .width('100%')
      .margin({ top: KotoliaTheme.spacingSm })
      if (this.totalSize || this.speed) {
        Row() {
          if (this.downloadedSize && this.totalSize) {
            Text(`${this.downloadedSize} / ${this.totalSize}`)
              .fontSize(KotoliaTheme.caption)
              .fontColor(KotoliaTheme.textSecondary)
          }
          if (this.speed) {
            Text(this.speed)
              .fontSize(KotoliaTheme.caption)
              .fontColor(KotoliaTheme.textSecondary)
              .margin({ left: KotoliaTheme.spacingMd })
          }
        }
        .width('100%')
        .margin({ top: KotoliaTheme.spacingXs })
      }
    }
    .width('100%')
    .padding(KotoliaTheme.spacingMd)
  }
}

// Empty state view
@Component
export struct EmptyState {
  @Prop title: string = '';
  @Prop hint: string = '';
  @Prop iconResource: Resource = $r('sys.media.ohos_ic_public_text');
  @BuilderParam action: () => void;

  build() {
    Column() {
      Image(this.iconResource)
        .width(KotoliaTheme.iconXLarge)
        .height(KotoliaTheme.iconXLarge)
        .fillColor(KotoliaTheme.textHint)
        .margin({ bottom: KotoliaTheme.spacingLg })

      Text(this.title)
        .fontSize(KotoliaTheme.titleMedium)
        .fontColor(KotoliaTheme.textPrimary)
        .fontWeight(FontWeight.Medium)
        .margin({ bottom: KotoliaTheme.spacingSm })

      if (this.hint) {
        Text(this.hint)
          .fontSize(KotoliaTheme.bodyMedium)
          .fontColor(KotoliaTheme.textSecondary)
          .textAlign(TextAlign.Center)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .margin({ bottom: KotoliaTheme.spacingXl })
      }

      this.action()
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
    .padding(KotoliaTheme.spacingXxl)
  }
}

// Chip / tag component
@Component
export struct Chip {
  @Prop label: string = '';
  @Prop isSelected: boolean = false;
  @Prop color: string = KotoliaTheme.primary;
  onTap?: () => void;

  build() {
    Text(this.label)
      .fontSize(KotoliaTheme.bodyMedium)
      .fontColor(this.isSelected ? Color.White : this.color)
      .backgroundColor(this.isSelected ? this.color : Color.Transparent)
      .borderRadius(24)
      .border({ width: 1, color: this.color })
      .height(48)
      .constraintSize({ minWidth: 48 })
      .textAlign(TextAlign.Center)
      .padding({
        left: KotoliaTheme.spacingLg,
        right: KotoliaTheme.spacingLg
      })
      .accessibilityText(this.label)
      .accessibilityDescription(this.label)
      .onClick(() => {
        if (this.onTap) this.onTap();
      })
  }
}

// Section divider
@Component
export struct SectionDivider {
  @Prop label: string = '';

  build() {
    Row() {
      if (this.label) {
        Text(this.label)
          .fontSize(KotoliaTheme.caption)
          .fontColor(KotoliaTheme.textSecondary)
          .fontWeight(FontWeight.Medium)
          .margin({ right: KotoliaTheme.spacingSm })
      }
      Divider()
        .color(KotoliaTheme.divider)
        .layoutWeight(1)
    }
    .width('100%')
    .padding({
      left: KotoliaTheme.spacingLg,
      right: KotoliaTheme.spacingLg,
      top: KotoliaTheme.spacingSm,
      bottom: KotoliaTheme.spacingSm
    })
    .alignItems(VerticalAlign.Center)
  }
}

// Loading indicator
@Component
export struct LoadingView {
  @Prop label: string = 'Loading...';

  build() {
    Column() {
      LoadingProgress()
        .width(KotoliaTheme.iconLarge)
        .height(KotoliaTheme.iconLarge)
        .color(KotoliaTheme.primary)
        .margin({ bottom: KotoliaTheme.spacingMd })

      Text(this.label)
        .fontSize(KotoliaTheme.bodyMedium)
        .fontColor(KotoliaTheme.textSecondary)
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}
