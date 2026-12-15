import SwiftUI
import AppKit
import GumpliUI

/// Explain why a copy may not appear without reading or displaying its payload.
struct MacCaptureStatus: View {
    private var app: AppController { .shared }
    private var monitor: ClipboardMonitor { app.monitor }
    private var store: ClipboardStore { .shared }
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:app.isSamplePreview ? "sparkles.rectangle.stack" : symbol)
                .foregroundStyle(app.isSamplePreview ? GumpliBrand.action : Color.secondary)
            if app.isSamplePreview {
                VStack(alignment:.leading,spacing:2) {
                    Text("Sample preview · Clipboard capture is off").fontWeight(.semibold)
                    Text("These clips are examples. Open your real library to capture what you copy.").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Use My Clipboard") { app.openRealLibrary() }.buttonStyle(GumpliPrimaryButtonStyle())
            } else {
                Text(status).fontWeight(.medium)
                if let date=monitor.lastCapturedAt, !monitor.isPaused, !monitor.accessDenied, store.persistenceError == nil {
                    Text("Last capture \(date,style:.relative) ago").foregroundStyle(.secondary)
                }
                Spacer()
                if monitor.isPaused {
                    Button("Resume Capture") { app.toggleGumpliPause() }
                } else if store.persistenceError != nil {
                    Button("Retry Saving") { store.retrySaving() }
                } else if monitor.accessDenied {
                    Button("Open System Settings") { NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/System Settings.app")) }
                } else if !monitor.isRunning {
                    Button("Start Capture") {AppController.shared.showGettingStarted()}
                } else {
                    Button("Pause") { app.toggleGumpliPause() }.buttonStyle(.borderless)
                }
            }
        }
        .font(.caption).padding(.horizontal,20).padding(.vertical,10)
        .background(app.isSamplePreview ? GumpliBrand.lilac.opacity(0.14) : Color.primary.opacity(0.035))
        .overlay(alignment:.bottom) { Divider() }
    }
    private var symbol: String {
        if store.persistenceError != nil || monitor.accessDenied { return "exclamationmark.triangle" }
        return monitor.isPaused ? "pause.circle" : "circle.inset.filled"
    }
    private var status: String {
        if let error=store.persistenceError { return "Save needs attention: " + error }
        if monitor.accessDenied { return "Clipboard access is blocked. Check Gumpli's permissions in System Settings." }
        if monitor.isPaused { return "Capture paused · New copies are not saved" }
        if monitor.ignoresNextCopy { return "The next copy will be skipped" }
        if !monitor.isRunning { return "Capture is not running" }
        return store.pendingWrites > 0 ? "Saving your clip…" : "Capturing on this Mac"
    }
}
