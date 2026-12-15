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
        func source()->ClipboardSource {ClipboardSource(bundleID:"dev.gumpli.checks",name:"Gumpli Checks",previousBundleID:nil)}
        func board()->NSPasteboard {NSPasteboard(name:.init("dev.gumpli.checks."+UUID().uuidString))}
        check("Text and links capture from a private pasteboard and survive reopen") {
            let pb=board();defer{pb.releaseGlobally()}
            let directory=root.appendingPathComponent("capture-text")
            let store=ClipboardStore(baseDirectory:directory)
            let monitor=ClipboardMonitor(pasteboard:pb,store:store,sourceProvider:source)
            pb.clearContents();pb.setString("A real pasteboard text fixture",forType:.string);monitor.poll()
            pb.clearContents();pb.setString("https://example.com/gumpli-test",forType:.string);monitor.poll();store.saveNow()
            let reopened=ClipboardStore(baseDirectory:directory)
            return reopened.history.count==2 && reopened.history.first?.type == .link
                && reopened.history.last?.text=="A real pasteboard text fixture"
        }
        check("Rich text captures both representations and plain copy leaves the original intact") {
            let pb=board(),destination=board();defer{pb.releaseGlobally();destination.releaseGlobally()}
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("capture-rich"))
            let monitor=ClipboardMonitor(pasteboard:pb,store:store,sourceProvider:source)
            let text=NSAttributedString(string:"Bold fixture",attributes:[.font:NSFont.boldSystemFont(ofSize:14)])
            let rtf=text.rtf(from:NSRange(location:0,length:text.length))!
            pb.declareTypes([.string,.rtf],owner:nil);pb.setString(text.string,forType:.string);pb.setData(rtf,forType:.rtf)
            monitor.poll();store.saveNow()
            guard let item=store.history.first,item.type == .richText,item.rtfData==rtf else{return false}
            PasteService.copy(item,format:.plainText,to:destination)
            return destination.string(forType:.string)==text.string && destination.data(forType:.rtf)==nil && item.rtfData==rtf
        }
        check("Images commit their original bytes only after a stable clipboard generation") {
            let pb=board();defer{pb.releaseGlobally()}
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("capture-image"))
            let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,
                hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
            bitmap.setColor(.systemPink,atX:0,y:0)
            let bytes=bitmap.representation(using:.png,properties:[:])!
            var replaceDuringRead=true
            let monitor=ClipboardMonitor(pasteboard:pb,store:store,sourceProvider:{
                if replaceDuringRead {replaceDuringRead=false;pb.clearContents();pb.setData(bytes,forType:.png)}
                return source()
            })
            pb.clearContents();pb.setData(bytes,forType:.png);monitor.poll()
            let files=try FileManager.default.contentsOfDirectory(atPath:store.dataDirectory.appendingPathComponent("images").path)
            guard store.history.isEmpty,files.isEmpty else{return false}
            monitor.poll();store.saveNow()
            guard let item=store.history.first,let name=item.imageFileName else{return false}
            let stored=try store.repository!.assets.data(for:name)
            return item.type == .image && stored==bytes
        }
        check("Multiple file references capture and copy without losing their order") {
            let pb=board(),destination=board();defer{pb.releaseGlobally();destination.releaseGlobally()}
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("capture-files"))
            let monitor=ClipboardMonitor(pasteboard:pb,store:store,sourceProvider:source)
            let urls=[root.appendingPathComponent("one.txt"),root.appendingPathComponent("two.txt")]
            for url in urls {try Data("fixture".utf8).write(to:url)}
            pb.clearContents();pb.writeObjects(urls as [NSURL]);monitor.poll();store.saveNow()
            guard let item=store.history.first,item.type == .file,item.fileURLs==urls.map(\.absoluteString) else{return false}
            PasteService.copy(item,to:destination)
            let copied=destination.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL]
            return copied==urls
        }
        check("Concealed and custom clipboard types never enter storage") {
            let pb=board();defer{pb.releaseGlobally()}
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("capture-private"))
            let monitor=ClipboardMonitor(pasteboard:pb,store:store,sourceProvider:source)
            pb.declareTypes([.string,.init("org.nspasteboard.ConcealedType")],owner:nil)
            pb.setString("synthetic private fixture",forType:.string);pb.setData(Data(),forType:.init("org.nspasteboard.ConcealedType"));monitor.poll()
            let old=Settings.shared.ignoredPasteboardTypes
            defer{Settings.shared.ignoredPasteboardTypes=old}
            Settings.shared.ignoredPasteboardTypes=["dev.gumpli.private-fixture"]
            pb.declareTypes([.string,.init("dev.gumpli.private-fixture")],owner:nil)
            pb.setString("synthetic custom fixture",forType:.string);pb.setData(Data(),forType:.init("dev.gumpli.private-fixture"));monitor.poll();store.saveNow()
            let saved=try store.repository!.snapshot()
            return store.history.isEmpty && saved.clips.isEmpty
        }
        check("Excluded source apps are filtered before any image is written") {
            let pb=board();defer{pb.releaseGlobally()}
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("capture-excluded"))
            let excluded="dev.gumpli.checks.excluded"
            Settings.shared.addIgnoredSourceApp(excluded);defer{Settings.shared.removeIgnoredSourceApp(excluded)}
            let monitor=ClipboardMonitor(pasteboard:pb,store:store,sourceProvider:{.init(bundleID:excluded,name:"Excluded",previousBundleID:nil)})
            pb.clearContents();pb.setData(Data([1,2,3]),forType:.png);monitor.poll();store.saveNow()
            let files=try FileManager.default.contentsOfDirectory(atPath:store.dataDirectory.appendingPathComponent("images").path)
            return files.isEmpty && store.history.isEmpty
        }
        check("Pause, own-write suppression and Ignore Next Copy resume correctly") {
            let pb=board();defer{pb.releaseGlobally()}
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("capture-controls"))
            let monitor=ClipboardMonitor(pasteboard:pb,store:store,sourceProvider:source)
            monitor.togglePause();pb.clearContents();pb.setString("paused",forType:.string);monitor.poll()
            monitor.togglePause();monitor.poll()
            pb.clearContents();pb.setString("own write",forType:.string);monitor.suppressUntilChangeCount=pb.changeCount;monitor.poll()
            monitor.ignoreNextCopy();pb.clearContents();pb.setString("skip once",forType:.string);monitor.poll()
            guard !monitor.ignoresNextCopy,store.history.isEmpty else{return false}
            pb.clearContents();pb.setString("capture resumes",forType:.string);monitor.poll();store.saveNow()
            return store.history.count==1 && store.history.first?.text=="capture resumes"
        }
        check("Capture status follows lifecycle and updates only for captured content") {
            let pb=board();defer{pb.releaseGlobally()}
            let store=ClipboardStore(baseDirectory:root.appendingPathComponent("capture-status"))
            let monitor=ClipboardMonitor(pasteboard:pb,store:store,sourceProvider:source)
            guard !monitor.isRunning,monitor.lastCapturedAt == nil else{return false}
            pb.clearContents();pb.setString("Copied before capture started",forType:.string)
            monitor.start();defer{monitor.stop()}
            monitor.poll()
            guard monitor.isRunning,store.history.isEmpty else{return false}
            monitor.togglePause();pb.clearContents();pb.setString("Not captured",forType:.string);monitor.poll()
            guard monitor.lastCapturedAt == nil else{return false}
            monitor.togglePause();pb.clearContents();pb.setString("Captured",forType:.string);monitor.poll()
            guard monitor.lastCapturedAt != nil else{return false}
            monitor.stop()
            return !monitor.isRunning && store.history.first?.text == "Captured"
        }
        check("Preview handoff waits for exit and bounds a cancelled quit") {
            let child=Process();child.executableURL=URL(fileURLWithPath:"/bin/sleep");child.arguments=["0.15"]
            try child.run()
            guard PreviewHandoff.waitForExit(of:child.processIdentifier,timeout:2) else{return false}
            child.waitUntilExit()
            let slow=Process();slow.executableURL=URL(fileURLWithPath:"/bin/sleep");slow.arguments=["5"]
            try slow.run();defer{if slow.isRunning {slow.terminate();slow.waitUntilExit()}}
            return !PreviewHandoff.waitForExit(of:slow.processIdentifier,timeout:0.05)
                && !PreviewHandoff.waitForExit(of:getpid(),timeout:0.05)
        }
        print("\n\(passed) Mac checks passed; \(failures) failed.")
        if failures>0 {exit(1)}
    }
}
