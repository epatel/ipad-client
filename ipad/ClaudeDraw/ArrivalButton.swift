import SwiftUI

/// Offers what came from Claude while the user was busy with something else.
struct ArrivalButton: View {
    @ObservedObject var desk: Desk

    var body: some View {
        if let arrival = desk.arrival {
            Button(arrival == .web ? "Web page from Claude" : "New from Claude", systemImage: "arrow.right.circle.fill") {
                desk.openArrival()
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
        }
    }
}
