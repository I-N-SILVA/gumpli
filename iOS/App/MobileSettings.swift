import SwiftUI
import UniformTypeIdentifiers
import GumpliCore
import GumpliUI

struct MobileSettings:View {
    let session:MobileSession
    @State private var restoring=false
    @State private var exported:URL?
    @State private var confirmAccount=false
    @State private var retentionDays=30
    @State private var retentionCount=500
    @State private var limitByCount=false
    @State private var pendingPolicy:RetentionPolicy?
    @State private var removalCount=0
    @State private var confirmRetention=false
    var body:some View {
        Form {
            Section {
                HStack(spacing:16) {GumpliMascot(size:60);VStack(alignment:.leading) {Text("Gumpli").font(.system(.title2,design:.rounded,weight:.bold));Text("Good stuff sticks.").foregroundStyle(.secondary)}}
            }
            Section("Personal iCloud") {
                Toggle("Sync my Apple devices",isOn:Binding(get:{session.syncRequested},set:{session.setSync($0)}))
                if let sync=session.sync {
                    Text(sync.status).font(.caption).foregroundStyle(.secondary)
                    Button("Sync Now") {Task {await sync.syncNow();await session.refresh()}}
                    if let date=sync.lastSuccess {Text("Last successful sync: \(date.formatted())").font(.caption)}
                    if sync.needsAccountChoice {Button("Use this library with the current account…") {confirmAccount=true}}
                }
                Text("Sync is optional. Background delivery depends on Apple's scheduling.").font(.caption).foregroundStyle(.secondary)
            }
            Section("History retention") {
                Picker("Keep history",selection:$retentionDays) {
                    Text("7 days").tag(7);Text("30 days").tag(30);Text("90 days").tag(90);Text("Forever").tag(0)
                }
                Toggle("Also limit by clip count",isOn:$limitByCount)
                if limitByCount {Stepper("\(retentionCount) clips",value:$retentionCount,in:20...50_000,step:100)}
                Button("Apply Retention…") {previewRetention()}
                Text("Clips in Packs are protected. Expiration also applies to your synced library.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Library") {
                Button("Export Library Archive") {exportArchive()}
                if let exported {ShareLink("Share exported archive",item:exported)}
                Button("Restore Archive…") {restoring=true}
                Text("Archives contain your clips and images. Store and share them where you intend.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Saving on iPhone and iPad") {
                Button("Getting Started") {UserDefaults.standard.set(false,forKey:"completedOnboarding")}
                Text("Use the Paste control in History to import your clipboard, or choose Save to Gumpli in another app's share sheet.")
                Text("Gumpli does not continuously capture content while other apps are in use. No custom keyboard is required.").font(.caption).foregroundStyle(.secondary)
                if MobileEnvironment.sharedDirectory == nil {Text("The share extension requires an App Group configured with your signing team. Clipboard import works in this local build.").font(.caption)}
            }
            Section("Open source") {
                Text("Free core, optional personal sync, no application analytics SDK.")
                Link("Source and acknowledgements",destination:URL(string:"https://github.com/I-N-SILVA/gumpli")!)
                Text("Built on Pesty by Moamen Basel, with companion adaptations from alvst/pesty. MIT licensed.").font(.caption).foregroundStyle(.secondary)
            }
            if let error=session.history?.error {Section("Needs attention") {Text(error).foregroundStyle(.red)}}
        }
        .navigationTitle("Settings")
        .fileImporter(isPresented:$restoring,allowedContentTypes:[.data,.json]) {result in
            do {
                let url=try result.get(),access=url.startAccessingSecurityScopedResource()
                Task {defer{if access {url.stopAccessingSecurityScopedResource()}};await session.history?.restore(url);await session.refresh()}
            } catch {session.history?.error=error.localizedDescription}
        }
        .confirmationDialog("Upload this library to the current iCloud account?",isPresented:$confirmAccount,titleVisibility:.visible) {
            Button("Upload This Library") {Task {await session.sync?.start(allowUploadToChangedAccount:true)}}
        } message:{Text("This explicitly allows the clips on this device to be uploaded to the account now signed in. Cancel keeps them local.")}
        .confirmationDialog("Remove \(removalCount) expired clips?",isPresented:$confirmRetention,titleVisibility:.visible) {
            Button("Apply Retention",role:.destructive) {
                if let policy=pendingPolicy {Task {await session.history?.perform { _ = try $0.applyRetention(policy) };await session.refresh()}}
            }
        } message:{Text("Saved Pack content is protected. Expiration is shared with your other synced devices.")}
        .task {
            if let policy=try? session.repository?.retention() {
                retentionDays=policy.days;limitByCount=policy.count != nil;retentionCount=policy.count ?? 500
            }
        }
    }
    private func exportArchive() {
        let url=FileManager.default.temporaryDirectory.appendingPathComponent("Gumpli-"+UUID().uuidString+".gumpli")
        Task {await session.history?.export(to:url);if session.history?.error == nil {exported=url}}
    }
    private func previewRetention() {
        guard let repo=session.repository else{return}
        let policy=RetentionPolicy(days:retentionDays,count:limitByCount ? retentionCount : nil)
        Task {
            do {
                removalCount=try await Task.detached {try repo.retentionCandidates(policy).count}.value
                pendingPolicy=policy
                if removalCount == 0 {await session.history?.perform { _ = try $0.applyRetention(policy) }}
                else {confirmRetention=true}
            } catch {session.history?.error=error.localizedDescription}
        }
    }
}
