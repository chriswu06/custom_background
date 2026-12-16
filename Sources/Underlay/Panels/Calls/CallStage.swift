import SwiftUI
import UnderlayCore

/// The call that was started here, in the whole tab: who it is, how long it has gone on, and round buttons for what FaceTime or Phone offers
/// at the moment. A FaceTime video call shows its picture behind them once that is turned on. The call itself is FaceTime's or Phone's:
/// macOS lets no other app carry the sound or the camera of a phone or FaceTime call, so these buttons press the ones in their window.
struct CallStage: View {
    let call: CallProgress
    let monitor: CallMonitor

    private var picture: CGSize? { monitor.mirror.size }

    var body: some View {
        Group {
            if let picture {
                video(picture)
            } else {
                // In the middle of the tab, both ways.
                VStack(spacing: 48) {
                    who
                    controls
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(PanelMetrics.contentInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Who and how long

    private var who: some View {
        VStack(spacing: 14) {
            Monogram(title: call.title, size: 96)
            VStack(spacing: 4) {
                Text(call.title).font(.system(size: 26, weight: .semibold)).displayTracking(26).lineLimit(1).minimumScaleFactor(0.7)
                status.font(.numeral(15, weight: .regular)).foregroundStyle(.secondary)
            }
            Text(Self.kind(call.kind)).font(.meta).foregroundStyle(.tertiary)
        }
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var status: some View {
        switch call.phase {
        case .asking: Text("Confirm the call in \(Self.app(call.kind)) if it asks")
        case .calling: Text("Calling…")
        case .connected(let start):
            TimelineView(.periodic(from: start, by: 1)) { time in Text(Self.length(time.date.timeIntervalSince(start))) }
        case .ended(let seconds): Text(seconds.map { "Ended · \(Self.length($0))" } ?? "No answer")
        }
    }

    // MARK: The buttons

    private var isOver: Bool { if case .ended = call.phase { true } else { false } }

    private var controls: some View {
        HStack(alignment: .top, spacing: 28) {
            let isMuted = monitor.isMuted ?? false
            RoundCallButton(symbol: isMuted ? "mic.slash.fill" : "mic.fill", title: isMuted ? "Unmute" : "Mute", isOn: isMuted,
                            isEnabled: monitor.isMuted != nil && !isOver, action: monitor.toggleMute)
                .help(monitor.isMuted == nil ? "\(Self.app(call.kind)) doesn’t offer this right now" : "")
            if call.kind == .faceTimeVideo {
                RoundCallButton(symbol: "video.fill", title: "Video Here", isEnabled: !isOver, action: monitor.turnOnVideo)
                    .help("Show FaceTime’s picture in this tab. macOS asks for permission first")
            }
            RoundCallButton(symbol: "macwindow", title: Self.app(call.kind), isEnabled: !isOver, action: monitor.showWindow)
                .help("Show the call in \(Self.app(call.kind)), for what isn’t offered here")
            RoundCallButton(symbol: "phone.down.fill", title: "End", role: .end, isEnabled: monitor.canHangUp && !isOver, action: monitor.hangUp)
        }
    }

    // MARK: Video

    /// FaceTime's picture as large as it fits, without FaceTime's own controls: its bands at the top and foot are left out, its picture of you
    /// is covered by Underlay's own, and anything else of FaceTime's over the picture is covered. The name is over the top, Underlay's
    /// buttons over the foot.
    private func video(_ size: CGSize) -> some View {
        let chrome = monitor.mirror.chrome
        let window = chrome?.window ?? CGSize(width: size.width / 2, height: size.height / 2)
        let shown = chrome?.shown ?? CGRect(origin: .zero, size: window)
        return GeometryReader { area in
            let scale = area.size.width / shown.width
            ZStack(alignment: .topLeading) {
                CallPicture(mirror: monitor.mirror)
                    .frame(width: window.width * scale, height: window.height * scale)
                    .offset(x: -shown.minX * scale, y: -shown.minY * scale)
                if let tile = chrome?.selfView {
                    // A little larger than FaceTime's, so that none of its edge shows.
                    let cover = tile.insetBy(dx: -2, dy: -2)
                    SelfCameraView()
                        .frame(width: cover.width * scale, height: cover.height * scale)
                        .clipShape(.rect(cornerRadius: min(cover.width, cover.height) * 0.12 * scale, style: .continuous))
                        .offset(x: (cover.minX - shown.minX) * scale, y: (cover.minY - shown.minY) * scale)
                        .accessibilityLabel("Your picture")
                }
                ForEach(Array((chrome?.others ?? []).enumerated()), id: \.offset) { _, rect in
                    RoundedRectangle(cornerRadius: 6 * scale, style: .continuous).fill(.black)
                        .frame(width: rect.width * scale, height: rect.height * scale)
                        .offset(x: (rect.minX - shown.minX) * scale, y: (rect.minY - shown.minY) * scale)
                }
            }
            .frame(width: area.size.width, height: area.size.height, alignment: .topLeading)
        }
        .aspectRatio(shown.size, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 14, style: .continuous))
        .overlay(alignment: .topLeading) {
            HStack(spacing: 8) {
                Text(call.title).font(.rowTitle).lineLimit(1)
                status.font(.meta).monospacedDigit().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(.ultraThinMaterial, in: .capsule)
            .padding(12)
        }
        .overlay(alignment: .bottom) {
            controls
                .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 8)
                .background(.ultraThinMaterial, in: .rect(cornerRadius: 22, style: .continuous))
                .padding(.bottom, 14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel("The picture of the FaceTime call")
    }

    // MARK: Words

    static func app(_ kind: Call.Kind) -> String { kind == .phone ? "Phone" : "FaceTime" }

    private static func kind(_ kind: Call.Kind) -> String {
        switch kind {
        case .phone: "Phone call through your iPhone"
        case .faceTimeAudio: "FaceTime audio"
        case .faceTimeVideo: "FaceTime video"
        }
    }

    static func length(_ seconds: TimeInterval) -> String {
        Duration.seconds(max(0, seconds)).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond))
    }
}

/// A round button under a call, with its name below it, as on a phone.
private struct RoundCallButton: View {
    enum Role { case normal, end }

    let symbol: String
    let title: String
    var isOn = false
    var role = Role.normal
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(role == .end || isOn ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
                    .frame(width: 58, height: 58)
                    .background(Circle().fill(fill))
                Text(title).font(.meta.weight(.medium)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
            }
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var fill: AnyShapeStyle {
        if role == .end { return AnyShapeStyle(Color.red) }
        return isOn ? AnyShapeStyle(Color.primary.opacity(0.55)) : AnyShapeStyle(Color.primary.opacity(0.1))
    }
}

/// The first letters of a name on a disc, or a figure for a number.
struct Monogram: View {
    let title: String
    let size: CGFloat

    var body: some View {
        Circle()
            .fill(LinearGradient(colors: [Color(white: 0.62), Color(white: 0.45)], startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay {
                if let letters = Self.letters(title) {
                    Text(letters).font(.system(size: size * 0.4, weight: .medium)).foregroundStyle(.white)
                } else {
                    Image(systemName: "person.fill").font(.system(size: size * 0.45)).foregroundStyle(.white.opacity(0.9))
                }
            }
            .accessibilityHidden(true)
    }

    /// "Sam Reed" is "SR"; a number or a group of names has none.
    static func letters(_ title: String) -> String? {
        guard !title.contains(","), title.first?.isLetter == true else { return nil }
        let words = title.split(separator: " ").filter { $0.first?.isLetter == true }
        let letters = words.prefix(2).compactMap(\.first).map(String.init).joined()
        return letters.isEmpty ? nil : letters.uppercased()
    }
}
