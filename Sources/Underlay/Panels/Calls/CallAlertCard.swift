import SwiftUI
import UnderlayCore

/// At the top of Front while a call rings or a phone call goes on: who it is, and the call alert's own buttons.
struct CallAlertCard: View {
    let watch: CallAlertWatch
    let overlay: OverlayState
    /// After Answer took: FaceTime then opens its window, which Front must not cover.
    let answered: (RingingCall) -> Void

    var body: some View {
        Group {
            if let call = watch.call, overlay.isInteractive { card(call) }
        }
        .animation(.smooth(duration: 0.3), value: watch.call)
        .animation(.smooth(duration: 0.2), value: watch.problem)
    }

    private func card(_ call: RingingCall) -> some View {
        HStack(spacing: 14) {
            Image(systemName: call.isVideo ? "video.fill" : "phone.fill")
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(Circle().fill(Color.green.gradient))
                .symbolEffect(.pulse, options: .repeating, isActive: call.stage == .ringing)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(call.caller).font(.system(size: 16, weight: .bold, design: .rounded)).lineLimit(1)
                Text(watch.problem ?? call.note).font(.callout).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(minWidth: 140, maxWidth: 300, alignment: .leading)
            HStack(spacing: 10) {
                switch call.stage {
                case .ringing:
                    if call.buttons.contains(.decline) { round("Decline", "phone.down.fill", .red) { watch.press(.decline) } }
                    if call.buttons.contains(.answer) {
                        round("Answer", call.isVideo ? "video.fill" : "phone.fill", .green) {
                            watch.press(.answer) { if $0 { answered(call) } }
                        }
                    }
                case .talking:
                    if call.buttons.contains(.mute) { round("Mute", "mic.slash.fill", .gray) { watch.press(.mute) } }
                    if call.buttons.contains(.end) { round("End", "phone.down.fill", .red) { watch.press(.end) } }
                }
            }
        }
        .padding(.vertical, 12)
        .padding(.leading, 14)
        .padding(.trailing, 16)
        // Frosted under the glass, so the dates behind it don't show through the name.
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .glassCard(28)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(call.stage == .ringing ? "Incoming call from \(call.caller)" : "Call with \(call.caller)")
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private func round(_ title: String, _ symbol: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Circle().fill(color.gradient))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }
}
