import AppKit
import SwiftUI
import GumpliUI

@MainActor enum IconRenderer {
    static func render(into directory:URL) throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let pixels=size*scale
                let content=ZStack {GumpliBrand.cream;GumpliMascot(size:CGFloat(pixels)*0.82)}
                    .frame(width:CGFloat(pixels),height:CGFloat(pixels))
                let renderer=ImageRenderer(content:content)
                renderer.scale=1
                guard let image=renderer.nsImage,let tiff=image.tiffRepresentation,
                      let bitmap=NSBitmapImageRep(data:tiff),let data=bitmap.representation(using:.png,properties:[:]) else {
                    throw NSError(domain:"GumpliIcon",code:1,userInfo:[NSLocalizedDescriptionKey:"The app icon could not be rendered."])
                }
                let name="icon_\(size)x\(size)"+(scale==2 ? "@2x" : "")+".png"
                try data.write(to:directory.appendingPathComponent(name),options:.atomic)
            }
        }
    }
    static func menuImage()->NSImage {
        let renderer=ImageRenderer(content:GumpliSilhouette().fill(Color.black).frame(width:19,height:19))
        let image=renderer.nsImage ?? NSImage(systemSymbolName:"doc.on.clipboard",accessibilityDescription:"Gumpli")!
        image.isTemplate=true;return image
    }
}
