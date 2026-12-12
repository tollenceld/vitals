import SwiftUI

enum PanelMotion {
    // Build speed quickly, then ease into the open height without overshooting.
    static let disclosure = Animation.timingCurve(0.30, 0, 0.16, 1, duration: 0.28)
    static let collapse = Animation.spring(duration: 0.34, bounce: 0)
    static let interaction = Animation.smooth(duration: 0.18, extraBounce: 0)
}
