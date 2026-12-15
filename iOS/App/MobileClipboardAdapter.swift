import UIKit
import SwiftUI
import UniformTypeIdentifiers
import GumpliCore

/// Original representation handling adapted from alvst/pesty ClipboardWriter,
/// MIT, copyright Moamen Basel. Missing images never clear the live clipboard.
@MainActor enum MobileClipboardAdapter {
    static func copy(_ clip:ClipRecord,plainText:Bool,repository:LibraryRepository) throws {
        guard clip.type != .file else { throw LibraryFailure.unavailable("This file reference is only available on its original Mac.") }
        if plainText {
            guard let text=clip.text ?? clip.colorHex else { throw LibraryFailure.unavailable("This clip has no plain-text representation.") }
            UIPasteboard.general.string=text;return
        }
        if clip.type == .image,let name=clip.imageFileName {
            let bytes=try repository.assets.data(for:name)
            guard let image=UIImage(data:bytes) else{throw LibraryFailure.missingAsset(name)}
            UIPasteboard.general.image=image;return
        }
        var item:[String:Any]=[:]
        if let text=clip.text ?? clip.colorHex {item[UTType.utf8PlainText.identifier]=text}
        if let rtf=clip.rtfData {item[UTType.rtf.identifier]=rtf}
        if let html=clip.htmlData {item[UTType.html.identifier]=html}
        if let name=clip.imageFileName {
            let bytes=try repository.assets.data(for:name)
            guard let image=UIImage(data:bytes) else { throw LibraryFailure.missingAsset(name) }
            if let png=image.pngData() {item[UTType.png.identifier]=png}
        }
        if clip.type == .link,let text=clip.text,let url=URL(string:text) {item[UTType.url.identifier]=url}
        guard !item.isEmpty else { throw LibraryFailure.unavailable("This clip is not available to copy yet.") }
        UIPasteboard.general.setItems([item],options:[.localOnly:false])
    }
}

struct ImportClipboardControl:UIViewControllerRepresentable {
    var receive:([NSItemProvider])->Void
    func makeUIViewController(context:Context)->PasteReceiver {
        let receiver=PasteReceiver();receiver.receive=receive;return receiver
    }
    func updateUIViewController(_ controller:PasteReceiver,context:Context) {controller.receive=receive}
}

final class PasteReceiver:UIViewController {
    var receive:([NSItemProvider])->Void = {_ in}
    override func viewDidLoad() {
        super.viewDidLoad()
        pasteConfiguration=UIPasteConfiguration(acceptableTypeIdentifiers:[UTType.text.identifier,UTType.image.identifier,UTType.url.identifier,UTType.rtf.identifier])
        let configuration=UIPasteControl.Configuration()
        configuration.displayMode = .iconAndLabel
        let control=UIPasteControl(configuration:configuration)
        control.target=self;control.translatesAutoresizingMaskIntoConstraints=false
        control.accessibilityLabel="Import clipboard into Gumpli"
        view.addSubview(control)
        NSLayoutConstraint.activate([control.leadingAnchor.constraint(equalTo:view.leadingAnchor),control.trailingAnchor.constraint(equalTo:view.trailingAnchor),
            control.topAnchor.constraint(equalTo:view.topAnchor),control.bottomAnchor.constraint(equalTo:view.bottomAnchor)])
    }
    override func paste(itemProviders:[NSItemProvider]) {receive(itemProviders)}
}
