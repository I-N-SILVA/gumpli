import SwiftUI
import GumpliUI

@main struct GumpliApp:App {
    @State private var session=MobileSession()
    @Environment(\.scenePhase) private var phase
    @AppStorage("completedOnboarding") private var onboarded=false
    var body:some Scene {
        WindowGroup {
            Group {
                if !onboarded {GumpliWelcome {onboarded=true}}
                else if let model=session.history {MobileRoot(session:session,history:model)}
                else {
                    ContentUnavailableView("Library unavailable",systemImage:"externaldrive.badge.exclamationmark",
                        description:Text(session.startupError ?? "Your existing library has been left in place."))
                }
            }
            .tint(GumpliBrand.action)
            .task {await session.activate()}
            .onChange(of:phase) {_,new in if new == .active {Task {await session.activate()}}}
            .privacySensitive()
            .overlay {
                if phase != .active {ZStack {GumpliBrand.cream.ignoresSafeArea();GumpliMascot(size:100)}}
            }
        }
    }
}
