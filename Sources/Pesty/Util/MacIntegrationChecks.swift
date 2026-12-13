import AppKit
import GumpliCore

@MainActor enum MacIntegrationChecks {
    static func run() {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent("GumpliMacChecks-"+UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:root)}
        var failures=0,passed=0
        func check(_ name:String,_ body:() throws->Bool) {
            do {guard try body() else{throw NSError(domain:"GumpliChecks",code:1)};passed+=1;print("PASS  "+name)}
            catch {failures+=1;print("FAIL  "+name+": "+error.localizedDescription)}
        }
        check("Capture, Pack membership, rename and reload use the same durable identity") {
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("membership"))
            let clip=ClipItem(type:.text,text:"Keep this useful message")
            store.addCaptured(clip)
            let first=store.addPinboard(name:"Home"),second=store.addPinboard(name:"Work")
            store.saveToPinboard(clip,boardID:first.id);store.saveToPinboard(clip,boardID:second.id)
            store.setTitle("Reusable message",for:clip);store.saveNow()
            let reopened=ClipboardStore(baseDirectory:root.appendingPathComponent("membership"))
            return reopened.persistenceError == nil && reopened.history.count==1 && reopened.pinboards.count==2
                && reopened.pinboards.allSatisfy{$0.items.first?.id==clip.id && $0.items.first?.customTitle=="Reusable message"}
        }
        check("Removing one Pack membership keeps the other and the clip") {
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("removal"))
            let clip=ClipItem(type:.text,text:"Shared")
            store.addCaptured(clip)
            let first=store.addPinboard(name:"One"),second=store.addPinboard(name:"Two")
            store.saveToPinboard(clip,boardID:first.id);store.saveToPinboard(clip,boardID:second.id)
            store.source = .pinboard(first.id);store.delete(clip);store.saveNow()
            let snapshot=try store.repository!.snapshot()
            return snapshot.clips.count==1 && snapshot.memberships.count==1 && snapshot.memberships.first?.packID==second.id
        }
        check("Delete Everywhere is durable across history and Packs") {
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("delete"))
            let clip=ClipItem(type:.text,text:"Remove everywhere")
            store.addCaptured(clip);let pack=store.addPinboard(name:"Saved");store.saveToPinboard(clip,boardID:pack.id)
            store.deleteEverywhere(clip);store.saveNow()
            let snapshot=try store.repository!.snapshot()
            return snapshot.clips.isEmpty && snapshot.memberships.isEmpty
        }
        check("Undo restores a fresh identity after a durable tombstone") {
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("undo"))
            let clip=ClipItem(type:.text,text:"Recover me")
            store.addCaptured(clip);store.saveNow();store.source = .history;store.delete(clip);store.saveNow()
            guard store.undoLastDelete() else{return false}
            store.saveNow()
            let snapshot=try store.repository!.snapshot()
            return store.persistenceError == nil && snapshot.clips.count==1 && snapshot.clips.first?.text==clip.text && snapshot.clips.first?.id != clip.id
        }
        check("Mixed-content composition preserves selection order and separation") {
            let one=ClipItem(type:.text,text:"one"),image=ClipItem(type:.image,imageFileName:"missing.png"),two=ClipItem(type:.text,text:"two")
            let steps=ClipComposer.steps(for:[one,image,two],format:.original)
            return steps.count==3 && steps[0].text=="one\n" && steps[1].type == .image && steps[2].text=="\ntwo"
        }
        check("Tray stays inside a small display with a floating margin") {
            let screen=CGRect(x:-800,y:50,width:800,height:600)
            let frame=BarResizeGeometry.panelFrame(for:430,in:screen)
            return screen.contains(frame) && frame.width<screen.width && frame.minY>screen.minY
        }
        check("Corrupt storage surfaces a recovery state without replacement") {
            let directory=root.appendingPathComponent("corrupt")
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
            let url=directory.appendingPathComponent("library.sqlite"),bytes=Data("not a database".utf8)
            try bytes.write(to:url)
            let store=ClipboardStore(baseDirectory:directory)
            let preserved=try Data(contentsOf:url)
            return store.repository == nil && store.persistenceError != nil && preserved==bytes
        }
        print("\n\(passed) Mac checks passed; \(failures) failed.")
        if failures>0 {exit(1)}
    }
}
