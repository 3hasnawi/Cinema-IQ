import SwiftUI
import AVFoundation

/// Movie-only controls when AVKit cannot decode the asset.
struct TVCompatibilityTransport<Options: View>: View {
    @ObservedObject var controller: PlaybackController
    let popupVisible: Bool
    @Binding var transportVisible: Bool
    let close: () -> Void
    let title: String
    let previewURL: URL?
    @State private var seekTime: Double?
    @State private var preview: UIImage?
    @State private var seekRevision = 0

    private func jump(_ delta: Double) {
        controller.skip(delta)
        interaction += 1
        controls = true
        preview = nil
        seekTime = controller.position
        seekRevision += 1
    }
    var actionTitle: String? = nil
    var contextualAction: () -> Void = {}
    @ViewBuilder let options: (FocusState<String?>.Binding) -> Options
    @Namespace private var focusScope
    @Environment(\.resetFocus) private var resetFocus
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var controls = true
    // Retain the last transport item while the system menu owns focus.
    @State private var transportTarget: String?
    @State private var interaction = 0
    @FocusState private var focus: String?

    private func reveal(_ target: String) {
        controls = true
        interaction += 1
        transportTarget = target
        focus = target
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            PlaybackVideoSurface(controller: controller).ignoresSafeArea().allowsHitTesting(false)
            Button { controller.togglePlay(); reveal("timeline") } label: { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(TVArtworkButtonStyle()).focusEffectDisabled().focused($focus, equals: "surface")
                .disabled(transportTarget != nil)
                .prefersDefaultFocus(transportTarget == nil, in: focusScope)
                .accessibilityLabel("عرض أدوات التشغيل")
                .accessibilityValue(controller.buffering ? "جارٍ التحميل" : controller.playing ? "تشغيل" : "متوقف مؤقتًا")
                .accessibilityIdentifier("tv.compatibility.surface")
                .onMoveCommand { direction in
                    switch direction {
                    case .left: jump(-10)
                    case .right: jump(10)
                    case .up: reveal("quality")
                    case .down: reveal("timeline")
                    default: break
                    }
                }
            if controls || !controller.playing {
                VStack(spacing: 18) {
                    HStack(spacing: 22) {
                        if controller.playing {
                            Text(title).font(.headline).lineLimit(1).truncationMode(.tail)
                                .environment(\.layoutDirection, .rightToLeft)
                        }
                        Spacer()
                        if let actionTitle {
                            Button(actionTitle, action: contextualAction).focused($focus, equals: "action")
                                .buttonStyle(.bordered).accessibilityIdentifier("tv.movie.compatibility.action")
                        }
                        options($focus)
                    }
                    .buttonStyle(TVCircleButtonStyle()).focusSection()
                    Button { controller.togglePlay(); interaction += 1 } label: {
                        GeometryReader { geometry in
                            let fraction = controller.duration > 0 ? min(1, max(0, controller.position / controller.duration)) : 0
                            ZStack(alignment: .leading) {
                                Capsule().fill(.white.opacity(0.25))
                                Capsule().fill(TVTheme.accent).frame(width: geometry.size.width * fraction)
                                Circle().fill(.white).frame(width: focus == "timeline" ? 16 : 10, height: focus == "timeline" ? 16 : 10)
                                    .offset(x: max(0, (geometry.size.width - (focus == "timeline" ? 16 : 10)) * fraction))
                            }.frame(height: focus == "timeline" ? 8 : 5).frame(maxHeight: .infinity)
                        }.frame(height: 30).contentShape(Rectangle())
                    }
                    .buttonStyle(TVArtworkButtonStyle()).focused($focus, equals: "timeline")
                    .accessibilityLabel("شريط التقدم").accessibilityValue(clock(controller.position))
                    .accessibilityIdentifier("tv.movie.compatibility.timeline")
                    .onMoveCommand { direction in
                        switch direction {
                        case .left: jump(-10)
                        case .right: jump(10)
                        case .up: reveal("quality")
                        case .down: reveal("play")
                        default: break
                        }
                    }
                    HStack(spacing: 14) {
                        Text(clock(controller.position))
                        Spacer()
                        jumpButton(-10)
                        Button { controller.togglePlay(); interaction += 1 } label: {
                            Image(systemName: controller.playing ? "pause.fill" : "play.fill")
                                .font(.system(size: 20)).frame(width: 58, height: 58)
                        }
                        .buttonStyle(TVCircleButtonStyle()).focused($focus, equals: "play")
                        .accessibilityLabel(controller.playing ? "إيقاف مؤقت" : "تشغيل")
                        .accessibilityIdentifier("tv.compatibility.play")
                        jumpButton(10)
                        Spacer()
                        Text("−" + clock(max(0, controller.duration - controller.position)))
                    }.font(.system(size: 24, weight: .medium)).monospacedDigit()
                }
                .environment(\.layoutDirection, .leftToRight)
                .disabled(transportTarget == nil)
                .padding(.horizontal, 38).padding(.vertical, 22)
                .background(.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 40))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 40))
                .overlay { RoundedRectangle(cornerRadius: 40).stroke(.white.opacity(0.17)) }
                .overlay(alignment: .top) {
                    if let seekTime {
                        VStack(spacing: 8) {
                            if let preview {
                                Image(uiImage: preview).resizable().scaledToFit()
                                    .frame(width: 256, height: 144).clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                            Text(clock(seekTime)).font(.caption.bold()).monospacedDigit()
                        }
                        .padding(12).background(.black.opacity(0.86), in: RoundedRectangle(cornerRadius: 20))
                        .alignmentGuide(.top) { $0[.bottom] + 16 }
                        .allowsHitTesting(false)
                    }
                }
                .padding(.horizontal, 82).padding(.bottom, 56)
                .transition(.opacity)
            }
        }
        .ignoresSafeArea()
        .task(id: seekRevision) {
            guard let seekTime else { return }
            defer { if !Task.isCancelled { self.seekTime = nil; preview = nil } }
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            if let previewURL {
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: previewURL))
                generator.maximumSize = CGSize(width: 384, height: 216)
                generator.appliesPreferredTrackTransform = true
                // Cancel outstanding frame extraction when the remote moves again or the HUD times out.
                let worker = Task { @MainActor in
                    if let frame = try? await generator.image(at: CMTime(seconds: seekTime, preferredTimescale: 600)),
                       !Task.isCancelled { preview = UIImage(cgImage: frame.image) }
                }
                defer { worker.cancel(); generator.cancelAllCGImageGeneration() }
                try? await Task.sleep(for: .milliseconds(1650))
            } else {
                try? await Task.sleep(for: .milliseconds(1200))
            }
        }
        .focusScope(focusScope)
        .defaultFocus($focus, transportTarget ?? "surface")
        .onChange(of: focus) { _, value in
            // Only an explicit remote command enters the transport. A focus update
            // during presentation must not disable the full-screen playback surface.
            if !popupVisible, transportTarget != nil, let value, value != "surface" { transportTarget = value }
        }
        .task {
            await Task.yield()
            guard !Task.isCancelled else { return }
            focus = "surface"; resetFocus(in: focusScope)
        }
        .onChange(of: controls || !controller.playing, initial: true) { _, shown in transportVisible = shown }
        .onChange(of: popupVisible) { _, presented in
            if !presented, let transportTarget { reveal(transportTarget) }
        }
        .onPlayPauseCommand { controller.togglePlay(); controls = true; interaction += 1 }
        .onExitCommand(perform: popupVisible ? nil : {
            if transportTarget != nil { transportTarget = nil; controls = false; focus = "surface" }
            else { close() }
        })
        .onChange(of: actionTitle) { _, title in
            if title != nil { controls = true; interaction += 1 }
            else if transportTarget == "action" { reveal("timeline") }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: controls)
        .task(id: "\(controller.playing)|\(focus ?? "")|\(interaction)") {
            guard controller.playing, focus == "surface" else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }; controls = false
        }
    }

    private func jumpButton(_ delta: Double) -> some View {
        Button { jump(delta) } label: {
            Image(systemName: delta < 0 ? "gobackward.10" : "goforward.10")
                .frame(width: 58, height: 58)
        }.buttonStyle(TVCircleButtonStyle())
            .focused($focus, equals: delta < 0 ? "rewind" : "forward")
            .accessibilityIdentifier(delta < 0 ? "tv.movie.rewind" : "tv.movie.forward")
            .accessibilityLabel(delta < 0 ? "رجوع عشر ثوانٍ" : "تقديم عشر ثوانٍ")
    }

    private func clock(_ seconds: Double) -> String {
        let value = seconds.isFinite ? max(0, Int(seconds)) : 0
        return value >= 3600 ? String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) : String(format: "%d:%02d", value / 60, value % 60)
    }
}
