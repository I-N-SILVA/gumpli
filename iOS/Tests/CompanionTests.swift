import XCTest
import GumpliCore

final class CompanionTests:XCTestCase {
    func testShareInboxRoundTrip() throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer{try? FileManager.default.removeItem(at:directory)}
        let repository=try LibraryRepository(directory:directory)
        let clip=ClipRecord(type:.text,text:"Saved explicitly")
        try ShareInbox.publish(clip,at:directory)
        XCTAssertEqual(try ShareInbox.drain(at:directory,into:repository),1)
        XCTAssertEqual(try repository.search(.init()).first?.id,clip.id)
    }
    func testRemoteFileReferenceIsNotAnImage() throws {
        let clip=ClipRecord(type:.file,fileURLs:["file:///another-mac/private/document.pdf"],deviceID:"another-device")
        XCTAssertNil(clip.imageFileName)
        XCTAssertEqual(clip.type,.file)
    }
}
