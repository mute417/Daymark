import AVKit
import CoreTransferable
import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum MemoryMedia: Identifiable, Sendable {
    case photo(Data)
    case video(Data, String)

    var id: String {
        switch self {
        case .photo: "Photo"
        case .video: "Video"
        }
    }

    // Never pass a file name from a backup directly to the file system.
    static func fileExtension(_ value: String?) -> String {
        let ext = value?.lowercased() ?? ""
        return ["mov", "mp4", "m4v"].contains(ext) ? ext : "mov"
    }

    static func attachments(photo: Data?, video: Data?, fileType: String?) -> [Self] {
        var result: [Self] = []
        if let photo { result.append(.photo(photo)) }
        if let video { result.append(.video(video, fileExtension(fileType))) }
        return result
    }

    static func all(for event: CountdownEvent) -> [Self] {
        var items: [Self] = []
        if let cover = event.photoData { items.append(.photo(cover)) }
        for memory in event.memories {
            items.append(contentsOf: attachments(photo: memory.photoData, video: memory.videoData,
                                                fileType: memory.videoExtension))
        }
        return items
    }

    enum Failure: LocalizedError {
        case tooLarge, denied, empty
        var errorDescription: String? {
            switch self {
            case .tooLarge: "Choose a video up to 64 MB, or trim the clip in Photos first."
            case .denied: "Allow Daymark to add to Photos in Settings. Your media is still in Daymark."
            case .empty: "No media was available to save."
            }
        }
    }

    /// One Photos transaction. A caller may delete its own copy only after
    /// Photos has confirmed the entire batch, including all videos.
    static func save(_ items: [Self]) async throws {
        guard !items.isEmpty else { throw Failure.empty }
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw Failure.denied }
        try await PHPhotoLibrary.shared().performChanges {
            for item in items {
                let request = PHAssetCreationRequest.forAsset()
                let options = PHAssetResourceCreationOptions()
                switch item {
                case .photo(let data):
                    options.originalFilename = "Daymark-\(UUID().uuidString).jpg"
                    request.addResource(with: .photo, data: data, options: options)
                case .video(let data, let ext):
                    options.originalFilename = "Daymark-\(UUID().uuidString).\(fileExtension(ext))"
                    request.addResource(with: .video, data: data, options: options)
                }
            }
        }
    }
}

struct PickedMovie: Transferable, Sendable {
    let data: Data
    let fileType: String
    let poster: Data?

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let url = received.file
            let length = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard length > 0 else { throw MemoryMedia.Failure.empty }
            guard length <= 64_000_000 else { throw MemoryMedia.Failure.tooLarge }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 640, height: 640)
            var poster: Data?
            if let frame = try? await generator.image(at: .zero) {
                poster = UIImage(cgImage: frame.image).jpegData(compressionQuality: 0.8)
            }
            try Task.checkCancellation()
            // The picker owns the source URL. Copy the bytes before returning.
            return PickedMovie(data: try Data(contentsOf: url),
                               fileType: MemoryMedia.fileExtension(url.pathExtension), poster: poster)
        }
    }
}

struct SaveMediaButton: View {
    let items: [MemoryMedia]
    @State private var busy = false
    @State private var message: String?
    @State private var saved = false

    var body: some View {
        Button {
            busy = true
            Task {
                defer { busy = false }
                do {
                    try await MemoryMedia.save(items)
                    saved = true
                    message = "A copy was added to your Photos library."
                } catch {
                    saved = false
                    message = error.localizedDescription
                }
            }
        } label: {
            if busy { ProgressView() }
            else { Label("Save to Photos", systemImage: "square.and.arrow.down") }
        }
        .disabled(items.isEmpty || busy)
        .alert(saved ? "Saved to Photos" : "Couldn’t save to Photos",
               isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }
}

struct MediaViewer: View {
    let item: MemoryMedia
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var player: AVPlayer?
    @State private var file: URL?
    @State private var failed = false
    @State private var zoom: CGFloat = 1
    @GestureState private var magnification: CGFloat = 1

    var body: some View {
        NavigationStack {
            Group {
                switch item {
                case .photo(let data):
                    if let image = UIImage(data: data) {
                        GeometryReader { proxy in
                            let scale = min(5, max(1, zoom * magnification))
                            ScrollView([.horizontal, .vertical], showsIndicators: false) {
                                Image(uiImage: image).resizable().scaledToFit()
                                    .frame(width: proxy.size.width * scale, height: proxy.size.height * scale)
                                    .onTapGesture(count: 2) { zoom = zoom > 1 ? 1 : 2 }
                            }
                            .simultaneousGesture(MagnifyGesture()
                                .updating($magnification) { value, state, _ in state = value.magnification }
                                .onEnded { zoom = min(5, max(1, zoom * $0.magnification)) })
                        }
                    } else { Text("Couldn’t open this photo.") }
                case .video(let data, let ext):
                    if let player {
                        VideoPlayer(player: player)
                    } else if failed {
                        Text("Couldn’t open this video.")
                    } else {
                        ProgressView().task { await prepareVideo(data, ext: ext) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
            .navigationTitle(item.id)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) { SaveMediaButton(items: [item]) }
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: phase) { _, state in if state != .active { player?.pause() } }
        .onDisappear {
            player?.pause()
            player = nil
            if let file { try? FileManager.default.removeItem(at: file) }
        }
    }

    private func prepareVideo(_ data: Data, ext: String) async {
        let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(MemoryMedia.fileExtension(ext))
        do {
            try await Task.detached(priority: .userInitiated) {
                try data.write(to: url, options: [.atomic, .completeFileProtection])
            }.value
            guard !Task.isCancelled else { try? FileManager.default.removeItem(at: url); return }
            file = url
            let video = AVPlayer(url: url)
            player = video
            video.play()
        } catch { failed = true }
    }
}
