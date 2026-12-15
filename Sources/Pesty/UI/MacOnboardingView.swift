import SwiftUI
import AppKit
import GumpliUI

struct MacOnboardingView:View {
    var complete:()->Void
    @State private var step:Int
    @State private var beganAt=Date()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    init(initialStep:Int? = nil,complete:@escaping ()->Void) {
        self.complete=complete
        _step=State(initialValue:min(2,max(0,initialStep ?? Settings.shared.onboardingStep)))
    }
    private var app:AppController { .shared }
    private var monitor:ClipboardMonitor {app.monitor}
    private var store:ClipboardStore {.shared}
    private var captureActive:Bool {monitor.isRunning && !monitor.isPaused}
    private var savedCopy:Bool {
        guard let date=monitor.lastCapturedAt,date >= beganAt else{return false}
        return store.pendingWrites == 0 && store.persistenceError == nil
    }
    var body:some View {
        OnboardingFrame(step:step,title:title,detail:detail,primaryTitle:primaryTitle,
            canContinue:step != 1 || savedCopy,back:step > 0 ? {step -= 1} : nil,next:advance,
            skip:step == 1 ? {step=2} : nil) {
            if step == 0 {
                OnboardingTip("History catches new copies",symbol:"clock",detail:captureActive ? "Capture is already active. You can pause it at any time from the library or menu bar." : "Text, links and images become easy to find again. Capture begins when you choose Start capturing.")
                OnboardingTip("Packs keep what matters",symbol:"square.stack.3d.up",detail:"Save reusable replies, addresses and ideas into collections. Samples are never added to your real library.")
                Text("You can pause capture and exclude apps at any time. Clipboard contents stay local unless you enable personal sync.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else if step == 1 {
                OnboardingTip("Copy a little text",symbol:"doc.on.clipboard",detail:"Switch to TextEdit, Notes or your browser and copy any short text. Keep this guide open; it will notice the copy.")
                if let error=store.persistenceError {
                    Label("Could not save: " + error,systemImage:"exclamationmark.triangle").font(.callout)
                    Button("Retry Saving") {store.retrySaving()}
                } else if monitor.accessDenied {
                    OnboardingTip("Allow clipboard access",symbol:"hand.raised",detail:"macOS has blocked access. Review Gumpli's clipboard permission in System Settings, then copy again.")
                    Button("Open System Settings") {NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/System Settings.app"))}
                } else if monitor.isPaused || !monitor.isRunning {
                    Button("Resume Capture") {
                        if monitor.isPaused {app.toggleGumpliPause()}
                        monitor.start()
                    }
                }
                Label(savedCopy ? "Your first clip is saved." : (store.pendingWrites > 0 ? "Saving your clip…" : "Waiting for your copy…"),
                      systemImage:savedCopy ? "checkmark.circle.fill" : "doc.on.clipboard")
                    .foregroundStyle(savedCopy ? GumpliBrand.action : Color.secondary)
                    .contentTransition(.opacity)
                    .animation(reduceMotion ? nil : GumpliMotion.settle,value:savedCopy)
                Text("Clipboard access and Accessibility are separate. Ordinary capture and manual paste do not need Accessibility.")
                    .font(.footnote).foregroundStyle(.secondary)
            } else {
                OnboardingTip("Find it with \(Settings.shared.hotkeyDisplay)",symbol:"keyboard",detail:"Type to search, use the arrows, then Return to reuse a clip. Manual paste uses Command-V; direct paste is optional.")
                OnboardingTip("Keep useful clips",symbol:"square.stack.3d.up",detail:"Save to a Pack from a clip's menu. History starts at 30 days; Pack content stays until you delete it.")
                OnboardingTip("Make it yours",symbol:"slider.horizontal.3",detail:"App exclusions, retention, optional direct paste and personal sync live in Settings. Enable direct paste only when you want it.")
                Button("Review Settings") {app.showSettings()}
            }
        }
        .onChange(of:step) {_,value in Settings.shared.onboardingStep=value}
    }
    private func advance() {
        if step == 0 {
            beganAt=Date()
            monitor.start()
            if monitor.isPaused {app.toggleGumpliPause()}
            step=1
        } else if step == 1 {step=2}
        else {
            if !monitor.isRunning {monitor.start()}
            complete()
        }
    }
    private var title:String { ["Good stuff sticks.","Let's catch your first clip.","Ready when you are."][step] }
    private var detail:String { ["Find what you copied. Keep what matters.","One real copy, saved safely on this Mac.","Recover, organize and reuse with a few familiar actions."][step] }
    private var primaryTitle:String {step == 0 ? (captureActive ? "Continue" : "Start capturing") : (step == 1 ? "Continue" : "Open my library")}
}
