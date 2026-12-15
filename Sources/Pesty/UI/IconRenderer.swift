import AppKit
import SwiftUI
import GumpliUI

@MainActor enum IconRenderer {
    static func render(into directory:URL) throws {
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        for size in [16,32,128,256,512] {
            for scale in [1,2] {
                let pixels=size*scale
                let name="icon_\(size)x\(size)"+(scale==2 ? "@2x" : "")+".png"
                try png(GumpliAppIcon(size:CGFloat(pixels)),size:pixels,opaque:false)
                    .write(to:directory.appendingPathComponent(name),options:.atomic)
            }
        }
        try png(GumpliAppIcon(size:1024,desktop:false),size:1024,opaque:true)
            .write(to:directory.deletingLastPathComponent().appendingPathComponent("Gumpli-iOS-1024.png"),options:.atomic)
        try png(InstallBackdrop(),size:1280,height:840,opaque:true,logicalScale:2)
            .write(to:directory.deletingLastPathComponent().appendingPathComponent("Gumpli-installer@2x.png"),options:.atomic)
    }
    private static func png<V:View>(_ view:V,size:Int,height:Int? = nil,opaque:Bool,logicalScale:CGFloat = 1) throws -> Data {
        let renderer=ImageRenderer(content:view.environment(\.colorScheme,.light))
        renderer.scale=1
        guard let cg=renderer.cgImage,
              let context=CGContext(data:nil,width:size,height:height ?? size,bitsPerComponent:8,bytesPerRow:0,
                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:(opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue) else {throw failure}
        context.interpolationQuality = .high
        context.draw(cg,in:CGRect(x:0,y:0,width:size,height:height ?? size))
        guard let output=context.makeImage() else {throw failure}
        let bitmap=NSBitmapImageRep(cgImage:output)
        bitmap.size=NSSize(width:CGFloat(size)/logicalScale,height:CGFloat(height ?? size)/logicalScale)
        guard let data=bitmap.representation(using:.png,properties:[:]) else {throw failure}
        guard let decoded=NSBitmapImageRep(data:data),decoded.pixelsWide == size,decoded.pixelsHigh == (height ?? size) else {throw failure}
        if opaque {
            guard !decoded.hasAlpha,
                  let corner=decoded.colorAt(x:0,y:0)?.usingColorSpace(.deviceRGB),
                  let opposite=decoded.colorAt(x:size-1,y:(height ?? size)-1)?.usingColorSpace(.deviceRGB),
                  corner.redComponent+corner.greenComponent+corner.blueComponent > 2.4,
                  opposite.redComponent+opposite.greenComponent+opposite.blueComponent > 2.4 else {throw failure}
        } else {
            guard decoded.hasAlpha,(decoded.colorAt(x:0,y:0)?.alphaComponent ?? 1) < 0.01 else {throw failure}
        }
        return data
    }
    static func renderWelcome(to url:URL) throws {
        let view=MacOnboardingView(initialStep:0,complete:{}).frame(width:560,height:680)
            .background(.background).environment(\.colorScheme,.light)
            .transaction {$0.animation=nil;$0.disablesAnimations=true}
        // NSScrollView-backed content is not flattened by ImageRenderer. Render
        // the actual hosting hierarchy offscreen, without opening a user window.
        let host=NSHostingView(rootView:view)
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:560,height:680),styleMask:.borderless,backing:.buffered,defer:false)
        window.contentView=host
        host.frame=NSRect(x:0,y:0,width:560,height:680)
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard let bitmap=host.bitmapImageRepForCachingDisplay(in:host.bounds) else {throw failure}
        host.cacheDisplay(in:host.bounds,to:bitmap)
        guard let data=bitmap.representation(using:.png,properties:[:]) else {throw failure}
        try data.write(to:url,options:.atomic)
    }
    private static var failure:NSError {
        NSError(domain:"GumpliIcon",code:1,userInfo:[NSLocalizedDescriptionKey:"The app icon could not be rendered."])
    }
    static func menuImage()->NSImage {
        let renderer=ImageRenderer(content:GumpliSilhouette().fill(Color.black).frame(width:19,height:19))
        renderer.scale=2
        let image=renderer.nsImage ?? NSImage(systemSymbolName:"doc.on.clipboard",accessibilityDescription:"Gumpli")!
        image.size=NSSize(width:19,height:19)
        image.isTemplate=true;return image
    }
}

private struct InstallBackdrop:View {
    var body:some View {
        VStack(spacing:0) {
            HStack(spacing:10) {
                GumpliMascot(size:42)
                Text("gumpli").font(.system(size:30,weight:.heavy,design:.rounded))
            }.padding(.top,28)
            Text("Good stuff sticks.").font(.system(size:20,weight:.semibold,design:.rounded)).padding(.top,4)
            Text("Drag Gumpli into Applications").font(.system(size:14)).foregroundStyle(.secondary).padding(.top,10)
            Spacer()
            Text("Then open Gumpli from Applications.").font(.system(size:13,weight:.medium)).padding(.bottom,24)
        }
        .frame(width:640,height:420).foregroundStyle(GumpliBrand.plum)
        .background(LinearGradient(colors:[GumpliBrand.cream,.white,Color(red:0.96,green:0.94,blue:0.99)],startPoint:.topLeading,endPoint:.bottomTrailing))
        .overlay {
            Image(systemName:"arrow.right").font(.system(size:28,weight:.light)).foregroundStyle(GumpliBrand.action.opacity(0.5))
                .position(x:320,y:240)
        }
        .scaleEffect(2,anchor:.topLeading).frame(width:1280,height:840,alignment:.topLeading)
    }
}
