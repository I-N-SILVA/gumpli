import UIKit
import SwiftUI
import UniformTypeIdentifiers
import GumpliCore
import GumpliUI

final class ShareViewController:UIViewController {
    private var task:Task<Void,Never>?
    override func viewDidLoad() {
        super.viewDidLoad()
        let host=UIHostingController(rootView:ShareProgress(cancel:{[weak self] in self?.cancel()}))
        addChild(host);host.view.translatesAutoresizingMaskIntoConstraints=false;view.addSubview(host.view)
        NSLayoutConstraint.activate([host.view.leadingAnchor.constraint(equalTo:view.leadingAnchor),host.view.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo:view.topAnchor),host.view.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
        host.didMove(toParent:self)
        task=Task {await save()}
    }
    private func save() async {
        do {
            guard let shared=MobileEnvironment.sharedDirectory else{throw LibraryFailure.unavailable("The shared library is not configured. Open Gumpli or check this build's App Group signing.")}
            let root=shared.appendingPathComponent("Gumpli",isDirectory:true)
            let providers=(extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap{$0.attachments ?? []}
            guard !providers.isEmpty,providers.count<=20 else{throw LibraryFailure.unavailable("Share between 1 and 20 supported items.")}
            let assets=try AssetStore(directory:root.appendingPathComponent("images",isDirectory:true))
            // Decode the whole selection before publishing any entry. Each entry
            // is independently durable and may be retried without duplication.
            var clips:[ClipRecord]=[]
            for provider in providers {
                try Task.checkCancellation()
                clips.append(try await ProviderClipDecoder.decode(provider,assets:assets,deviceID:"",source:"Share Sheet"))
            }
            for clip in clips {try Task.checkCancellation();try ShareInbox.publish(clip,at:root)}
            extensionContext?.completeRequest(returningItems:nil)
        } catch is CancellationError {cancel()}
        catch {
            let alert=UIAlertController(title:"Could not save to Gumpli",message:error.localizedDescription,preferredStyle:.alert)
            alert.addAction(UIAlertAction(title:"Close",style:.default){[weak self]_ in self?.cancel()})
            present(alert,animated:true)
        }
    }
    private func cancel() {task?.cancel();extensionContext?.cancelRequest(withError:NSError(domain:"dev.gumpli.share",code:NSUserCancelledError))}
}

private struct ShareProgress:View {
    var cancel:()->Void
    var body:some View {
        VStack(spacing:20) {GumpliMascot(size:110);Text("Saving the good stuff…").font(.system(.title2,design:.rounded,weight:.bold));ProgressView();Button("Cancel",action:cancel)}.padding(30)
    }
}
