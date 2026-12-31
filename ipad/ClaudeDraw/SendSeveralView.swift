import SwiftUI

/// Chooses pages of the open stack to send together.
struct SendSeveralView: View {
    @ObservedObject var desk: Desk
    @State private var chosen: Set<Page.ID>
    @Environment(\.dismiss) private var dismiss

    init(desk: Desk) {
        self.desk = desk
        _chosen = State(initialValue: desk.notebook.unsentTogether)
    }

    /// The numbers are those in the toolbar and those that Claude gets.
    private var pages: [(number: Int, page: Page)] {
        desk.notebook.pages.enumerated().filter { !$1.isUntouchedPaper }.map { ($0 + 1, $1) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 20)], spacing: 20) {
                    ForEach(pages, id: \.page.id) { number, page in
                        Button { chosen.formSymmetricDifference([page.id]) } label: {
                            PageThumbnail(desk: desk, page: page, number: number, isChosen: chosen.contains(page.id))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Page \(number)")
                        .accessibilityAddTraits(chosen.contains(page.id) ? .isSelected : [])
                    }
                }
                .padding(20)
            }
            .navigationTitle("Send several pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send \(chosen.count)") {
                        desk.send(chosen)
                        dismiss()
                    }
                    .disabled(chosen.isEmpty || !desk.canSendSeveral)
                }
            }
        }
    }
}

private struct PageThumbnail: View {
    let desk: Desk
    let page: Page
    let number: Int
    let isChosen: Bool
    @State private var picture: UIImage?  // made once, because a tick elsewhere draws all of them again

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if let picture { Image(uiImage: picture).resizable() } else { Color(PageLayout.paper) }
            }
            .aspectRatio(PageLayout.width / PageLayout.minHeight, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(isChosen ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: isChosen ? 4 : 1)
            }
            .overlay(alignment: .bottomTrailing) {
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isChosen ? Color.accentColor : Color.secondary)
                    .padding(8)
            }
            Text(page.isSent ? "\(number), sent" : "\(number)")
                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
        }
        .contentShape(Rectangle())
        .onAppear {
            guard picture == nil else { return }
            picture = PagePicture.thumbnail(of: page, layout: desk.layout(page), isDark: Appearance.isDark)
        }
    }
}
