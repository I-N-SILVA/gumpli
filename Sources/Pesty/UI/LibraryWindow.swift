import AppKit
import SwiftUI
import UniformTypeIdentifiers
import GumpliCore
import GumpliUI

@MainActor final class LibraryWindowController: NSWindowController {
    let model: LibraryViewModel
    init(repository: LibraryRepository, sync: SyncCoordinator) {
        model = LibraryViewModel(repository:repository,sync:sync)
        model.onWillMutate = { ClipboardStore.shared.saveNow() }
        model.onDidMutate = { await ClipboardStore.shared.reloadFromRepository() }
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:1150,height:740),
                              styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],
                              backing:.buffered,defer:false)
        window.title = AppController.shared.isSamplePreview ? "Gumpli Preview · Capture is off" : "Gumpli · Good stuff sticks."
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width:760,height:500)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("GumpliLibrary")
        window.contentView = NSHostingView(rootView:MacLibraryRoot(model:model))
        super.init(window:window)
        window.center()
    }
    required init?(coder:NSCoder) { nil }
    func present() {
        NSApp.activate(ignoringOtherApps:true)
        showWindow(nil); window?.makeKeyAndOrderFront(nil)
        Task { await model.refresh() }
    }
}

private struct MacLibraryRoot: View {
    @Bindable var model:LibraryViewModel
    var body: some View {
        VStack(spacing:0) {
            MacCaptureStatus()
            LibraryBrowser(model:model) { clip,plain in
                let item=ClipItem(record:clip)
                let previous=NSPasteboard.general.changeCount
                let change=PasteService.copy(item,format:plain ? .plainText : .original)
                AppController.shared.monitor.suppressUntilChangeCount=change
                model.showNotice(change == previous ? "This clip is unavailable. Your clipboard was not changed." : "Copied",success:change != previous)
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button { importPesty() } label: { Label("Import Pesty",systemImage:"square.and.arrow.down") }
                Menu {
                    Button("Export Library…") { exportLibrary() }
                    Button("Restore Archive…") { restoreLibrary() }
                    Button("Export Diagnostics…") { exportDiagnostics() }
                } label: { Label("Library",systemImage:"externaldrive") }
                Button { Task { await model.sync.syncNow(); await model.refresh() } } label: { Label("Sync Now",systemImage:"arrow.triangle.2.circlepath") }
                Button { AppController.shared.showSettings() } label: { Label("Settings",systemImage:"gearshape") }
                Button { AppController.shared.showGettingStarted() } label: { Label("Getting Started",systemImage:"questionmark.circle") }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for:.gumpliStoreDidSave)) { _ in Task { await model.refresh() } }
    }
    private func importPesty() {
        let panel=NSOpenPanel();panel.title="Import a Pesty library"
        panel.message="Choose the folder containing store.json and its images folder. The source stays unchanged."
        panel.canChooseDirectories=true;panel.canChooseFiles=false
        guard panel.runModal() == .OK,let url=panel.url else {return}
        Task { await model.importPesty(url) }
    }
    private func exportLibrary() {
        let panel=NSSavePanel();panel.title="Export Gumpli library";panel.nameFieldStringValue="Gumpli.gumpli"
        guard panel.runModal() == .OK,let url=panel.url else {return}
        Task { await model.export(to:url) }
    }
    private func restoreLibrary() {
        let panel=NSOpenPanel();panel.title="Restore Gumpli archive";panel.canChooseDirectories=false
        guard panel.runModal() == .OK,let url=panel.url else {return}
        Task { await model.restore(url) }
    }
    private func exportDiagnostics() {
        let panel=NSSavePanel();panel.nameFieldStringValue="Gumpli-diagnostics.json"
        guard panel.runModal() == .OK,let url=panel.url else {return}
        Task { await model.perform { try $0.exportDiagnostics(to:url) } }
    }
}
