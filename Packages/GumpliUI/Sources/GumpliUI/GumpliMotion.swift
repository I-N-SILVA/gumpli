import SwiftUI

/// Motion stays short and local to the control. Actions never wait for it.
public enum GumpliMotion {
    public static let response = Animation.spring(response:0.28,dampingFraction:0.82)
    public static let settle = Animation.easeOut(duration:0.16)
}

struct GumpliCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration) -> some View {
        Card(configuration:configuration,reduceMotion:reduceMotion)
    }
    private struct Card: View {
        let configuration:ButtonStyleConfiguration
        let reduceMotion:Bool
        @State private var hovered = false
        var body: some View {
            configuration.label
                .scaleEffect(reduceMotion ? 1 : (configuration.isPressed ? 0.985 : (hovered ? 1.012 : 1)))
                .offset(y:reduceMotion ? 0 : (hovered && !configuration.isPressed ? -2 : 0))
                .brightness(hovered ? 0.025 : 0)
                .shadow(color:GumpliBrand.plum.opacity(hovered ? 0.10 : 0),radius:12,y:5)
                .animation(reduceMotion ? nil : GumpliMotion.response,value:hovered)
                .animation(reduceMotion ? nil : GumpliMotion.settle,value:configuration.isPressed)
                .onHover { hovered = $0 }
        }
    }
}

private struct StickPose {
    var x:CGFloat = 1
    var y:CGFloat = 1
    var lift:CGFloat = 0
}

/// A single elastic "stick" response, only after a completed user action.
struct GumpliStickReaction: ViewModifier {
    let trigger:Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content:Content) -> some View {
        if reduceMotion { content }
        else {
            content.keyframeAnimator(initialValue:StickPose(),trigger:trigger) { view,pose in
                view.scaleEffect(x:pose.x,y:pose.y,anchor:.bottom).offset(y:pose.lift)
            } keyframes: { _ in
                KeyframeTrack(\.x) {
                    CubicKeyframe(1.10,duration:0.08)
                    SpringKeyframe(0.96,duration:0.12,spring:.snappy)
                    SpringKeyframe(1,duration:0.18,spring:.smooth)
                }
                KeyframeTrack(\.y) {
                    CubicKeyframe(0.90,duration:0.08)
                    SpringKeyframe(1.06,duration:0.12,spring:.snappy)
                    SpringKeyframe(1,duration:0.18,spring:.smooth)
                }
                KeyframeTrack(\.lift) {
                    CubicKeyframe(0,duration:0.08)
                    SpringKeyframe(-3,duration:0.12,spring:.snappy)
                    SpringKeyframe(0,duration:0.18,spring:.smooth)
                }
            }
        }
    }
}

struct GumpliFeedbackBanner: View {
    let message:String
    var dismiss:()->Void
    var body: some View {
        HStack(spacing:10) {
            Image(systemName:"info.circle.fill").foregroundStyle(GumpliBrand.action)
            Text(message).font(.callout)
            Spacer()
            Button(action:dismiss) { Image(systemName:"xmark") }
                .buttonStyle(.plain).accessibilityLabel("Dismiss message")
        }
        .padding(.horizontal,16).padding(.vertical,12)
        .background(GumpliBrand.mint.opacity(0.18),in:RoundedRectangle(cornerRadius:12))
        .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(GumpliBrand.mint.opacity(0.35)))
        .padding(.horizontal,20).padding(.bottom,10)
    }
}
