import XCTest
@testable import GumpliCore

final class LibraryRepositoryTests: XCTestCase {
    func testDurableSaveSurvivesReopen() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let clip = ClipRecord(type: .text, text: "Good stuff sticks")
        do { let repository = try LibraryRepository(directory: directory); try repository.saveClip(clip) }
        let reopened = try LibraryRepository(directory: directory)
        XCTAssertEqual(try reopened.search(.init(text: "sticks")).first?.id, clip.id)
    }
}
