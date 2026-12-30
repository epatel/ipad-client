import SwiftUI

/// Claude Code asks on the Mac whether Claude may do something. The app only shows it.
struct Question: Decodable, Equatable, Identifiable {
    let id: String
    let tool: String
    let about: String
    /// What Claude wants to do exactly, such as the command.
    let details: String
}

struct QuestionView: View {
    let question: Question
    let session: String
    let onClose: () -> Void
    @State private var showsAll = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "hand.raised.fill").font(.title2).foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text("Claude needs your permission on the Mac").font(.headline)
                Text("\(session) · \(question.tool): \(question.about)").font(.callout)
                if !question.details.isEmpty {
                    Text(question.details).font(.footnote.monospaced()).foregroundStyle(.secondary)
                        .lineLimit(showsAll ? 30 : 4)
                }
            }
            Spacer(minLength: 0)
            Button("Close this notice", systemImage: "xmark", action: onClose).labelStyle(.iconOnly)
        }
        .padding(16)
        .frame(maxWidth: 620)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(.orange, lineWidth: 2))
        .onTapGesture { showsAll.toggle() }
    }
}

/// The questions of all sessions, because each of them stops Claude, whatever page is open.
struct QuestionsView: View {
    @ObservedObject var desk: Desk

    var body: some View {
        ForEach(desk.questions, id: \.question.id) { session, question in
            QuestionView(question: question, session: session) { desk.close(question) }
        }
    }
}
