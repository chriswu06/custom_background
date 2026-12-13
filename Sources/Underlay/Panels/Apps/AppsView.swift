import SwiftUI
import UnderlayCore

struct AppsView: View {
    let library: AppLibrary
    let overlay: OverlayState
    let searchField: AppSearchField
    @State private var icons = AppIcons()

    private static let tileWidth = 96.0
    private static let spacing = 4.0

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: "Apps", overlay: overlay) {
                AppSearchFieldView(field: searchField, query: library.query).frame(width: 200)
            }
            if let problem = library.problem {
                ErrorBannerView(message: problem, dismiss: library.dismissProblem)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) { progress }
        }
    }

    @ViewBuilder private var content: some View {
        if !library.results.isEmpty {
            GeometryReader { area in
                grid(columns: AppLibrary.columns(width: area.size.width - 2 * PanelMetrics.sidePadding,
                                                 tile: Self.tileWidth, spacing: Self.spacing))
            }
        } else if !library.hasScanned {
            ProgressView().controlSize(.small)
        } else if library.query.isEmpty {
            ContentUnavailableView("No Apps", systemImage: "square.grid.3x3",
                                   description: Text("There are no apps in the Applications folders."))
        } else {
            ContentUnavailableView("No app matches “\(library.query)”", systemImage: "magnifyingglass")
        }
    }

    private func grid(columns: Int) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: columns),
                          spacing: Self.spacing) {
                    ForEach(library.results) { app in
                        AppTile(app: app, isRunning: library.isRunning(app), isSelected: app.id == library.selection,
                                icons: icons) { action in
                            Task { await library.perform(action, app) }
                        }
                    }
                }
                .padding(.horizontal, PanelMetrics.sidePadding)
                .padding(.bottom, PanelMetrics.sidePadding)
            }
            .onChange(of: columns, initial: true) { library.columns = columns }
            .onChange(of: library.query) {
                if let first = library.results.first { scroll.scrollTo(first.id, anchor: .top) }
            }
            .onChange(of: library.selection) { _, id in
                if let id { scroll.scrollTo(id) }
            }
        }
    }

    @ViewBuilder private var progress: some View {
        if let text = library.progress {
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(text)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(.regularMaterial, in: .capsule)
            .padding(16)
        }
    }
}

/// An app's icon and name, with a dot while it runs, as in the Dock.
private struct AppTile: View {
    let app: InstalledApp
    let isRunning: Bool
    let isSelected: Bool
    let icons: AppIcons
    let perform: (AppAction) -> Void

    @State private var icon: CGImage?
    @State private var isHovered = false

    var body: some View {
        Button { perform(.open) } label: {
            VStack(spacing: 3) {
                picture.frame(width: AppIcons.size, height: AppIcons.size)
                Circle().fill(.secondary).frame(width: 4, height: 4).opacity(isRunning ? 1 : 0)
                Text(app.name)
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .lineLimit(hasSeveralWords ? 2 : 1)
                    .minimumScaleFactor(hasSeveralWords ? 1 : 0.8)
                    .frame(height: 36, alignment: .top)
            }
            .padding(.horizontal, 4)
            .padding(.top, 8)
            .padding(.bottom, 4)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 10).fill(background))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Open") { perform(.open) }
            Button("Show in Finder") { perform(.reveal) }
        }
        .help(app.name)
        .accessibilityLabel(app.name)
        .accessibilityValue(isRunning ? "Running" : "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .task(id: app) { icon = await icons.load(app) ?? icon }
    }

    @ViewBuilder private var picture: some View {
        if let image = icon ?? icons.cached(app) {
            Image(decorative: image, scale: 2).resizable()
        } else {
            RoundedRectangle(cornerRadius: 14).fill(.quaternary).padding(6)
        }
    }

    /// A single long word gets smaller instead of a second line, where it would be broken with a hyphen.
    private var hasSeveralWords: Bool { app.name.contains { $0 == " " || $0 == "-" } }

    private var background: Color {
        isSelected ? .accentColor.opacity(0.3) : .primary.opacity(isHovered ? 0.08 : 0)
    }
}
