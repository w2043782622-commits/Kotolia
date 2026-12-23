import UIKit

/// Changes between peers dissolve in place. The page before stays on top and fades over the finished new one,
/// so nothing blank ever shows between them.
@MainActor
enum Dissolve {
  static func over(_ change: () -> Void) {
    let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    guard let window, let old = window.snapshotView(afterScreenUpdates: false) else { return change() }
    old.frame = window.bounds
    old.isUserInteractionEnabled = false
    old.isAccessibilityElement = false
    old.accessibilityElementsHidden = true
    window.addSubview(old)
    change()
    // One beat for the new page to be laid out beneath the old one.
    UIView.animate(withDuration: 0.26, delay: 0.06, options: [.curveEaseInOut, .allowUserInteraction]) { old.alpha = 0 }
      completion: { _ in old.removeFromSuperview() }
  }
}
