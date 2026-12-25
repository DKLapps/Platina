import PlatinaCore
import SwiftUI

/// Counts a screen's opening once. A plain `.task` runs again each time the person comes back from
/// a screen above, and a game looked at through five trophies counted as six.
private struct CountsOpening<ID: Hashable>: ViewModifier {
    let event: ProductEvent?
    let id: ID

    @State private var countedId: ID?

    func body(content: Content) -> some View {
        content.task(id: id) {
            guard let event, countedId != id else { return }
            countedId = id
            ProductAnalytics.shared.captureOpening(event)
        }
    }
}

extension View {
    /// `id`: what the screen shows; another one on the same screen (the next chapter) is another
    /// opening. Nil event: nothing to show yet, nothing counted.
    func countsOpening(_ event: ProductEvent?, id: some Hashable) -> some View {
        modifier(CountsOpening(event: event, id: id))
    }
}
