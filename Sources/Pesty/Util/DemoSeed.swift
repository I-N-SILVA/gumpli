import AppKit

extension ClipboardStore {
    func seedDemo() {
        let now = Date()
        let demo: [ClipItem] = [
            ClipItem(type: .text,
                     text: "The quickest way to paste is to press Return on the highlighted card.",
                     sourceBundleID: "com.apple.Notes", sourceAppName: "Notes",
                     createdAt: now.addingTimeInterval(-12)),
            ClipItem(type: .link,
                     text: "https://github.com/I-N-SILVA/gumpli",
                     sourceBundleID: "com.apple.Safari", sourceAppName: "Safari",
                     createdAt: now.addingTimeInterval(-90)),
            ClipItem(type: .text,
                     text: "func paste(_ item: ClipItem) {\n    pasteboard.clearContents()\n    pasteboard.setString(item.text, forType: .string)\n}",
                     sourceBundleID: "com.apple.dt.Xcode", sourceAppName: "Xcode",
                     createdAt: now.addingTimeInterval(-340)),
            ClipItem(type: .color, colorHex: "#F562A6",
                     sourceBundleID: "com.apple.dt.Xcode", sourceAppName: "Xcode",
                     createdAt: now.addingTimeInterval(-600)),
            ClipItem(type: .text,
                     text: "hello@example.com",
                     sourceBundleID: "com.apple.mail", sourceAppName: "Mail",
                     createdAt: now.addingTimeInterval(-1200)),
            ClipItem(type: .file,
                     text: "Q3-Report.pdf",
                     fileURLs: ["file:///Users/me/Documents/Q3-Report.pdf"],
                     sourceBundleID: "com.apple.finder", sourceAppName: "Finder",
                     createdAt: now.addingTimeInterval(-3600)),
            ClipItem(type: .link,
                     text: "https://example.com/summer-trip",
                     sourceBundleID: "com.apple.Safari", sourceAppName: "Safari",
                     createdAt: now.addingTimeInterval(-7200)),
            ClipItem(type: .text,
                     text: "Good stuff sticks. Save useful clips into a Pack and find them again on your Apple devices.",
                     sourceBundleID: "com.apple.reminders", sourceAppName: "Reminders",
                     createdAt: now.addingTimeInterval(-9000))
        ]
        for item in demo.reversed() { addCaptured(item) }
        if let tiff = NSApp.applicationIconImage?.tiffRepresentation,
           let bitmap = NSBitmapImageRep(data:tiff),
           let png = bitmap.representation(using:.png,properties:[:]),
           let name = storeImageData(png) {
            addCaptured(ClipItem(type:.image,text:"Gumpli sample image",imageFileName:name,
                                 sourceAppName:"Gumpli",createdAt:now.addingTimeInterval(-30)))
        }
        let everyday=addPinboard(name:"Everyday",colorHex:"#AFE6CA")
        let ideas=addPinboard(name:"Good ideas",colorHex:"#CCBAF5")
        if let clip=history.first {saveToPinboard(clip,boardID:everyday.id)}
        if let clip=history.first(where:{$0.type == .color}) {saveToPinboard(clip,boardID:ideas.id)}
        selectFirst()
    }
}
