import SwiftUI

enum PanelMotion {
    static let disclosureDuration: TimeInterval = 0.48
    // Native velocity-preserving spring: quick lift, slight overshoot, then settle.
    static let disclosure = Animation.spring(duration: disclosureDuration, bounce: 0.28)
    // A closed row has no negative height to rebound into; settle without a second reveal.
    static let collapse = Animation.spring(duration: 0.34, bounce: 0)
    static let interaction = Animation.smooth(duration: 0.18, extraBounce: 0)
    static let symbol = disclosure
}
