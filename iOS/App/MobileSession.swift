import Foundation
import Observation
import UIKit
import GumpliCore
import GumpliUI

@Observable @MainActor final class MobileSession {
    let repository:LibraryRepository?
    let sync:SyncCoordinator?
    let history:LibraryViewModel?
    let search:LibraryViewModel?
    let packs:LibraryViewModel?
    var startupError:String?
    var syncRequested:Bool
    private var isActivating=false
    private let defaults=UserDefaults.standard
    init() {
        syncRequested=UserDefaults.standard.bool(forKey:"personalSyncRequested")
        do {
            let repo=try LibraryRepository(directory:MobileEnvironment.libraryDirectory)
            let sync=SyncCoordinator(repository:repo,containerID:Bundle.main.object(forInfoDictionaryKey:"GumpliCloudContainer") as? String)
            repository=repo;self.sync=sync
            history=LibraryViewModel(repository:repo,sync:sync)
            search=LibraryViewModel(repository:repo,sync:sync)
            packs=LibraryViewModel(repository:repo,sync:sync)
            sync.didApplyRemote = { [weak self] in await self?.refresh() }
        } catch {
            repository=nil;sync=nil;history=nil;search=nil;packs=nil;startupError=error.localizedDescription
        }
    }
    func activate() async {
        guard let repository,!isActivating else{return}
        isActivating=true
        defer{isActivating=false}
        do {
            let root=repository.directory
            try await Task.detached { _ = try ShareInbox.drain(at:root,into:repository) }.value
            let policy=try repository.retention()
            try await Task.detached { _ = try repository.applyRetention(policy) }.value
            try await Task.detached { _ = try repository.collectUnusedAssets() }.value
        } catch {history?.error=error.localizedDescription}
        await refresh()
        if syncRequested {
            UIApplication.shared.registerForRemoteNotifications()
            if sync?.isEnabled == true {await sync?.syncNow()} else {await sync?.start()}
        }
    }
    func refresh() async {
        await history?.refresh();await search?.refresh();await packs?.refresh()
    }
    func setSync(_ enabled:Bool) {
        syncRequested=enabled;defaults.set(enabled,forKey:"personalSyncRequested")
        if enabled {Task {UIApplication.shared.registerForRemoteNotifications();await sync?.start()}}
        else {sync?.stop()}
    }
    func importProviders(_ providers:[NSItemProvider]) async {
        guard let repository,let history else{return}
        do {
            guard providers.count <= 20 else{throw LibraryFailure.unavailable("Import up to 20 clips at a time.")}
            var clips:[ClipRecord]=[]
            for provider in providers {clips.append(try await ProviderClipDecoder.decode(provider,assets:repository.assets,deviceID:repository.deviceID,source:"Clipboard import"))}
            let values=clips
            await history.perform { _ = try $0.importSnapshot(.init(clips:values)) }
            history.notice="Imported \(clips.count) clips"
            await refresh()
        } catch {history.error=error.localizedDescription}
    }
    func copy(_ clip:ClipRecord,plain:Bool,model:LibraryViewModel) {
        guard let repository else{return}
        do {try MobileClipboardAdapter.copy(clip,plainText:plain,repository:repository);model.showNotice("Copied")}
        catch {model.error=error.localizedDescription}
    }
}
