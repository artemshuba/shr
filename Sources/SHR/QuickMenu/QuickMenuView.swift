import SwiftUI

/// The ``QuickMenu`` on the left edge of the window, beside Harry.
struct QuickMenuView: View {
    let menu: QuickMenuSession
    let host: Session

    var body: some View {
        TimelineView(.animation) { timeline in
            Group {
                if let image = menu.image {
                    Image(decorative: image, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .onChange(of: timeline.date) { last, now in
                host.steerQuickMenu(seconds: now.timeIntervalSince(last))
            }
        }
        .allowsHitTesting(false)
    }
}
