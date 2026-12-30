import SwiftUI

@main
struct ClaudeDrawApp: App {
    @StateObject private var desk = Desk()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            DeskView(desk: desk)
                .onAppear { desk.wake() }
                .onOpenURL { desk.pair(with: $0) }
        }
        .onChange(of: phase) { phase in
            switch phase {
            case .active: desk.wake()
            case .background: desk.sleep()
            default: break
            }
        }
    }
}
