import SwiftUI

/// Vector master shared by the native icon generator and onboarding.
/// Desktop artwork carries its own silhouette; iOS supplies its own mask.
public struct GumpliAppIcon: View {
    public var size:CGFloat
    public var desktop:Bool
    public init(size:CGFloat = 1024,desktop:Bool = true) {self.size=size;self.desktop=desktop}
    public var body: some View {
        ZStack {
            if desktop {
                RoundedRectangle(cornerRadius:size*0.185,style:.continuous)
                    .fill(plate)
                    .overlay(RoundedRectangle(cornerRadius:size*0.185,style:.continuous)
                        .strokeBorder(.white.opacity(0.85),lineWidth:max(0.5,size*0.0015)))
                    .frame(width:size*0.82,height:size*0.82)
                    .shadow(color:GumpliBrand.plum.opacity(0.17),radius:size*0.018,y:size*0.012)
            } else { Rectangle().fill(plate) }
            GumpliMascot(size:size*(desktop ? 0.72 : 0.83))
                .overlay {
                    GumpliSilhouette()
                        .fill(LinearGradient(colors:[.white.opacity(0.18),.clear,.clear],startPoint:.topLeading,endPoint:.bottomTrailing))
                        .frame(width:size*(desktop ? 0.72 : 0.83),height:size*(desktop ? 0.72 : 0.83))
                        .allowsHitTesting(false)
                }
                .offset(x:-size*0.008,y:-size*0.008)
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
    private var plate:LinearGradient {
        LinearGradient(colors:[Color(red:1,green:0.99,blue:0.97),GumpliBrand.cream,Color(red:0.96,green:0.92,blue:0.91)],
                       startPoint:.topLeading,endPoint:.bottomTrailing)
    }
}
