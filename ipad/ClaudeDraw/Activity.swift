import SwiftUI

/// What Claude is doing in a session, step by step.
struct Activity: Equatable {
    struct Step: Equatable {
        let text: String
        let began: Date
    }

    /// The last one is going on now. Empty when Claude is not busy.
    let steps: [Step]
    let isWaiting: Bool
    let question: Question?

    init(_ steps: [ActivityStep], isWaiting: Bool, question: Question?) {
        self.steps = steps.map { Step(text: $0.text, began: Date(timeIntervalSinceNow: -$0.age)) }
        self.isWaiting = isWaiting
        self.question = question
    }

    var status: String? {
        if question != nil { return "Claude needs you on the Mac" }
        if isWaiting { return "Claude is waiting for you" }
        return steps.isEmpty ? nil : "Claude is working"
    }
}

/// A small panel with the current step and its time. A tap shows the earlier steps.
struct ActivityView: View {
    let steps: [Activity.Step]
    @State private var showsAll = false
    /// Claude can stop without telling, so do not claim forever that it is busy.
    private static let patience: TimeInterval = 10 * 60

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            if let current = steps.last {
                panel(current, now: max(context.date, current.began))
            }
        }
    }

    private func panel(_ current: Activity.Step, now: Date) -> some View {
        let isQuiet = now.timeIntervalSince(current.began) > Self.patience
        return VStack(alignment: .leading, spacing: 8) {
            if showsAll {
                ForEach(Array(zip(steps, steps.dropFirst()).enumerated()), id: \.offset) { _, step in
                    row(step.0.text, time: step.0.began..<step.1.began) {
                        Image(systemName: "checkmark").foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.secondary)
                }
            }
            row(isQuiet ? "No news since: \(current.text)" : current.text, time: current.began..<now) {
                if isQuiet { Image(systemName: "moon.zzz") } else { ProgressView() }
            }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 520)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .contentShape(Rectangle())
        .onTapGesture { showsAll.toggle() }
    }

    private func row(_ text: String, time: Range<Date>, @ViewBuilder icon: () -> some View) -> some View {
        HStack(spacing: 10) {
            icon().frame(width: 22)
            Text(text).lineLimit(2)
            Spacer(minLength: 8)
            Text(Duration.seconds(time.upperBound.timeIntervalSince(time.lowerBound)), format: .time(pattern: .minuteSecond))
                .monospacedDigit().foregroundStyle(.secondary)
        }
    }
}
