import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

public enum GumpliBrand {
    public static let pink = Color(red: 0.96, green: 0.38, blue: 0.65)
    public static let mint = Color(red: 0.68, green: 0.90, blue: 0.79)
    public static let lilac = Color(red: 0.80, green: 0.73, blue: 0.96)
    public static let cream = Color(red: 1, green: 0.97, blue: 0.93)
    public static let plum = Color(red: 0.19, green: 0.10, blue: 0.23)
    public static var action:Color {
        #if os(macOS)
        Color(nsColor:NSColor(name:nil) {appearance in
            appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua
                ? NSColor(red:1,green:0.57,blue:0.75,alpha:1)
                : NSColor(red:0.64,green:0.10,blue:0.34,alpha:1)
        })
        #else
        Color(uiColor:UIColor {traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red:1,green:0.57,blue:0.75,alpha:1)
                : UIColor(red:0.64,green:0.10,blue:0.34,alpha:1)
        })
        #endif
    }
    public static let palette = ["#F562A6", "#AFE6CA", "#CCBAF5", "#F3C963", "#8EC9ED"]
}

/// Original vector identity. The folded corner remains recognizable at small
/// sizes and in the monochrome menu-bar version.
public struct GumpliSilhouette: Shape {
    public init() {}
    public func path(in r: CGRect) -> Path {
        var p = Path()
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x*r.width, y: r.minY + y*r.height) }
        p.move(to: point(0.26,0.09))
        p.addCurve(to: point(0.73,0.12), control1: point(0.38,0.02), control2: point(0.60,0.04))
        p.addCurve(to: point(0.90,0.38), control1: point(0.73,0.28), control2: point(0.87,0.25))
        p.addCurve(to: point(0.87,0.78), control1: point(0.96,0.52), control2: point(0.97,0.67))
        p.addCurve(to: point(0.57,0.90), control1: point(0.78,0.89), control2: point(0.70,0.94))
        p.addCurve(to: point(0.20,0.88), control1: point(0.44,0.87), control2: point(0.32,0.97))
        p.addCurve(to: point(0.08,0.53), control1: point(0.07,0.81), control2: point(0.05,0.64))
        p.addCurve(to: point(0.26,0.09), control1: point(0.10,0.32), control2: point(0.09,0.19))
        p.closeSubpath(); return p
    }
}

public struct GumpliMascot: View {
    public var size: CGFloat
    public init(size: CGFloat = 120) { self.size = size }
    public var body: some View {
        ZStack {
            GumpliSilhouette().fill(GumpliBrand.plum.opacity(0.10)).offset(x: size*0.025,y: size*0.045)
            GumpliSilhouette().fill(GumpliBrand.pink.gradient)
            Path { p in
                p.move(to: CGPoint(x: size*0.73,y:size*0.12))
                p.addQuadCurve(to: CGPoint(x:size*0.90,y:size*0.38), control: CGPoint(x:size*0.74,y:size*0.30))
                p.addQuadCurve(to: CGPoint(x:size*0.67,y:size*0.32), control: CGPoint(x:size*0.74,y:size*0.40))
                p.closeSubpath()
            }.fill(Color.white.opacity(0.50))
            HStack(spacing: size*0.18) {
                Capsule().frame(width:size*0.055,height:size*0.085)
                Capsule().frame(width:size*0.055,height:size*0.085)
            }.foregroundStyle(GumpliBrand.plum).offset(y:-size*0.01)
            Path { p in
                p.move(to: CGPoint(x:size*0.40,y:size*0.63))
                p.addQuadCurve(to: CGPoint(x:size*0.60,y:size*0.62),control:CGPoint(x:size*0.50,y:size*0.74))
            }.stroke(GumpliBrand.plum,style:StrokeStyle(lineWidth:size*0.035,lineCap:.round))
        }
        .frame(width:size,height:size)
        .accessibilityHidden(true)
    }
}

public struct GumpliWelcome: View {
    public var complete: () -> Void
    public init(complete: @escaping () -> Void) { self.complete = complete }
    public var body: some View {
        VStack(spacing: 24) {
            GumpliMascot(size: 150)
            VStack(spacing: 10) {
                Text("Good stuff sticks.").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("Find what you copied. Keep what matters.")
                    .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            VStack(alignment:.leading, spacing:16) {
                Label("History helps you find recent clips.",systemImage:"clock")
                Label("Packs keep things you reuse.",systemImage:"square.stack.3d.up")
                Label("iCloud sync is optional. Local use is always free.",systemImage:"hand.raised")
            }.font(.callout)
            #if os(iOS)
            Text("On iPhone and iPad, use Import Clipboard or the Save to Gumpli share action. Gumpli does not watch other apps in the background.")
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            #else
            Text("Open the quick tray with ⇧⌘V. Grant clipboard access when macOS asks. You can enable direct paste separately in Settings.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            #endif
            Button("Open my library",action:complete).buttonStyle(.borderedProminent)
                .tint(GumpliBrand.plum).controlSize(.large)
            Text("Your library starts empty. These examples do not add anything to your clipboard.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }.padding(36).frame(maxWidth:520).tint(GumpliBrand.pink)
    }
}
