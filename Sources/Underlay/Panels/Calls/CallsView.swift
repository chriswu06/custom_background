import AppKit
import SwiftUI
import UnderlayCore

struct CallsView: View {
    @Bindable var model: CallsModel
    let contacts: ContactsBook
    let search: CallsSearch
    let context: PanelContext
    @FocusState private var isSearching: Bool

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Calls", overlay: context.overlay)
            if let call = CallMonitor.shared.call { CurrentCall(call: call, monitor: .shared) }
            if let problem = model.problem { ErrorBannerView(message: problem, dismiss: model.dismissProblem) }
            if let problem = CallMonitor.shared.mirror.problem { ErrorBannerView(message: problem) { CallMonitor.shared.mirror.forget() } }
            if let size = CallMonitor.shared.mirror.size {
                CallPicture(mirror: CallMonitor.shared.mirror)
                    .aspectRatio(size, contentMode: .fit)
                    .clipShape(.rect(cornerRadius: 12))
                    .padding(.horizontal, PanelMetrics.sidePadding)
                    .padding(.bottom, 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("The picture of the FaceTime call")
            } else {
                history
            }
        }
        .onChange(of: contacts.names, initial: true) { model.names = contacts.names }
        .onChange(of: search.focusCount) { isSearching = true }
    }

    private var history: some View {
        VStack(spacing: 0) {
            controls
            // Calling works without the history too.
            if !model.search.isEmpty || model.status == .ready { list } else { state }
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            TextField("Name or number", text: $model.search)
                .textFieldStyle(.roundedBorder)
                .focused($isSearching)
                .frame(maxWidth: 260)
            Picker("Show", selection: $model.onlyMissed) {
                Text("All").tag(false)
                Text("Missed").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            if contacts.access == .notDetermined {
                Button("Show Names from Contacts…") { contacts.ask() }.controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .inColumn()
    }

    @ViewBuilder private var state: some View {
        Group {
            if case .unavailable(let error) = model.status {
                ContentUnavailableView {
                    Label(error == .notPermitted ? "The Call List Needs Full Disk Access" : "Your Calls Can’t Be Shown", systemImage: error == .notPermitted ? "lock" : "phone")
                } description: {
                    Text((error == .notPermitted
                        ? "Underlay only reads the call history: it changes nothing, keeps no copy and sends it nowhere. Turn Underlay on in System Settings → Privacy & Security → Full Disk Access. macOS may ask you to reopen Underlay."
                        : error.callsAdvice) + "\n\nYou can still type a name or number above to call it.")
                } actions: {
                    if error == .notPermitted {
                        Button("Open System Settings…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!)
                            context.showTranslucent()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            } else {
                ProgressView().controlSize(.small).accessibilityLabel("Reading your calls")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var list: some View {
        let groups = model.groups, people = model.people
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                if !people.isEmpty {
                    Text("Call").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
                    ForEach(people) { person in
                        CallRow(symbol: "person.circle", title: person.name ?? person.address, details: person.name == nil ? "" : ContactNames.readable(person.address), time: "", isMissed: false,
                                address: person.address, preferred: nil, call: model.call)
                    }
                    if !groups.isEmpty { Text("Recent").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 8).padding(.top, 8) }
                }
                ForEach(groups) { group in
                    let call = group.latest, title = call.title(model.names)
                    CallRow(symbol: Self.symbol(call), title: group.calls.count > 1 ? "\(title) (\(group.calls.count))" : title, details: details(call),
                            time: MessageTimes.short(call.date), isMissed: call.outcome == .missed, address: call.people.count == 1 ? call.people[0] : nil, preferred: call.kind, call: model.call)
                        .help("\(MessageTimes.day(call.date)) \(MessageTimes.clock(call.date))")
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 12)
            .inColumn()
        }
        .overlay {
            if groups.isEmpty, people.isEmpty {
                Text(!model.search.isEmpty ? "Nobody found" : model.onlyMissed ? "No missed calls" : "No calls").foregroundStyle(.secondary)
            }
        }
    }

    private func details(_ call: Call) -> String {
        let kind = switch call.kind {
        case .phone: "Phone"
        case .faceTimeAudio: "FaceTime audio"
        case .faceTimeVideo: "FaceTime video"
        }
        let outcome = switch call.outcome {
        case .missed: "Missed"
        case .incoming: "Incoming"
        case .outgoing: "Outgoing"
        case .answeredElsewhere: "Answered on another device"
        case .cancelled: "Not answered"
        }
        let length = call.duration > 0 ? Duration.seconds(call.duration.rounded()).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2).locale(Locale(identifier: "en_US"))) : ""
        return [outcome, kind, length, call.isFiltered ? "Silenced" : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private static func symbol(_ call: Call) -> String {
        switch call.outcome {
        case .missed: "phone.down"
        case .incoming, .answeredElsewhere: "phone.arrow.down.left"
        case .outgoing, .cancelled: "phone.arrow.up.right"
        }
    }
}

/// The call that was started here.
private struct CurrentCall: View {
    let call: CallProgress
    let monitor: CallMonitor

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: call.kind == .faceTimeVideo ? "video.fill" : "phone.fill").foregroundStyle(call.isPlaced ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)).frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(call.title).fontWeight(.semibold).lineLimit(1)
                status.font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if call.isPlaced {
                if let isMuted = monitor.isMuted {
                    Button(isMuted ? "Unmute" : "Mute", systemImage: isMuted ? "mic.slash.fill" : "mic.fill", action: monitor.toggleMute)
                }
                if call.kind == .faceTimeVideo, !(monitor.showsVideo && monitor.canShowVideo) {
                    Button("Show Video Here…", systemImage: "video", action: monitor.turnOnVideo).help("Show FaceTime’s picture in this tab. macOS asks for permission first")
                }
                Button("Show Window", systemImage: "macwindow", action: monitor.showWindow).help("Show the call in FaceTime or Phone")
                if monitor.canHangUp { Button("Hang Up", systemImage: "phone.down.fill", action: monitor.hangUp).tint(.red).buttonStyle(.borderedProminent) }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.primary.opacity(0.08), in: .rect(cornerRadius: 10))
        .padding(.horizontal, PanelMetrics.sidePadding)
        .padding(.vertical, 6)
    }

    @ViewBuilder private var status: some View {
        switch call.phase {
        case .asking: Text("Confirm the call in FaceTime or Phone if it asks")
        case .calling: Text("Calling…")
        case .connected(let start):
            TimelineView(.periodic(from: start, by: 1)) { time in Text("Connected · \(Self.length(time.date.timeIntervalSince(start)))") }
        case .ended(let seconds): Text(seconds.map { "Ended · \(Self.length($0))" } ?? "No answer")
        }
    }

    private static func length(_ seconds: TimeInterval) -> String { Duration.seconds(max(0, seconds)).formatted(.time(pattern: seconds < 3600 ? .minuteSecond : .hourMinuteSecond)) }
}

private struct CallRow: View {
    let symbol: String
    let title: String
    let details: String
    let time: String
    let isMissed: Bool
    /// Nil if there is nobody, or more than one person, to call.
    let address: String?
    /// How it was called before.
    let preferred: Call.Kind?
    let call: (String, Call.Kind) -> Void

    var body: some View {
        HStack(spacing: 10) {
            Group {
                // Red text is hard to read on the blurred background.
                if isMissed { Image(systemName: "phone.down.circle.fill").font(.title3).symbolRenderingMode(.palette).foregroundStyle(.white, .red) } else {
                    Image(systemName: symbol).foregroundStyle(.secondary)
                }
            }
            .frame(width: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).fontWeight(isMissed ? .semibold : .medium).lineLimit(1)
                if !details.isEmpty { Text(details).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            Text(time).font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                if let address {
                    ForEach([Call.Kind.phone, .faceTimeAudio, .faceTimeVideo], id: \.self) { kind in
                        let isPossible = CallLink.url(kind, address) != nil
                        Button { call(address, kind) } label: { Image(systemName: Self.symbol(kind)).frame(width: 26, height: 22) }
                            .foregroundStyle(kind == preferred ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                            .help(Self.title(kind))
                            .accessibilityLabel("\(Self.title(kind)), \(title)")
                            .disabled(!isPossible)
                            .opacity(isPossible ? 1 : 0)
                    }
                }
            }
            .buttonStyle(.borderless)
            .frame(width: 92, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
    }

    private static func symbol(_ kind: Call.Kind) -> String {
        switch kind {
        case .phone: "phone.fill"
        case .faceTimeAudio: "phone.badge.waveform.fill"
        case .faceTimeVideo: "video.fill"
        }
    }

    private static func title(_ kind: Call.Kind) -> String {
        switch kind {
        case .phone: "Call with your iPhone"
        case .faceTimeAudio: "FaceTime audio"
        case .faceTimeVideo: "FaceTime video"
        }
    }
}
