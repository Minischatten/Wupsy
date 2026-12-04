import AppKit
import SwiftUI

struct WallpaperPreview: View {
    let item: Wallpaper
    var maxPixel: Int = 480
    var fit = false
    @Environment(\.webThumbnails) private var webThumbnails
    @State private var image: NSImage?
    @State private var revision = UUID()
    /// Why a stored picture is not decoded. The entry itself stays unchanged.
    @State private var refusal: MediaResourceError?
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.25, green: 0.13, blue: 0.4),
                        Color(red: 0.12, green: 0.1, blue: 0.22), .black,
                    ], startPoint: .topLeading, endPoint: .bottomTrailing)
                if let image {
                    if fit {
                        Image(nsImage: image).resizable().scaledToFit().frame(
                            width: geometry.size.width, height: geometry.size.height)
                    } else {
                        Image(nsImage: image).resizable().scaledToFill().frame(
                            width: geometry.size.width, height: geometry.size.height
                        ).clipped()
                    }
                } else if let refusal {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 38, weight: .ultraLight))
                        .foregroundStyle(.white.opacity(0.7))
                        .help(refusal.localized())
                        .accessibilityLabel(refusal.localized())
                } else {
                    Image(
                        systemName: item.kind == .video
                            ? "play.rectangle" : item.kind == .web ? "globe" : "photo"
                    ).font(.system(size: 38, weight: .ultraLight)).foregroundStyle(
                        .white.opacity(0.5))
                }
            }
        }
        .task(id: "\(item.id)|\(item.path)|\(maxPixel)|\(revision)") {
            var loaded = await ImageLoader.shared.thumbnail(item, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            if loaded == nil, let webThumbnails, item.usesGeneratedWebThumbnail {
                // The placeholder stays while the picture is made.
                image = nil
                loaded = await generatedPicture(webThumbnails)
                guard !Task.isCancelled else { return }
            }
            var reason: MediaResourceError?
            if loaded == nil, item.kind == .image || item.isGIF {
                let url = item.url
                reason = await Task.detached { MediaResourceCheck.rejection(url) }.value
                guard !Task.isCancelled else { return }
            }
            refusal = reason
            image = loaded
        }
        .onReceive(NotificationCenter.default.publisher(for: .wssPreviewCommitted)) {
            notification in
            if notification.object as? UUID == item.id { revision = UUID() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .webThumbnailsResumed)) {
            notification in
            if image == nil, item.kind == .web,
                notification.object as AnyObject? === webThumbnails
            {
                revision = UUID()
            }
        }
        .onDisappear { image = nil }
    }
    private func generatedPicture(_ store: WebThumbnailStore) async -> NSImage? {
        // The second round only follows a stored file that could not be decoded.
        for _ in 1...2 {
            guard let url = await store.thumbnail(for: item), !Task.isCancelled else { return nil }
            let file = Wallpaper(
                title: item.title, path: url.path, root: url.deletingLastPathComponent().path,
                kind: .image)
            if let picture = await ImageLoader.shared.thumbnail(file, maxPixel: maxPixel) {
                return picture
            }
            guard !Task.isCancelled else { return nil }
            store.reject(url)
        }
        return nil
    }
}
