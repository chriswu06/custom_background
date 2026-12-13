import SwiftUI
import UnderlayCore

struct PhotosView: View {
    let model: PhotosModel
    let zoomer: PhotoZoomer
    let overlay: OverlayState

    var body: some View {
        VStack(spacing: 0) {
            PanelHeader(title: title, overlay: overlay) {
                if model.access.canRead {
                    if model.viewer.isOpen { viewerControls } else { gridControls }
                }
            }
            if let problem = model.problem {
                ErrorBannerView(message: problem, dismiss: model.dismissProblem).help(problem)
            }
            if model.access.canRead {
                if model.access == .some { PartialAccessNote(change: model.openPrivacySettings) }
                library
            } else {
                PhotosAccessView(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var title: String {
        model.albumID == .all ? "Photos" : model.album?.title ?? "Photos"
    }

    private var library: some View {
        ZStack {
            HStack(spacing: 0) {
                if model.showsAlbums {
                    AlbumList(model: model).frame(width: 192)
                    Divider()
                }
                PhotoGridArea(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // Kept behind the large photo, so that it is still at the same place afterwards.
            .opacity(model.viewer.isOpen ? 0 : 1)
            .allowsHitTesting(!model.viewer.isOpen)
            .accessibilityHidden(model.viewer.isOpen)
            if model.viewer.isOpen { PhotoViewerView(model: model, viewer: model.viewer, zoomer: zoomer) }
        }
        .overlay(alignment: .bottom) {
            if let activity = model.activity {
                Text(activity)
                    .monospacedDigit()
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: .capsule)
                    .padding(.bottom, 48)
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
    }

    // MARK: Header

    @ViewBuilder private var gridControls: some View {
        @Bindable var model = model
        HStack(spacing: 5) {
            Image(systemName: "photo").imageScale(.small)
            Slider(value: $model.size, in: PhotoGridLayout.sizes) { Text("Photo size") }
                .labelsHidden()
                .controlSize(.mini)
                .frame(width: 84)
            Image(systemName: "photo").imageScale(.large)
        }
        .foregroundStyle(.secondary)
        .help("Size of the photos")
        Button { model.showsAlbums.toggle() } label: { Image(systemName: "sidebar.left") }
            .help(model.showsAlbums ? "Hide the albums" : "Show the albums")
            .accessibilityLabel(model.showsAlbums ? "Hide albums" : "Show albums")
    }

    @ViewBuilder private var viewerControls: some View {
        Text("\((model.viewer.index + 1).formatted()) of \(model.viewer.count.formatted())")
            .font(.callout).monospacedDigit().foregroundStyle(.secondary).lineLimit(1)
        Button { model.step(-1) } label: { Image(systemName: "chevron.left") }
            .disabled(!model.viewer.hasPrevious)
            .help("Previous (←)")
            .accessibilityLabel("Previous")
        Button { model.step(1) } label: { Image(systemName: "chevron.right") }
            .disabled(!model.viewer.hasNext)
            .help("Next (→)")
            .accessibilityLabel("Next")
        Button { model.closeViewer() } label: { Image(systemName: "xmark") }
            .help("Back to the grid (Esc)")
            .accessibilityLabel("Back to the grid")
    }
}

/// The built-in albums, then the user's and the shared ones.
private struct AlbumList: View {
    let model: PhotosModel

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 1) {
                ForEach(model.albums.filter { !$0.isUsers }) { row($0) }
                section("Albums", model.albums.filter { $0.isUsers && !$0.isShared })
                section("Shared Albums", model.albums.filter(\.isShared))
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
    }

    @ViewBuilder private func section(_ title: String, _ albums: [PhotoAlbum]) -> some View {
        if !albums.isEmpty {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.top, 12)
                .padding(.horizontal, 8)
                .accessibilityAddTraits(.isHeader)
            ForEach(albums) { row($0) }
        }
    }

    private func row(_ album: PhotoAlbum) -> some View {
        let isSelected = album.id == model.albumID
        return Button { model.select(album.id) } label: {
            HStack(spacing: 6) {
                Image(systemName: Self.symbol(album)).foregroundStyle(Color.accentColor).frame(width: 18)
                Text(album.title).lineLimit(1)
                Spacer(minLength: 4)
                Text(album.count.formatted()).font(.callout).lineLimit(1).fixedSize().foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(.primary.opacity(isSelected ? 0.12 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(album.title)
        .accessibilityLabel(album.title)
        .accessibilityValue(album.count == 1 ? "1 item" : "\(album.count.formatted()) items")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private static func symbol(_ album: PhotoAlbum) -> String {
        switch album.id {
        case .all: "photo.on.rectangle"
        case .favorites: "heart"
        case .videos: "video"
        case .screenshots: "camera.viewfinder"
        case .album: album.isShared ? "person.2" : "rectangle.stack"
        }
    }
}

private struct PhotoGridArea: View {
    let model: PhotosModel

    var body: some View {
        if let grid = model.grid {
            if grid.list.count == 0 {
                ContentUnavailableView(model.access == .some && model.albumID == .all ? "No Photos Chosen" : "No Photos", systemImage: "photo.on.rectangle",
                                       description: Text(model.albumID == .all ? "Photos on this Mac will show up here." : "There is nothing in this album."))
            } else {
                PhotoGridView(model: model, list: grid.list, sections: model.sections, showsMonths: model.showsMonths,
                              size: model.size, selection: model.viewer.isOpen ? nil : model.selection?.id)
            }
        } else {
            ProgressView().controlSize(.small).accessibilityLabel("Reading the photos")
        }
    }
}

private struct PartialAccessNote: View {
    let change: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
            Text("These are only the photos you let Underlay see.").font(.callout).lineLimit(2)
            Spacer(minLength: 8)
            Button("Change…", action: change)
                .controlSize(.small)
                .help("Opens System Settings → Privacy & Security → Photos")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(.primary.opacity(0.06))
    }
}

/// What to do before there is anything to see.
private struct PhotosAccessView: View {
    let model: PhotosModel

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: model.access == .notAsked ? "photo.on.rectangle" : "lock")
        } description: {
            Text(description)
        } actions: {
            switch model.access {
            case .notAsked:
                Button("Show My Photos…") { Task { await model.askForAccess() } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isAsking)
            case .refused:
                Button("Open System Settings…") { model.openPrivacySettings() }
            case .all, .some, .restricted:
                EmptyView()
            }
        }
    }

    private var title: String {
        switch model.access {
        case .notAsked: "See Your Photos Here"
        case .restricted: "Photos Aren’t Available"
        default: "Underlay Can’t See Your Photos"
        }
    }

    private var description: String {
        switch model.access {
        case .notAsked: "macOS will ask whether Underlay may use your photo library, and you can choose all photos or only some. macOS has no permission for looking only, so its question sounds like more. Underlay never changes, deletes or uploads anything."
        case .restricted: "This Mac’s settings don’t let apps use the photo library, for example because an organization manages it."
        default: "In System Settings → Privacy & Security → Photos, turn on Underlay. macOS may ask you to reopen it."
        }
    }
}
