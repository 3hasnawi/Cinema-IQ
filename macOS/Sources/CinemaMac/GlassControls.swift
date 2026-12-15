import SwiftUI

// The same material is used for isolated controls and grouped actions.
extension View {
    @ViewBuilder func cinemaGlass<S:Shape>(_ shape:S,tint:Color = .clear,interactive:Bool = true)->some View {
        if #available(macOS 26,*) {
            let glass=Glass.regular.tint(tint)
            self.glassEffect(interactive ? glass.interactive():glass,in:shape)
        } else {
            self.background(tint,in:shape)
                .background(.regularMaterial,in:shape)
                .overlay(shape.stroke(.white.opacity(0.2),lineWidth:0.8).allowsHitTesting(false))
        }
    }
    func glassBadge(active:Bool=false)->some View {
        font(.system(size:16,weight:.medium))
            .frame(width:32,height:32)
            .cinemaGlass(Circle(),tint:active ? .orange.opacity(0.14):.clear,interactive:false)
    }
}

struct NavigationGlass:ViewModifier {
    var prominent=false
    func body(content:Content)->some View {
        content.cinemaGlass(Capsule(),tint:prominent ? .white.opacity(0.86):.black.opacity(0.28))
            .environment(\.colorScheme,prominent ? .light:.dark)
    }
}

struct GlassNavigationStyle:ButtonStyle {
    func makeBody(configuration:Configuration)->some View {
        configuration.label.labelStyle(.iconOnly)
            .font(.system(size:16,weight:.medium))
            .foregroundStyle(.white)
            .frame(width:36,height:36)
            .contentShape(Circle())
            .opacity(configuration.isPressed ? 0.72:1)
            .modifier(NavigationGlass())
    }
}

struct GlassActionStyle:ButtonStyle {
    var prominent=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label.font(.system(size:14,weight:.semibold))
            .foregroundStyle(prominent ? Color.black:Color.white)
            .lineLimit(1).padding(.horizontal,15).frame(height:36)
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.72:1)
            .modifier(NavigationGlass(prominent:prominent))
    }
}

struct GlassChoice<Value:Hashable>:View {
    let title:String
    let symbol:String
    let options:[Value]
    @Binding var selection:Value
    let name:(Value)->String
    @State private var presented=false
    var body:some View {
        Button {presented.toggle()} label:{
            HStack(spacing:9){
                Image(systemName:symbol).font(.system(size:16,weight:.medium))
                Text(name(selection))
                Image(systemName:"chevron.down").font(.system(size:11,weight:.semibold))
            }
        }
        .buttonStyle(GlassActionStyle()).fixedSize()
        .accessibilityLabel(title).accessibilityValue(name(selection))
        .popover(isPresented:$presented,arrowEdge:.top) {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(spacing:3) {
                        ForEach(options,id:\.self) { value in
                            Button {
                                presented=false
                                if selection != value {selection=value}
                            } label: {
                                HStack {
                                    Text(name(value))
                                    Spacer()
                                    if selection==value {
                                        Image(systemName:"checkmark").fontWeight(.semibold).foregroundStyle(.orange)
                                    }
                                }
                                .padding(.horizontal,12).frame(height:36)
                                .background(Color.orange.opacity(selection==value ? 0.15:0),in:Capsule())
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain).id(value)
                                .accessibilityAddTraits(selection==value ? .isSelected:[])
                        }
                    }
                }.frame(width:182,height:CGFloat(min(options.count,6))*39)
                    .onAppear {reader.scrollTo(selection,anchor:.center)}
            }.padding(10).environment(\.layoutDirection,.rightToLeft)
        }
    }
}
