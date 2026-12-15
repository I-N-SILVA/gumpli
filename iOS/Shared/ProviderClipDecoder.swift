import UIKit
import UniformTypeIdentifiers
import GumpliCore

/// Adapted from alvst/pesty's ShareViewController.clip(from:) and ClipboardReader
/// (MIT, original copyright Moamen Basel). Payloads now enter the shared core;
/// item-provider reads are only performed following an explicit import/share.
@MainActor enum ProviderClipDecoder {
    static let maximumPayloadBytes = 25 * 1_024 * 1_024

    static func decode(_ provider:NSItemProvider, assets:AssetStore, deviceID:String,
                       source:String) async throws -> ClipRecord {
        let rich = provider.hasItemConformingToTypeIdentifier(UTType.rtf.identifier)
            ? try await data(provider,type:.rtf) : nil
        var text:String?
        if provider.hasItemConformingToTypeIdentifier(UTType.utf8PlainText.identifier),
           let bytes=try await data(provider,type:.utf8PlainText) { text=String(data:bytes,encoding:.utf8) }
        if text == nil, let rich {
            text = try NSAttributedString(data:rich,options:[.documentType:NSAttributedString.DocumentType.rtf],documentAttributes:nil).string
        }
        var imageData:Data?, imageSuffix="png"
        if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
            let passthrough:[UTType]=[.png,.jpeg,.heic,.heif,.gif]
            if let type=passthrough.first(where:{provider.hasItemConformingToTypeIdentifier($0.identifier)}) {
                imageData=try await data(provider,type:type);imageSuffix=type.preferredFilenameExtension ?? "png"
            } else if let bytes=try await data(provider,type:.image),let image=UIImage(data:bytes) {
                imageData=image.pngData()
            }
            guard imageData != nil else { throw LibraryFailure.unavailable("This image could not be imported.") }
        }
        if text == nil, provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
            let url:URL = try await withCheckedThrowingContinuation { continuation in
                provider.loadItem(forTypeIdentifier:UTType.url.identifier,options:nil) { value,error in
                    if let error { continuation.resume(throwing:error) }
                    else if let url=value as? URL { continuation.resume(returning:url) }
                    else if let data=value as? Data,let url=URL(dataRepresentation:data,relativeTo:nil) { continuation.resume(returning:url) }
                    else { continuation.resume(throwing:LibraryFailure.unavailable("This link could not be imported.")) }
                }
            }
            guard !url.isFileURL else { throw LibraryFailure.unavailable("Use Share to send text, web links, or images. File references are not imported on iPhone or iPad.") }
            text=url.absoluteString
        }
        guard text?.isEmpty == false || imageData != nil || rich != nil else {
            throw LibraryFailure.unavailable("Choose text, a web link, rich text, or an image to save.")
        }
        let trimmed=text?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        let webURL=URL(string:trimmed)
        let isWebLink = !trimmed.contains(where:{$0.isWhitespace}) && ["http","https"].contains(webURL?.scheme?.lowercased() ?? "") && webURL?.host != nil
        let isColor=trimmed.range(of:"^#[0-9a-fA-F]{6}$",options:.regularExpression) != nil
        let type:ContentType = rich != nil ? .richText : (text == nil ? .image : (isColor ? .color : (isWebLink ? .link : .text)))
        var clip=ClipRecord(type:type,text:isColor ? nil : text,rtfData:rich,colorHex:isColor ? trimmed.uppercased() : nil,
                            sourceAppName:source,deviceID:deviceID,deviceName:UIDevice.current.name)
        if let imageData {
            clip.imageFileName=try assets.put(imageData,extension:imageSuffix)
            clip.imageHash=StableID.digest(imageData)
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.html.identifier) {
            clip.htmlData=try await data(provider,type:.html)
        }
        return clip
    }
    private static func data(_ provider:NSItemProvider,type:UTType) async throws -> Data? {
        try await withCheckedThrowingContinuation { continuation in
            provider.loadDataRepresentation(forTypeIdentifier:type.identifier) { data,error in
                if let error { continuation.resume(throwing:error);return }
                if let data,data.count > maximumPayloadBytes {
                    continuation.resume(throwing:LibraryFailure.unavailable("This item exceeds the 25 MB mobile import limit."));return
                }
                continuation.resume(returning:data)
            }
        }
    }
}
