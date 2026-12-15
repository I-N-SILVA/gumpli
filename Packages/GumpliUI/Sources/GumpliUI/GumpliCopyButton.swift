import SwiftUI

struct GumpliCopyButton:View {
    var action:()->Bool
    @State private var confirmed=false
    @State private var sequence=0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        Button {
            confirmed=action()
            sequence &+= 1
        } label: {
            Label(confirmed ? "Copied" : "Copy",systemImage:confirmed ? "checkmark" : "doc.on.doc")
                .contentTransition(.opacity)
        }
        .buttonStyle(GumpliPrimaryButtonStyle())
        .animation(reduceMotion ? nil : GumpliMotion.settle,value:confirmed)
        .task(id:sequence) {
            guard sequence > 0 else{return}
            do {try await Task.sleep(for:.seconds(1.6));try Task.checkCancellation();confirmed=false}
            catch { }
        }
    }
}
