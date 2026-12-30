import SwiftUI

@main
struct ClaudeDrawApp: App {
    @State private var desk = Desk()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            DeskView(desk: desk)
                .onOpenURL { desk.pair(with: $0) }
        }
        .onChange(of: phase, initial: true) {
            switch phase {
            case .active: desk.wake()
            case .background: desk.sleep()
            default: break
            }
        }
    }
}
