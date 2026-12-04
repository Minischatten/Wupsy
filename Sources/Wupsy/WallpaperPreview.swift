import AppKit
import SwiftUI

struct WallpaperPreview: View {
    let item: Wallpaper
    var maxPixel: Int = 480
    var fit = false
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
            let loaded = await ImageLoader.shared.thumbnail(item, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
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
        .onDisappear { image = nil }
    }
}
