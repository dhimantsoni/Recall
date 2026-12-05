//
//  NoTopEdgeEffect.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

extension View {
    /// iOS 26 paints a dark scroll-edge effect under the nav bar whenever content
    /// scrolls beneath it. Recall turns it off on every screen.
    func noTopEdgeEffect() -> some View {
        modifier(NoTopEdgeEffect())
    }
}

private struct NoTopEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .top)
        } else {
            content
        }
    }
}
