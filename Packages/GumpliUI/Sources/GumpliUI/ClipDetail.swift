import SwiftUI
import GumpliCore
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct ClipAssetImage: View {
    let clip: ClipRecord
    let repository: LibraryRepository
    var maxPixelSize = 512
    var allowsRetry = false
    @State private var image: CGImage?
    @State private var unavailable = false
    @State private var retry = 0
    var body: some View {
        Group {
            if let image {
                Image(decorative:image,scale:1).resizable().scaledToFit()
            } else if unavailable {
                VStack(spacing:8) {
                    Label("Image unavailable",systemImage:"photo.badge.exclamationmark").font(.caption).foregroundStyle(.secondary)
                    if allowsRetry { Button("Retry preview") { retry += 1 }.font(.caption) }
                }
            } else { ProgressView().controlSize(.small) }
        }.task(id:"\(clip.imageFileName ?? "")|\(maxPixelSize)|\(retry)") {
            let name = clip.imageFileName, assets = repository.assets
            image = nil; unavailable = false
            do {
                guard let name else { unavailable = true; return }
                let result = try await ImagePreviewCache.shared.image(named:name,assets:assets,maxPixelSize:maxPixelSize)
                guard !Task.isCancelled else { return }; image = result
            } catch is CancellationError { }
            catch { if !Task.isCancelled { unavailable = true } }
        }
    }
}

public struct ClipDetail: View {
    public var clip: ClipRecord
    @Bindable var model: LibraryViewModel
    var onCopy: (ClipRecord,Bool)->Void
    @State private var draft: ClipDraft?
    public init(clip:ClipRecord,model:LibraryViewModel,onCopy:@escaping (ClipRecord,Bool)->Void) {
        self.clip=clip; self.model=model; self.onCopy=onCopy
    }
    public var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:20) {
                HStack {
                    Label(clip.type.displayName,systemImage:clip.type.symbol).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text(clip.createdAt,format:.dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                }
                Text(clip.title).font(.system(.title2,design:.rounded,weight:.bold)).textSelection(.enabled)
                HStack {
                    GumpliCopyButton {
                        let previous=model.successSequence
                        onCopy(clip,false)
                        return model.successSequence != previous
                    }
                        .disabled(clip.type == .file && clip.deviceID != model.repository.deviceID)
                    if clip.text != nil { Button("Plain text") { onCopy(clip,true) }.buttonStyle(.bordered) }
                    shareAction
                }
                if clip.type == .image { ClipAssetImage(clip:clip,repository:model.repository,maxPixelSize:1600,allowsRetry:true).frame(maxHeight:400) }
                if clip.type == .file {
                    Label("File reference",systemImage:"externaldrive")
                    Text("This is a reference to a file on \(clip.deviceName.isEmpty ? "the original device" : clip.deviceName). A reference does not transfer the file itself.").font(.callout).foregroundStyle(.secondary)
                    ForEach(clip.fileURLs,id:\.self) { Text($0).font(.caption).textSelection(.enabled) }
                } else if let text = clip.text ?? clip.colorHex {
                    Text(text).font(.body).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                }
                Divider()
                Menu("Save to Pack") {
                    ForEach(model.packs) { pack in Button(pack.name) { Task { await model.save(clip,to:pack) } } }
                }.disabled(model.packs.isEmpty)
                Button("Rename") { draft = .init(kind:.rename(clip),title:"Rename clip",value:clip.title) }
                if let text = clip.text { Button("Edit a Copy") { draft = .init(kind:.editCopy(clip),title:"Edit a copy",value:text) } }
                Text("\(clip.sourceAppName ?? "Saved clip") · \(clip.deviceName)").font(.caption).foregroundStyle(.secondary)
            }.padding(24)
        }.frame(minWidth:240).sheet(item:$draft) { ClipDraftSheet(draft:$0,model:model) }
    }
    @ViewBuilder private var shareAction: some View {
        if clip.type == .image, let name = clip.imageFileName, let url = try? model.repository.assets.url(for:name),
           FileManager.default.fileExists(atPath:url.path) {
            ShareLink(item:url) { Image(systemName:"square.and.arrow.up") }.accessibilityLabel("Share image")
        } else if clip.type != .file, let text = clip.text ?? clip.colorHex {
            ShareLink(item:text) { Image(systemName:"square.and.arrow.up") }.accessibilityLabel("Share clip")
        }
    }
}

struct ClipDraft: Identifiable {
    enum Kind { case newText, newPack, rename(ClipRecord), editCopy(ClipRecord), renamePack(PackRecord) }
    var id = UUID()
    var kind: Kind
    var title: String
    var value: String
}

struct ClipDraftSheet: View {
    let draft: ClipDraft
    let model: LibraryViewModel
    @State private var value: String
    @Environment(\.dismiss) private var dismiss
    init(draft:ClipDraft,model:LibraryViewModel) { self.draft=draft; self.model=model; _value=State(initialValue:draft.value) }
    var body: some View {
        VStack(alignment:.leading,spacing:20) {
            Text(draft.title).font(.system(.title2,design:.rounded,weight:.bold))
            TextEditor(text:$value).frame(minWidth:260,minHeight:100).border(.quaternary)
                .accessibilityLabel(draft.title)
            if case .editCopy = draft.kind { Text("Your original clip will be kept.").font(.caption).foregroundStyle(.secondary) }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") {
                    Task {
                        switch draft.kind {
                        case .newText: await model.createText(value)
                        case .newPack: await model.createPack(name:value)
                        case .rename(let clip): await model.rename(clip,to:value)
                        case .editCopy(let clip): await model.editedCopy(clip,text:value)
                        case .renamePack(var pack):
                            pack.name=value; let changed=pack
                            await model.perform { _ = try $0.savePack(changed) }
                        }
                        if model.error == nil { dismiss() }
                    }
                }.buttonStyle(.borderedProminent).tint(GumpliBrand.plum)
                    .disabled(value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || model.isSaving)
            }
            if let error=model.error { Text(error).font(.caption).foregroundStyle(.red) }
        }.padding(24)
    }
}
