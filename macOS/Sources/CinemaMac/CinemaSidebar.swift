import SwiftUI
import CinemaCore

struct CinemaSidebar: View {
    let names: [String]
    let page: Int
    let provider: ContentSource
    let navigate: (Int) -> Void
    let switchSource: (ContentSource) -> Void

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection
    @State private var showingSources = false
    private let icons = ["house","film","tv","bookmark","clock.arrow.circlepath","gearshape"]
    private var accent:Color { scheme == .dark ? Color(red:1,green:0.63,blue:0.27) : Color(red:0.76,green:0.31,blue:0.04) }

    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:10) {
                Image(nsImage:logo).resizable().frame(width:38,height:38)
                    .clipShape(RoundedRectangle(cornerRadius:11))
                    .shadow(color:.black.opacity(0.14),radius:5,y:2)
                Text("Cinema iQ").font(.system(size:20,weight:.bold,design:.rounded))
            }.environment(\.layoutDirection,.leftToRight)
                .frame(maxWidth:.infinity,alignment:.center).padding(.bottom,18)
            heading("استكشف")
            ForEach(0..<3,id:\.self,content:row)
            heading("مكتبتي").padding(.top,16)
            ForEach(3..<5,id:\.self,content:row)
            Spacer(minLength:8)
            row(5)
            sourceButton.padding(.top,7)
        }
        .padding(.horizontal,13).padding(.top,42).padding(.bottom,15)
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background {
            ZStack {
                ink
                LinearGradient(colors:[accent.opacity(0.09),.clear,Color.blue.opacity(0.06)],startPoint:.topTrailing,endPoint:.bottomLeading)
                Rectangle().fill(.ultraThinMaterial)
            }.ignoresSafeArea()
        }
        .overlay(alignment:.trailing){Divider().opacity(0.4)}
    }

    private func heading(_ title:String)->some View {
        Text(title).font(.system(size:12,weight:.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal,14).padding(.bottom,3)
    }

    private func row(_ i:Int)->some View {
        let active = i==page
        return Button { navigate(i) } label: {
            HStack(spacing:10) {
                Image(systemName:icons[i]).symbolVariant(active ? .fill:.none)
                    .glassBadge(active:active)
                    .foregroundStyle(active ? accent:Color.primary.opacity(0.74))

                Text(names[i]).font(.system(size:15,weight:active ? .semibold:.regular))
                Spacer(minLength:0)
            }.padding(.horizontal,8).frame(height:43)
                .contentShape(Capsule())
        }.buttonStyle(SidebarPress())
            .background {
                if active {
                    Capsule().fill(accent.opacity(scheme == .dark ? 0.16:0.13))
                        .overlay(Capsule().stroke(accent.opacity(0.22),lineWidth:0.7))
                        .matchedGeometryEffect(id:"selection",in:selection)
                }
            }
            .animation(reduceMotion ? nil:.easeInOut(duration:0.2),value:page)
            .accessibilityAddTraits(active ? .isSelected:[])
    }

    private var sourceButton:some View {
        Button { showingSources.toggle() } label: {
            HStack(spacing:10) {
                sourceIcon(provider)
                VStack(alignment:.leading,spacing:2) {
                    Text("مصدر المحتوى").font(.system(size:11,weight:.medium)).foregroundStyle(.secondary)
                    Text(provider.title).font(.system(size:14,weight:.semibold)).lineLimit(2).minimumScaleFactor(0.85)
                }
                Spacer(minLength:0)
                Image(systemName:"chevron.up.chevron.down").font(.system(size:11,weight:.semibold)).foregroundStyle(.secondary)
            }.padding(.horizontal,12).frame(minHeight:62)
                .contentShape(RoundedRectangle(cornerRadius:20))
        }.buttonStyle(SidebarPress(radius:20))
            .cinemaGlass(RoundedRectangle(cornerRadius:20,style:.continuous))
            .accessibilityLabel("مصدر المحتوى").accessibilityValue(provider.title)
            .help("تغيير مصدر المحتوى")
            .popover(isPresented:$showingSources,arrowEdge:.top) {
                VStack(alignment:.leading,spacing:3) {
                    Text("مصدر المحتوى").font(.headline).foregroundStyle(.secondary)
                        .padding(.horizontal,12).padding(.vertical,8)
                    ForEach(ContentSource.allCases) { option in
                        Button {
                            showingSources=false
                            switchSource(option)
                        } label: {
                            HStack(spacing:10) {
                                sourceIcon(option)
                                Text(option.title).font(.system(size:14,weight:provider==option ? .semibold:.regular))
                                Spacer(minLength:4)
                                if provider==option {
                                    Image(systemName:"checkmark").font(.system(size:13,weight:.bold)).foregroundStyle(accent)
                                }
                            }.padding(.horizontal,10).frame(height:48)
                                .background(accent.opacity(provider==option ? 0.1:0),in:RoundedRectangle(cornerRadius:14))
                                .contentShape(Rectangle())
                        }.buttonStyle(SidebarPress(radius:14))
                            .accessibilityAddTraits(provider==option ? .isSelected:[])
                    }
                }.padding(9).frame(width:252).environment(\.layoutDirection,.rightToLeft)
            }
    }

    private func sourceIcon(_ source:ContentSource)->some View {
        let icon:String
        switch source {
        case .cinemana: icon="play.rectangle.fill"
        case .vodu: icon="film.stack"
        case .dawwirli: icon="safari"
        case .external: icon="globe"
        }
        return Image(systemName:icon).font(.system(size:16,weight:.medium))
            .foregroundStyle(accent).glassBadge(active:true)
    }
}

private struct SidebarPress: ButtonStyle {
    var radius:CGFloat=22
    @State private var hovering=false
    func makeBody(configuration:Configuration)->some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.12:hovering ? 0.06:0),
                        in:RoundedRectangle(cornerRadius:radius))
            .onHover { hovering=$0 }
            .animation(.easeOut(duration:0.13),value:hovering)
    }
}
