import Foundation

enum MobileEnvironment {
    static var appGroup: String {
        Bundle.main.object(forInfoDictionaryKey:"GumpliAppGroup") as? String ?? "group.dev.gumpli"
    }
    static var sharedDirectory: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier:appGroup) }
    static var libraryDirectory: URL {
        (sharedDirectory ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0])
            .appendingPathComponent("Gumpli",isDirectory:true)
    }
}
