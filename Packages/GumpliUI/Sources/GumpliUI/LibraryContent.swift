import SwiftUI
import GumpliCore

public struct LibraryContent: View {
    @Bindable var model: LibraryViewModel
    let onCopy: (ClipRecord, Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft: ClipDraft?
    @State private var toDelete: ClipRecord?
    @FocusState private var searchFocused:Bool
    public init(model: LibraryViewModel, onCopy: @escaping (ClipRecord, Bool) -> Void) {
        self.model = model; self.onCopy = onCopy
    }
    private var title: String { model.packs.first { $0.id == model.query.packID }?.name ?? "History" }
    public var body: some View {
        VStack(spacing:0) {
            header
            filters
            if let error = model.error {
                HStack(alignment:.top) {
                    Image(systemName:"exclamationmark.triangle")
                    Text(error).font(.callout).textSelection(.enabled)
                    Spacer()
                    Button("Retry") { Task { await model.refresh() } }
                }.padding().background(GumpliBrand.pink.opacity(0.12))
            }
            if let notice = model.notice {
                GumpliFeedbackBanner(message:notice) { model.notice = nil }
                    .id(model.feedbackSequence)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with:.move(edge:.top)))
            }
            if model.clips.isEmpty, !model.isLoading {
                emptyState
            } else {
                ScrollView {
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:220,maximum:420),spacing:16)],spacing:16) {
                        ForEach(model.clips) { clip in
                            Button { model.selected = clip } label: {
                                LibraryClipCard(clip:clip,repository:model.repository,selected:model.selected?.id == clip.id)
                            }.buttonStyle(GumpliCardButtonStyle())
                            .accessibilityLabel("\(clip.title), \(clip.type.rawValue), \(clip.sourceAppName ?? "saved clip")")
                            .contextMenu { clipMenu(clip) }
                        }
                    }.padding(20)
                    if model.hasMore {
                        Button("Load more") { Task { await model.refresh(append:true) } }
                            .padding(.bottom,20).disabled(model.isLoading)
                    }
                }
            }
            if model.isLoading { ProgressView().controlSize(.small).padding(8).accessibilityLabel("Loading clips") }
        }
        .background(.background)
        .disabled(model.isSaving)
        .tint(GumpliBrand.action)
        .animation(reduceMotion ? nil : GumpliMotion.response,value:model.feedbackSequence)
        .animation(reduceMotion ? nil : GumpliMotion.settle,value:model.notice != nil)
        .task(id:model.query) {
            do { try await Task.sleep(for:.milliseconds(80)); try Task.checkCancellation(); await model.refresh() }
            catch { }
        }
        .sheet(item:$draft) { ClipDraftSheet(draft:$0,model:model) }
        .confirmationDialog("Delete this clip everywhere?",isPresented:Binding(get:{toDelete != nil},set:{if !$0 {toDelete=nil}}),titleVisibility:.visible) {
            Button("Delete Everywhere",role:.destructive) {
                if let clip = toDelete { Task { await model.perform { try $0.deleteClip(clip.id) } } }
                toDelete = nil
            }
        } message: { Text("This removes the clip from History and every Pack on your synced devices.") }
    }
    private var header: some View {
        HStack(spacing:12) {
            GumpliMascot(size:42).modifier(GumpliStickReaction(trigger:model.successSequence))
            VStack(alignment:.leading,spacing:3) {
                Text(title).font(.system(.title,design:.rounded,weight:.bold)).contentTransition(.opacity)
                Text(model.query.packID == nil ? "Find the good stuff again." : "A collection for things you reuse.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            Button { draft = .init(kind:.newText,title:"New text clip",value:"") } label: { Image(systemName:"square.and.pencil") }
                .help("New text clip").accessibilityLabel("New text clip")
        }.padding(20)
    }
    private var filters: some View {
        VStack(spacing:10) {
            HStack {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary)
                TextField("Search your clips",text:$model.query.text).textFieldStyle(.plain)
                    .focused($searchFocused)
                    .accessibilityLabel("Search clips")
                if !model.query.text.isEmpty { Button { model.query.text = "" } label: {Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain).accessibilityLabel("Clear search") }
            }.padding(11).background(.quaternary.opacity(0.5),in:RoundedRectangle(cornerRadius:12))
                .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(searchFocused ? GumpliBrand.action.opacity(0.6) : .clear,lineWidth:1.5))
                .animation(reduceMotion ? nil : GumpliMotion.settle,value:searchFocused)
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:12) {
                    Menu {
                        Button("All types") { model.query.type = nil }
                        ForEach(ContentType.allCases,id:\.self) { type in Button(type.displayName) { model.query.type = type } }
                    } label: { Label(model.query.type?.displayName ?? "All types",systemImage:"line.3.horizontal.decrease") }
                    Menu {
                        Button("Any time") { model.query.since = nil }
                        Button("Today") { model.query.since = Calendar.current.startOfDay(for: .now) }
                        Button("Last 7 days") { model.query.since = Date().addingTimeInterval(-7*86_400) }
                        Button("Last 30 days") { model.query.since = Date().addingTimeInterval(-30*86_400) }
                    } label: { Label(model.query.since == nil ? "Any time" : "Recent",systemImage:"calendar") }
                    if !model.sources.isEmpty {
                        Menu {
                            Button("All apps") { model.query.sourceBundleID = nil }
                            ForEach(model.sources) { source in Button(source.label) { model.query.sourceBundleID = source.id } }
                        } label: { Label(model.sources.first { $0.id == model.query.sourceBundleID }?.label ?? "All apps",systemImage:"app") }
                    }
                    if !model.devices.isEmpty {
                        Menu {
                            Button("All devices") { model.query.deviceID = nil }
                            ForEach(model.devices) { device in Button(device.label) { model.query.deviceID = device.id } }
                        } label: { Label(model.devices.first { $0.id == model.query.deviceID }?.label ?? "All devices",systemImage:"laptopcomputer.and.iphone") }
                    }
                }.font(.caption).buttonStyle(.bordered)
            }
        }.padding(.horizontal,20).padding(.bottom,14)
    }
    private var emptyState: some View {
        VStack(spacing:16) {
            Spacer(); GumpliMascot(size:110)
            Text(model.query.text.isEmpty ? "Good things belong here." : "Nothing sticks to that search.")
                .font(.system(.title2,design:.rounded,weight:.bold))
            Text(model.query.text.isEmpty ? "Copy something on your Mac, import your clipboard, or save a clip into a Pack." : "Try a different word or clear your filters.")
                .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth:340)
            if !model.query.text.isEmpty || model.query.type != nil || model.query.since != nil {
                Button("Clear filters") { let pack = model.query.packID; model.query = .init(packID:pack) }
            }
            Spacer()
        }.frame(maxWidth:.infinity).padding(24)
    }
    @ViewBuilder private func clipMenu(_ clip: ClipRecord) -> some View {
        Button("Copy") { onCopy(clip,false) }
        if clip.text != nil { Button("Copy as Plain Text") { onCopy(clip,true) } }
        Menu("Save to Pack") {
            if model.packs.isEmpty { Button("Create a Pack first") {}.disabled(true) }
            ForEach(model.packs) { pack in Button(pack.name) { Task { await model.save(clip,to:pack) } } }
        }
        Button("Rename…") { draft = .init(kind:.rename(clip),title:"Rename clip",value:clip.title) }
        if let text = clip.text { Button("Edit a Copy…") { draft = .init(kind:.editCopy(clip),title:"Edit a copy",value:text) } }
        if let packID = model.query.packID {
            Button("Move Earlier in Pack") {Task {await model.perform {try $0.moveMembership(packID:packID,clipID:clip.id,by:-1)}}}
            Button("Move Later in Pack") {Task {await model.perform {try $0.moveMembership(packID:packID,clipID:clip.id,by:1)}}}
            Button("Remove from Pack") { Task { await model.perform { try $0.removeMembership(packID:packID,clipID:clip.id) } } }
        }
        Divider()
        Button("Delete Everywhere…",role:.destructive) { toDelete = clip }
    }
}

