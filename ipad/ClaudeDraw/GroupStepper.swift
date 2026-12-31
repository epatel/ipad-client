import SwiftUI

/// Steps through the pages that Claude sent together. It fits in the top margin of the page.
struct GroupStepper: View {
    @ObservedObject var desk: Desk

    var body: some View {
        if let group = desk.notebook.current.group {
            HStack(spacing: 0) {
                step("Back in group", symbol: "chevron.left", by: -1)
                Text("\(group.index) of \(group.count)")
                    .font(.callout.weight(.medium)).monospacedDigit().fixedSize()
                step("Forward in group", symbol: "chevron.right", by: 1)
            }
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color.secondary.opacity(0.3)))
        }
    }

    private func step(_ name: String, symbol: String, by distance: Int) -> some View {
        let page = desk.notebook.pageInGroup(at: distance)
        return Button {
            if let page { desk.show(page) }
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 48, height: 40)
                .contentShape(Rectangle())
        }
        .disabled(page == nil)
        .accessibilityLabel(name)
    }
}
