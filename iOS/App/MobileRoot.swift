import SwiftUI
import GumpliCore
import GumpliUI

private enum MobileRoute:Identifiable {
    case settings,detail(ClipRecord,LibraryViewModel)
    var id:String {switch self {case .settings:"settings";case .detail(let clip,_):clip.id.uuidString}}
}

struct MobileRoot:View {
    let session:MobileSession
    @Bindable var history:LibraryViewModel
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var route:MobileRoute?
    var body:some View {
        Group {
            if sizeClass == .regular {
                LibraryBrowser(model:history) {clip,plain in session.copy(clip,plain:plain,model:history)}
                    .toolbar {ToolbarItemGroup {importControl;settingsButton}}
            } else {
                TabView {
                    NavigationStack {
                        LibraryContent(model:history) {clip,plain in session.copy(clip,plain:plain,model:history)}
                            .navigationTitle("Gumpli").navigationBarTitleDisplayMode(.inline)
                            .toolbar {ToolbarItem(placement:.topBarTrailing) {importControl}}
                    }.tabItem {Label("History",systemImage:"clock")}
                    if let packs=session.packs {
                        NavigationStack {MobilePacks(model:packs,session:session)}
                            .tabItem {Label("Packs",systemImage:"square.stack.3d.up")}
                    }
                    if let search=session.search {
                        NavigationStack {LibraryContent(model:search) {clip,plain in session.copy(clip,plain:plain,model:search)}.navigationTitle("Search")}
                            .tabItem {Label("Search",systemImage:"magnifyingglass")}
                    }
                    NavigationStack {MobileSettings(session:session)}.tabItem {Label("Settings",systemImage:"gearshape")}
                }
            }
        }
        .sheet(item:$route) {route in
            NavigationStack {
                switch route {
                case .settings:MobileSettings(session:session)
                case .detail(let clip,let model):ClipDetail(clip:clip,model:model) {clip,plain in session.copy(clip,plain:plain,model:model)}.navigationTitle("Clip")
                }
            }.presentationDragIndicator(.visible)
        }
        .onChange(of:history.selected) {_,clip in if sizeClass != .regular,let clip {route = .detail(clip,history)}}
        .onChange(of:session.search?.selected) {_,clip in if let clip,let model=session.search {route = .detail(clip,model)}}
        .onChange(of:session.packs?.selected) {_,clip in if let clip,let model=session.packs {route = .detail(clip,model)}}
    }
    private var importControl:some View {
        ImportClipboardControl {providers in Task {await session.importProviders(providers)}}
            .frame(width:96,height:36).accessibilityLabel("Import Clipboard")
    }
    private var settingsButton:some View {
        Button {route = .settings} label:{Image(systemName:"gearshape")}.accessibilityLabel("Settings")
    }
}

private struct MobilePacks:View {
    @Bindable var model:LibraryViewModel
    let session:MobileSession
    @State private var newPack=false
    @State private var packName=""
    @State private var editing:PackRecord?
    @State private var deleting:PackRecord?
    var body:some View {
        List {
            if model.packs.isEmpty {
                VStack(spacing:12) {GumpliMascot(size:80);Text("Keep the things you reuse.").font(.headline);Text("Packs are collections of saved clips.").font(.callout).foregroundStyle(.secondary)}.frame(maxWidth:.infinity).padding()
            }
            ForEach(model.packs) {pack in
                NavigationLink {
                    LibraryContent(model:model) {clip,plain in session.copy(clip,plain:plain,model:model)}
                        .onAppear {model.query = .init(packID:pack.id)}
                } label:{Label {Text(pack.name)} icon:{Image(systemName:"square.stack.fill").foregroundStyle(Color.gumpliHex(pack.colorHex))}}
                .contextMenu {
                    Button("Rename") {editing=pack;packName=pack.name;newPack=true}
                    Menu("Color") {
                        ForEach(Array(GumpliBrand.palette.enumerated()),id:\.offset) {index,hex in
                            Button(["Bubblegum","Mint","Lilac","Lemon","Sky"][index]) {
                                var copy=pack;copy.colorHex=hex;let changed=copy
                                Task {await model.perform {_ = try $0.savePack(changed)}}
                            }
                        }
                    }
                    Button("Move Up") {move(pack,by:-1)}
                    Button("Move Down") {move(pack,by:1)}
                    Button("Delete Pack…",role:.destructive) {deleting=pack}
                }
            }
        }
        .navigationTitle("Packs")
        .toolbar {Button {editing=nil;packName="";newPack=true} label:{Image(systemName:"plus")}.accessibilityLabel("New Pack")}
        .alert(editing == nil ? "New Pack" : "Rename Pack",isPresented:$newPack) {
            TextField("Pack name",text:$packName)
            Button("Save") {
                if var pack=editing {pack.name=packName;let changed=pack;Task {await model.perform {_ = try $0.savePack(changed)}}}
                else {Task {await model.createPack(name:packName)}}
            }
            Button("Cancel",role:.cancel){}
        }
        .confirmationDialog("Delete Pack?",isPresented:Binding(get:{deleting != nil},set:{if !$0 {deleting=nil}}),titleVisibility:.visible) {
            Button("Delete Pack",role:.destructive) {if let pack=deleting {Task {await model.perform {try $0.deletePack(pack.id)}}};deleting=nil}
        } message:{Text("Clips stay in your library. Only the Pack is removed.")}
        .task {await model.refresh()}
    }
    private func move(_ pack:PackRecord,by offset:Int) {
        guard let index=model.packs.firstIndex(where:{$0.id==pack.id}) else{return}
        let target=min(model.packs.count-1,max(0,index+offset))
        guard target != index else{return}
        var ordered=model.packs;let item=ordered.remove(at:index);ordered.insert(item,at:target)
        let changed=ordered.enumerated().map {index,item in var copy=item;copy.position=Double(index);return copy}
        Task {await model.perform {repo in for pack in changed {_ = try repo.savePack(pack)}}}
    }
}
