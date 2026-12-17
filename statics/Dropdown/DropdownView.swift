import SwiftUI

/// The whole window: the column, and the open card beside it. The rest is clear.
struct DropdownView: View {
    let model: DropdownModel
    let menu: AppMenu

    var body: some View { Surfaces(model: model, menu: menu).followsDisplaySettings() }
}

private struct Surfaces: View {
    let model: DropdownModel
    let menu: AppMenu
    @Environment(\.isStrong) private var isStrong
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let left = model.focus.cardIsOnLeft, shift = (left ? -1 : 1) * (Layout.columnGlassWidth + Layout.gap)
        ZStack(alignment: left ? .topTrailing : .topLeading) {
            if let metric = model.card {
                Card(model: model, metric: metric)
                    .id(metric)
                    .offset(x: shift, y: model.cardOffset)
                    .transition(reduceMotion ? .opacity : .offset(x: left ? 36 : -36).combined(with: .opacity))
            }
            Column(model: model, menu: menu)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: left ? .topTrailing : .topLeading)
        .padding(Layout.shadowMargin)
        .environment(\.palette, Palette(set: model.preferences.colours, strong: isStrong))
    }
}
