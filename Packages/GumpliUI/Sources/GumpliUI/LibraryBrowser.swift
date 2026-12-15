import SwiftUI
import GumpliCore

public struct LibraryBrowser: View {
    @Bindable var model: LibraryViewModel
    let onCopy: (ClipRecord,Bool)->Void
    @State private var draft: ClipDraft?
    @State private var deletingPack: PackRecord?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public init(model:LibraryViewModel,onCopy:@escaping (ClipRecord,Bool)->Void) { self.model=model; self.onCopy=onCopy }
    public var body: some View {
        NavigationSplitView {
            VStack(alignment:.leading,spacing:0) {
                HStack(spacing:9) {
                    GumpliMascot(size:40)
                    Text("gumpli").font(.system(size:26,weight:.heavy,design:.rounded))
                }.padding(20)
                List(selection:Binding<String?>(get:{model.query.packID?.uuidString ?? "history"},set:{value in
                    guard let value else{return}
                    model.query = .init(packID:UUID(uuidString:value))
                })) {
                    Label("History",systemImage:"clock").tag("history").padding(.vertical,5)
                    Section("Packs") {
                        ForEach(model.packs) { pack in
                            HStack { RoundedRectangle(cornerRadius:4).fill(Color.gumpliHex(pack.colorHex)).frame(width:17,height:21); Text(pack.name); Spacer() }
                                    .padding(.vertical,5)
                            .tag(pack.id.uuidString)
                            .contextMenu { packMenu(pack) }
                            .listRowBackground(model.query.packID == pack.id ? GumpliBrand.pink.opacity(0.15) : Color.clear)
                        }
                    }
                }.listStyle(.sidebar)
                Button { draft = .init(kind:.newPack,title:"New Pack",value:"") } label: { Label("New Pack",systemImage:"plus") }
                    .buttonStyle(.borderless).padding(.horizontal,20).padding(.vertical,10)
                VStack(alignment:.leading,spacing:6) {
                    Label(model.sync.isEnabled ? "Personal iCloud" : "On this device",systemImage:model.sync.isEnabled ? "icloud" : "internaldrive")
                        .font(.caption.weight(.semibold))
                    Text(model.sync.status).font(.caption2).foregroundStyle(.secondary).lineLimit(3)
                }.padding(20)
            }.navigationSplitViewColumnWidth(min:180,ideal:220,max:280)
        } content: {
            LibraryContent(model:model,onCopy:onCopy).navigationSplitViewColumnWidth(min:300,ideal:560)
        } detail: {
            if let clip=model.selected {
                ClipDetail(clip:clip,model:model,onCopy:onCopy).id(clip.id)
                    .transition(reduceMotion ? .identity : .opacity.combined(with:.offset(y:5)))
            }
            else {
                VStack(spacing:18) {
                    GumpliMascot(size:95)
                    Text("A little staying power.").font(.system(.title3,design:.rounded,weight:.bold))
                    Text("Select a clip to take a closer look.").foregroundStyle(.secondary).font(.callout)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).padding(20)
            }
        }
        .tint(GumpliBrand.action)
        .animation(reduceMotion ? nil : GumpliMotion.settle,value:model.selected?.id)
        .sheet(item:$draft) { ClipDraftSheet(draft:$0,model:model) }
        .confirmationDialog("Delete this Pack?",isPresented:Binding(get:{deletingPack != nil},set:{if !$0 {deletingPack=nil}}),titleVisibility:.visible) {
            Button("Delete Pack",role:.destructive) {
                if let pack=deletingPack { Task { await model.perform { try $0.deletePack(pack.id) }; model.query = .init() } }
                deletingPack=nil
            }
        } message: { Text("Clips stay in your library. Only the Pack is removed.") }
    }
    @ViewBuilder private func packMenu(_ pack:PackRecord)->some View {
        Button("Rename…") { draft = .init(kind:.renamePack(pack),title:"Rename Pack",value:pack.name) }
        Menu("Color") {
            ForEach(Array(GumpliBrand.palette.enumerated()),id:\.offset) { index,hex in
                Button(["Bubblegum","Mint","Lilac","Lemon","Sky"][index]) {
                    var copy=pack; copy.colorHex=hex; let changed=copy
                    Task { await model.perform { _ = try $0.savePack(changed) } }
                }
            }
        }
        Button("Move Up") { move(pack,by:-1) }
        Button("Move Down") { move(pack,by:1) }
        Button("Delete Pack…",role:.destructive) { deletingPack=pack }
    }
    private func move(_ pack:PackRecord,by offset:Int) {
        guard let index=model.packs.firstIndex(where:{$0.id==pack.id}) else { return }
        let target=min(model.packs.count-1,max(0,index+offset))
        guard target != index else { return }
        var ordered=model.packs; let item=ordered.remove(at:index); ordered.insert(item,at:target)
        let changed=ordered.enumerated().map { index,item in var copy=item;copy.position=Double(index);return copy }
        Task { await model.perform { repo in for pack in changed { _ = try repo.savePack(pack) } } }
    }
}
