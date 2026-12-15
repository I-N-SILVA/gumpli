import SwiftUI

public struct OnboardingFrame<Content:View>:View {
    public var step:Int
    public var title:String
    public var detail:String
    public var primaryTitle:String
    public var canContinue:Bool
    public var back:(()->Void)?
    public var next:()->Void
    public var skip:(()->Void)?
    private var content:Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    public init(step:Int,title:String,detail:String,primaryTitle:String,canContinue:Bool = true,
                back:(()->Void)? = nil,next:@escaping ()->Void,skip:(()->Void)? = nil,@ViewBuilder content:()->Content) {
        self.step=step;self.title=title;self.detail=detail;self.primaryTitle=primaryTitle
        self.canContinue=canContinue;self.back=back;self.next=next;self.skip=skip;self.content=content()
    }
    public var body:some View {
        VStack(alignment:.leading,spacing:20) {
            HStack {
                Text("gumpli").font(.system(.title2,design:.rounded,weight:.heavy))
                Spacer()
                HStack(spacing:6) {
                    ForEach(0..<3) { index in
                        Capsule().fill(index <= step ? GumpliBrand.action : Color.secondary.opacity(0.18))
                            .frame(width:index == step ? 24 : 7,height:7)
                    }
                }.accessibilityElement(children:.ignore).accessibilityLabel("Step \(step+1) of 3")
            }
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    GumpliAppIcon(size:92,desktop:false).clipShape(RoundedRectangle(cornerRadius:22))
                    VStack(alignment:.leading,spacing:8) {
                        Text(title).font(.system(.largeTitle,design:.rounded,weight:.bold)).accessibilityAddTraits(.isHeader)
                        Text(detail).font(.body).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    }
                    content
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,8)
                .id(step).transition(reduceMotion ? .identity : .opacity.combined(with:.offset(x:10)))
            }
            ViewThatFits(in:.horizontal) {
                HStack(spacing:12) {
                    secondaryActions.fixedSize(horizontal:true,vertical:false)
                    Spacer(minLength:4)
                    primaryAction.fixedSize(horizontal:true,vertical:false)
                }
                VStack(spacing:12) {
                    primaryAction.frame(maxWidth:.infinity)
                    secondaryActions
                }
            }
        }.padding(28).frame(maxWidth:560).tint(GumpliBrand.action)
        .animation(reduceMotion ? nil : GumpliMotion.response,value:step)
    }
    private var primaryAction:some View {
        Button(primaryTitle,action:next).buttonStyle(GumpliPrimaryButtonStyle())
            .disabled(!canContinue).keyboardShortcut(.defaultAction)
    }
    private var secondaryActions:some View {
        HStack(spacing:12) {
            if let back {Button("Back",action:back).buttonStyle(.bordered)}
            if let skip {Button("Set up later",action:skip).buttonStyle(.borderless)}
        }
    }
}

public struct OnboardingTip:View {
    var symbol:String
    var title:String
    var detail:String
    public init(_ title:String,symbol:String,detail:String) {self.title=title;self.symbol=symbol;self.detail=detail}
    public var body:some View {
        HStack(alignment:.top,spacing:12) {
            Image(systemName:symbol).font(.title3).foregroundStyle(GumpliBrand.action).frame(width:25)
            VStack(alignment:.leading,spacing:4) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(15).frame(maxWidth:.infinity,alignment:.leading)
        .background(Color.primary.opacity(0.035),in:RoundedRectangle(cornerRadius:15))
    }
}

struct MobileWelcomeFlow:View {
    var complete:()->Void
    @State private var step=0
    var body:some View {
        OnboardingFrame(step:step,title:title,detail:detail,primaryTitle:step == 2 ? "Open my library" : "Continue",
                        back:step > 0 ? {step -= 1} : nil,next:{if step == 2 {complete()} else {step += 1}}) {
            if step == 0 {
                OnboardingTip("Find it again",symbol:"clock",detail:"Keep useful text, links and images together in one library.")
                OnboardingTip("Save to a Pack",symbol:"square.stack.3d.up",detail:"Packs are collections for things you reuse. Saved clips stay until you delete them.")
            } else if step == 1 {
                OnboardingTip("Import Clipboard",symbol:"doc.on.clipboard",detail:"Copy something, then use Import Clipboard in Gumpli. Content is imported only when you ask.")
                OnboardingTip("Save from another app",symbol:"square.and.arrow.up",detail:"Open a share sheet, choose More, and enable Save to Gumpli. Shared content is saved even if Gumpli is closed.")
                Text("iPhone and iPad do not continuously capture copies made in other apps.").font(.footnote).foregroundStyle(.secondary)
            } else {
                OnboardingTip("Local by default",symbol:"hand.raised",detail:"No Gumpli account or analytics SDK. Personal iCloud sync is optional in configured builds.")
                OnboardingTip("History has a limit you control",symbol:"calendar",detail:"History starts at 30 days. Choose Forever in Settings, or save important clips into Packs.")
                OnboardingTip("Copy, share, keep",symbol:"checkmark.circle",detail:"Open any clip to copy it or share it. Search and type filters help you find it later.")
            }
        }
    }
    private var title:String { ["Good stuff sticks.","Save something useful.","Your library. Your choice."][step] }
    private var detail:String { ["A friendly home for things you copy and want to keep.","Choose what joins your clipboard library.","Start local. Set up extra features when you need them."][step] }
}
