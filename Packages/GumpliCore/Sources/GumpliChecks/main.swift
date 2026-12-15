import Foundation
import GumpliCore
import Darwin
import CoreGraphics
import ImageIO

// Executable integration checks also run with Command Line Tools, which do not
// ship XCTest. Full-Xcode CI runs the XCTest suite separately.
@main struct GumpliChecks {
    static func main() async throws {
        if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--crash-writer" {
            let repository = try LibraryRepository(directory: URL(fileURLWithPath: CommandLine.arguments[2]))
            try repository.saveClip(ClipRecord(id: UUID(uuidString: CommandLine.arguments[3])!, type: .text, text: "Committed before forced termination"))
            _exit(0) // Do not close SQLite or run Swift destructors.
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("GumpliChecks-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var passed = 0, failed = 0
        func repository(_ label: String, device: String? = nil) throws -> LibraryRepository {
            try LibraryRepository(directory: root.appendingPathComponent(label), deviceID: device)
        }
        func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
            if try !condition() { throw CheckFailure(message: message) }
        }
        func run(_ label: String, _ body: () throws -> Void) {
            do { try body(); passed += 1; print("PASS  " + label) }
            catch { failed += 1; print("FAIL  " + label + ": " + error.localizedDescription) }
        }
        func runAsync(_ label: String, _ body: () async throws -> Void) async {
            do { try await body(); passed += 1; print("PASS  " + label) }
            catch { failed += 1; print("FAIL  " + label + ": " + error.localizedDescription) }
        }

        run("Committed clip survives process termination without cleanup") {
            let directory = root.appendingPathComponent("crash"), id = UUID()
            let child = Process()
            child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            child.arguments = ["--crash-writer", directory.path, id.uuidString]
            try child.run(); child.waitUntilExit()
            try expect(child.terminationStatus == 0, "Child could not commit")
            try expect(repository("crash").search(.init()).first?.id == id, "Committed clip was lost")
        }
        run("Search is indexed, accent-insensitive, prefix-safe, and filtered") {
            let repo = try repository("search")
            try repo.saveClip(ClipRecord(type: .text, text: "Café travel reservation", sourceBundleID: "mail", deviceID: "phone"))
            try repo.saveClip(ClipRecord(type: .link, text: "https://example.com/travel", sourceBundleID: "safari", deviceID: "mac"))
            try expect(repo.search(.init(text: "cafe trav", type: .text, sourceBundleID: "mail", deviceID: "phone")).count == 1, "FTS or filters failed")
            try expect(repo.search(.init(text: "\" OR * --")).isEmpty, "Query syntax was interpreted as SQL")
            try expect(repo.search(.init(since: Date().addingTimeInterval(60))).isEmpty, "Date filter failed")
            try expect(repo.search(.init(limit: 1, offset: 1)).count == 1, "Pagination failed")
        }
        run("One clip belongs to multiple Packs without copies") {
            let repo = try repository("packs"), clip = ClipRecord(type: .text, text: "Shared identity")
            let first = PackRecord(name: "Home"), second = PackRecord(name: "Work")
            try repo.saveClip(clip); try repo.savePack(first); try repo.savePack(second)
            try repo.saveMembership(.init(packID: first.id, clipID: clip.id))
            try repo.saveMembership(.init(packID: second.id, clipID: clip.id))
            try repo.removeMembership(packID: first.id, clipID: clip.id)
            try expect(repo.search(.init(packID: first.id)).isEmpty, "Membership was not removed")
            try expect(repo.search(.init(packID: second.id)).first?.id == clip.id, "Other Pack lost its clip")
            try expect(repo.snapshot().clips.count == 1, "Saving created a duplicate")
            try repo.deletePack(second.id)
            try expect(repo.search(.init()).first?.id == clip.id, "Deleting a Pack deleted the clip")
        }
        run("Retention protects saved clips and Forever has no hidden cap") {
            let repo = try repository("retention")
            let old = Date().addingTimeInterval(-90 * 86_400)
            let kept = ClipRecord(type: .text, text: "Keep", createdAt: old)
            let expired = ClipRecord(type: .text, text: "Expire", createdAt: old)
            let pack = PackRecord(name: "Important")
            try repo.saveClip(kept); try repo.saveClip(expired); try repo.savePack(pack)
            try repo.saveMembership(.init(packID: pack.id, clipID: kept.id))
            try expect(repo.retentionCandidates(.init(days: 30)).map(\.id) == [expired.id], "Saved clip was selected for expiration")
            try expect(repo.applyRetention(.init(days: 30)) == 1, "Incorrect expiration count")
            try expect(repo.search(.init(packID: pack.id)).first?.id == kept.id, "Saved content was expired")
            try expect(repo.retentionCandidates(.init(days: 0)).isEmpty, "Forever pruned history")
        }
        run("Delete Everywhere removes memberships and prevents resurrection") {
            let repo = try repository("deletion"), clip = ClipRecord(type: .text, text: "Delete")
            let stale = try repo.saveClip(clip), pack = PackRecord(name: "Saved")
            try repo.savePack(pack); try repo.saveMembership(.init(packID: pack.id, clipID: clip.id))
            try repo.deleteClip(clip.id); try repo.merge([stale])
            try expect(repo.snapshot().clips.isEmpty, "Deleted content returned")
            try expect(repo.snapshot().memberships.isEmpty, "Membership survived Delete Everywhere")
            let tombstone = try repo.envelope(named: stale.name)
            try expect(tombstone?.deleted == true && tombstone?.payload == nil, "Tombstone retained private payload")
        }
        run("Concurrent text edits preserve a deterministic recovered version") {
            let left = try repository("conflict-left", device: "left"), right = try repository("conflict-right", device: "right")
            var clip = ClipRecord(type: .text, text: "Original")
            let baseline = try left.saveClip(clip); try right.merge([baseline]); try left.acknowledge([baseline])
            clip.text = "Left edit"; let a = try left.saveClip(clip)
            clip.text = "Right edit"; let b = try right.saveClip(clip)
            try left.merge([b]); try right.merge([a]); try left.merge([b])
            let leftText = Set(try left.snapshot().clips.compactMap(\.text))
            let rightText = Set(try right.snapshot().clips.compactMap(\.text))
            try expect(leftText == Set(["Left edit", "Right edit"]) && leftText == rightText, "A concurrent edit was discarded")
            try expect(left.snapshot().clips.count == 2, "Replaying a conflict duplicated recovery")
        }
        run("Acknowledging an upload cannot clear a newer pending edit") {
            let repo = try repository("outbox"); var clip = ClipRecord(type: .text, text: "First")
            let first = try repo.saveClip(clip); clip.text = "Second"; _ = try repo.saveClip(clip)
            try repo.acknowledge([first])
            try expect(repo.pendingChanges().count == 1, "Newer change was acknowledged by an old upload")
        }
        run("A malformed sync batch rolls back all writes") {
            let repo = try repository("rollback")
            let clip = ClipRecord(type: .text, text: "Must roll back")
            let valid = SyncEnvelope(name: LibraryRepository.name(.clip, clip.id.uuidString), kind: .clip,
                revision: .init(counter: 1, author: "remote"), payload: try CanonicalJSON.encode(clip))
            let invalid = SyncEnvelope(name: "clip_invalid", kind: .clip, revision: .init(counter: 2, author: "remote"), payload: Data("broken".utf8))
            do { try repo.merge([valid, invalid]); throw CheckFailure(message: "Malformed batch was accepted") }
            catch is DecodingError { }
            try expect(repo.snapshot().clips.isEmpty, "Partial batch was committed")
        }
        run("Rich representations are not deduplicated by plain text") {
            let plain = ClipRecord(type: .text, text: "Same")
            let rich = ClipRecord(type: .richText, text: "Same", rtfData: Data("RTF".utf8))
            try expect(plain.contentHash != rich.contentHash, "Rich data was ignored")
        }
        run("Portable archive restores content, assets, and memberships idempotently") {
            let source = try repository("archive-source"), destination = try repository("archive-dest")
            let image = Data([0x89,0x50,0x4E,0x47]), name = try source.assets.put(image)
            let clip = ClipRecord(type: .image, imageFileName: name, imageHash: StableID.digest(image))
            let pack = PackRecord(name: "Pictures")
            try source.saveClip(clip); try source.savePack(pack)
            try source.saveMembership(.init(packID: pack.id, clipID: clip.id, position: 7))
            let url = root.appendingPathComponent("roundtrip.gumpli")
            try LibraryArchive.export(from: source, to: url)
            try expect(LibraryArchive.restore(from: url, into: destination).imported == 1, "Archive clip was not restored")
            try expect(LibraryArchive.restore(from: url, into: destination).imported == 0, "Archive import was not idempotent")
            try expect(destination.search(.init(packID: pack.id)).first?.id == clip.id, "Pack membership was lost")
            try expect(destination.assets.data(for: name) == image, "Image bytes changed")
        }
        run("Untrusted archive paths are rejected before importing records") {
            let repo = try repository("unsafe")
            let bad = root.appendingPathComponent("unsafe.gumpli")
            let json: [String: Any] = ["format": "Gumpli", "version": 1,
                "library": ["clips": [], "packs": [], "memberships": [], "retention": ["days": 30]],
                "assets": ["../outside.png": Data([1]).base64EncodedString()]]
            try JSONSerialization.data(withJSONObject: json).write(to: bad)
            do { _ = try LibraryArchive.restore(from: bad, into: repo); throw CheckFailure(message: "Traversal was accepted") }
            catch LibraryFailure.invalidArchive { }
            try expect(repo.snapshot().clips.isEmpty, "Unsafe archive changed library")
        }
        run("Pesty import preserves original dates and distinct pinboard copies") {
            let source = root.appendingPathComponent("legacy")
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            let id = UUID(), packID = UUID(), date = Date().addingTimeInterval(-7200)
            let clip: [String: Any] = ["id":id.uuidString,"type":"text","text":"History original","fileURLs":[],"createdAt":date.timeIntervalSinceReferenceDate]
            var other = clip; other["text"] = "Independent pinboard edit"
            let json: [String: Any] = ["history":[clip],"pinboards":[["id":packID.uuidString,"name":"Legacy","colorHex":"#F562A6","items":[other]]]]
            let data = try JSONSerialization.data(withJSONObject: json)
            try data.write(to: source.appendingPathComponent("store.json"))
            let repo = try repository("legacy-dest")
            try expect(PestyImporter.importLibrary(at: source, into: repo).imported == 2, "Independent copies were merged")
            try expect(PestyImporter.importLibrary(at: source, into: repo).imported == 0, "Reimport created duplicates")
            try expect(repo.search(.init()).first?.createdAt == date, "Date epoch changed")
            try expect(Data(contentsOf: source.appendingPathComponent("store.json")) == data, "Source library was modified")
        }
        run("Damaged database is preserved and fails visibly") {
            let directory = root.appendingPathComponent("corrupt")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let bytes = Data("This is not SQLite".utf8), url = directory.appendingPathComponent("library.sqlite")
            try bytes.write(to: url)
            do { _ = try LibraryRepository(directory: directory); throw CheckFailure(message: "Corrupt database was silently opened") }
            catch is CheckFailure { throw CheckFailure(message: "Corrupt database was silently opened") }
            catch { }
            try expect(Data(contentsOf: url) == bytes, "Original database was replaced")
        }
        run("Independent share inbox entries survive retries and a malformed neighbour") {
            let repo = try repository("inbox"), clip = ClipRecord(type: .text, text: "Shared safely")
            try ShareInbox.publish(clip, at: repo.directory)
            let bad = repo.directory.appendingPathComponent("Inbox/bad.json")
            try Data("invalid".utf8).write(to: bad)
            do { _ = try ShareInbox.drain(at: repo.directory, into: repo) }
            catch LibraryFailure.unavailable { }
            try expect(repo.search(.init()).first?.id == clip.id, "Malformed neighbour hid valid share")
            try ShareInbox.publish(clip, at: repo.directory)
            try expect(ShareInbox.drain(at: repo.directory, into: repo) == 0, "Retry duplicated a share")
        }
        run("Restoring an empty library preserves Forever retention") {
            let source=try repository("policy-source"),destination=try repository("policy-dest")
            try source.setRetention(.init(days:0))
            try source.saveClip(.init(type:.text,text:"Old but intentionally retained",createdAt:Date(timeIntervalSince1970:1)))
            let url=root.appendingPathComponent("forever.gumpli")
            try LibraryArchive.export(from:source,to:url)
            _ = try LibraryArchive.restore(from:url,into:destination)
            try expect(destination.retention().days==0,"Backup retention was replaced by a destructive default")
            try expect(destination.retentionCandidates(destination.retention()).isEmpty,"Restored history would be expired")
        }
        run("Removing a Pack-only clip's last membership makes it findable in History") {
            let repo=try repository("saved-only")
            let clip=ClipRecord(type:.text,text:"Saved outside History",inHistory:false),pack=PackRecord(name:"Saved")
            try repo.saveClip(clip);try repo.savePack(pack)
            try repo.saveMembership(.init(packID:pack.id,clipID:clip.id))
            try expect(repo.search(.init(text:"outside")).first?.id==clip.id,"Global search missed saved content")
            try repo.deletePack(pack.id)
            try expect(repo.search(.init()).first?.id==clip.id,"Deleting the Pack hid its content")
        }
        run("Unreferenced assets respect the Undo grace period and pending shares") {
            let repo=try repository("garbage"),now=Date()
            let orphan=try repo.assets.put(Data([1,2,3]))
            try expect(repo.collectUnusedAssets(now:now)==0,"Unused asset was deleted without a grace period")
            try expect(repo.collectUnusedAssets(now:now.addingTimeInterval(299))==0,"Undo grace period was shortened")
            try expect(repo.collectUnusedAssets(now:now.addingTimeInterval(301))==1,"Unused asset was not collected")
            try expect(!FileManager.default.fileExists(atPath:repo.assets.url(for:orphan).path),"Collected bytes remain")
            let shared=try repo.assets.put(Data([4,5,6]))
            try ShareInbox.publish(.init(type:.image,imageFileName:shared),at:repo.directory)
            _ = try repo.collectUnusedAssets(now:now.addingTimeInterval(600))
            _ = try repo.collectUnusedAssets(now:now.addingTimeInterval(1200))
            try expect(FileManager.default.fileExists(atPath:repo.assets.url(for:shared).path),"Pending share lost its image")
        }
        run("Capture policy excludes protected and custom types before reading payloads") {
            try expect(!CapturePolicy.allows(types:["org.nspasteboard.ConcealedType"],sourceIDs:[],excludedApps:[],ignoredTypes:[],ignoreGenerated:false),"Concealed copy was allowed")
            try expect(!CapturePolicy.allows(types:["dev.gumpli.private"],sourceIDs:[],excludedApps:[],ignoredTypes:["dev.gumpli.private"],ignoreGenerated:false),"Custom exclusion was ignored")
            try expect(!CapturePolicy.allows(types:[],sourceIDs:["private.app"],excludedApps:["private.app"],ignoredTypes:[],ignoreGenerated:false),"Source-app exclusion was ignored")
            try expect(CapturePolicy.allows(types:["public.utf8-plain-text"],sourceIDs:["safe.app"],excludedApps:[],ignoredTypes:[],ignoreGenerated:true),"Ordinary text was blocked")
        }
        run("Creating in a Pack commits the clip and membership together") {
            let repo = try repository("create-in-pack"), pack = PackRecord(name:"New clips")
            try repo.savePack(pack)
            let clip = ClipRecord(type:.text,text:"Created here")
            try repo.saveClip(clip,inPack:pack.id)
            let reopened = try repository("create-in-pack")
            try expect(reopened.search(.init(packID:pack.id)).first?.id == clip.id,"Clip was not saved in its destination")
            let orphan = ClipRecord(type:.text,text:"Must not survive")
            do { try repo.saveClip(orphan,inPack:UUID()); throw CheckFailure(message:"Missing Pack was accepted") }
            catch LibraryFailure.deletedItem { }
            try expect(repo.snapshot().clips.count == 1,"Failed creation left an orphan clip")
            try repo.deletePack(pack.id)
            do { try repo.saveClip(orphan,inPack:pack.id); throw CheckFailure(message:"Deleted Pack was accepted") }
            catch LibraryFailure.deletedItem { }
            try expect(repo.snapshot().clips.count == 1,"Deleted destination left an orphan clip")
        }
        let previewURL = root.appendingPathComponent("large-preview.jpg")
        run("A 12-megapixel image decodes bounded previews without changing the original") {
            guard let context = CGContext(data:nil,width:4000,height:3000,bitsPerComponent:8,bytesPerRow:0,
                                          space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
                  let destination = CGImageDestinationCreateWithURL(previewURL as CFURL,"public.jpeg" as CFString,1,nil) else {
                throw CheckFailure(message:"Fixture could not be created")
            }
            context.setFillColor(CGColor(red:0.95,green:0.3,blue:0.6,alpha:1))
            context.fill(CGRect(x:0,y:0,width:4000,height:3000))
            guard let fixture = context.makeImage() else {throw CheckFailure(message:"Fixture has no pixels")}
            CGImageDestinationAddImage(destination,fixture,nil)
            try expect(CGImageDestinationFinalize(destination),"Fixture could not be written")
            let original = try Data(contentsOf:previewURL)
            let start = Date()
            for bound in [512,1600] {
                let image = try ImagePreviewDecoder.decode(at:previewURL,maxPixelSize:bound)
                try expect(image.width <= bound && image.height <= bound,"Preview exceeded its pixel budget")
                try expect(abs(Double(image.width)/Double(image.height) - 4.0/3.0) < 0.01,"Aspect ratio changed")
                try expect(image.bytesPerRow * image.height <= bound * bound * 4,"Decoded pixels exceeded their memory budget")
            }
            try expect(Data(contentsOf:previewURL) == original,"Preview changed the source asset")
            print(String(format:"      12 MP → 512/1600 px previews in %.2f s",Date().timeIntervalSince(start)))
        }
        run("Missing and corrupt image previews fail visibly") {
            for url in [root.appendingPathComponent("missing.jpg"),root.appendingPathComponent("broken.jpg")] {
                if url.lastPathComponent == "broken.jpg" {try Data([1,2,3]).write(to:url)}
                do { _ = try ImagePreviewDecoder.decode(at:url,maxPixelSize:512); throw CheckFailure(message:"Invalid image was accepted") }
                catch LibraryFailure.unavailable { }
            }
        }
        await runAsync("Decoded image cache evicts within its byte budget and retries late assets") {
            let repo = try repository("preview-cache"), cache = ImagePreviewCache(byteLimit:512*1024)
            let data = try Data(contentsOf:previewURL), name = try repo.assets.put(data,extension:"jpg")
            for bound in [512,400,320,256,512] {
                let image = try await cache.image(named:name,assets:repo.assets,maxPixelSize:bound)
                try expect(image.width <= bound,"Cache returned the wrong preview size")
                let bytes = await cache.cachedByteCount
                try expect(bytes <= 512*1024,"Cache exceeded its decoded-byte limit")
            }
            do { _ = try await cache.image(named:"arriving.jpg",assets:repo.assets,maxPixelSize:512); throw CheckFailure(message:"Missing asset appeared loaded") }
            catch is CheckFailure {throw CheckFailure(message:"Missing asset appeared loaded")}
            catch { }
            try repo.assets.write(data,named:"arriving.jpg")
            let arrived = try await cache.image(named:"arriving.jpg",assets:repo.assets,maxPixelSize:512)
            try expect(arrived.width == 512,"A failed preview could not retry when the asset arrived")
        }

        if CommandLine.arguments.contains("--benchmark") {
            run("50,000-clip indexed search meets the 100 ms p95 target") {
                let repo = try repository("benchmark")
                let clips = (0..<50_000).map { index in
                    ClipRecord(type: .text, text: "Fixture \(index) " + (index % 17 == 0 ? "reservation" : "everyday information"))
                }
                let start = Date()
                _ = try repo.importSnapshot(.init(clips: clips))
                print(String(format: "      Seeded 50,000 clips in %.2f s", Date().timeIntervalSince(start)))
                var times: [Double] = []
                for _ in 0..<40 {
                    let start = DispatchTime.now().uptimeNanoseconds
                    let rows = try repo.search(.init(text: "reservation", limit: 100))
                    try expect(rows.count == 100, "Search returned incomplete page")
                    times.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
                }
                times.sort(); let p95 = times[Int(Double(times.count - 1) * 0.95)]
                print(String(format: "      Search p95 %.2f ms (debug build)", p95))
                try expect(p95 < 100, "Indexed search exceeded 100 ms")
            }
        }
        print("\n\(passed) passed; \(failed) failed.")
        if failed > 0 { exit(1) }
    }
}

private struct CheckFailure: LocalizedError {
    var message: String
    var errorDescription: String? { message }
}