struct LibraryClipCard: View {
    let clip: ClipRecord
    let repository: LibraryRepository
    let selected: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Image(systemName:clip.type.symbol).foregroundStyle(GumpliBrand.plum)
                    .padding(8).background(GumpliBrand.mint.opacity(0.55),in:RoundedRectangle(cornerRadius:9))
                Text(clip.type.displayName.uppercased()).font(.system(size:10,weight:.bold,design:.rounded)).tracking(1).foregroundStyle(.secondary)
                Spacer()
                Image(systemName:"arrow.up.right").font(.caption).foregroundStyle(.tertiary)
            }
            Text(clip.title).font(.system(.headline,design:.rounded)).lineLimit(2).frame(maxWidth:.infinity,alignment:.leading)
            if clip.type == .image { ClipAssetImage(clip:clip,repository:repository).frame(height:95).clipped() }
            else if clip.type == .color {
                RoundedRectangle(cornerRadius:12).fill(Color.gumpliHex(clip.colorHex ?? "#F562A6")).frame(height:75)
            } else {
                Text(clip.type == .file ? "File reference · available on its original device" : clip.text ?? "")
                    .font(.callout).foregroundStyle(.secondary).lineLimit(4).frame(maxWidth:.infinity,minHeight:70,alignment:.topLeading)
            }
            Spacer(minLength:0)
            HStack {
                Text(clip.sourceAppName ?? (clip.deviceName.isEmpty ? "Saved clip" : clip.deviceName)).lineLimit(1)
                Spacer(); Text(clip.createdAt,style:.relative).lineLimit(1)
            }.font(.caption2).foregroundStyle(.secondary)
        }
        .padding(18).frame(maxWidth:.infinity,minHeight:235,maxHeight:255,alignment:.topLeading)
        .background(.background,in:RoundedRectangle(cornerRadius:22))
        .overlay(RoundedRectangle(cornerRadius:22).strokeBorder(selected ? GumpliBrand.pink : Color.primary.opacity(0.10),lineWidth:selected ? 2.5 : 1))
        .animation(reduceMotion ? nil : GumpliMotion.settle,value:selected)
        .shadow(color:GumpliBrand.plum.opacity(0.04),radius:10,y:4)
        .contentShape(RoundedRectangle(cornerRadius:22))
    }
}

public extension ContentType {
    var displayName: String {
        switch self { case .text: "Text"; case .richText: "Rich text"; case .link: "Link"; case .image: "Image"; case .file: "File"; case .color: "Color" }
    }
    var symbol: String {
        switch self { case .text: "text.alignleft"; case .richText: "doc.richtext"; case .link: "link"; case .image: "photo"; case .file: "doc"; case .color: "paintpalette" }
    }
}

public extension Color {
    static func gumpliHex(_ hex: String) -> Color {
        let value = UInt64(hex.trimmingCharacters(in:CharacterSet(charactersIn:"#")),radix:16) ?? 0xF562A6
        return Color(red:Double((value>>16)&255)/255,green:Double((value>>8)&255)/255,blue:Double(value&255)/255)
    }
}
