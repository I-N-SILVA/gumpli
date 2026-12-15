import SwiftUI

/// Keeps a legible primary action even while its native window is inactive.
public struct GumpliPrimaryButtonStyle:ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public init() {}
    public func makeBody(configuration:Configuration) -> some View {
        configuration.label.font(.body.weight(.semibold)).foregroundStyle(.white)
            .padding(.horizontal,18).padding(.vertical,10).frame(minHeight:40)
            .background(GumpliBrand.plum.opacity(enabled ? (configuration.isPressed ? 0.88 : 1) : 0.55),
                        in:RoundedRectangle(cornerRadius:12,style:.continuous))
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.98 : 1)
            .animation(reduceMotion ? nil : GumpliMotion.settle,value:configuration.isPressed)
            .contentShape(RoundedRectangle(cornerRadius:12))
    }
}
