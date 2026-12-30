import SwiftUI

private enum ShareFormat: String, CaseIterable {
    case story = "Story · 9:16"
    case square = "Square · 1:1"

    var height: CGFloat { self == .story ? 640 : 360 }
}

struct EventShareCard: View {
    let event: CountdownEvent

    @Environment(\.dismiss) private var dismiss
    @State private var format = ShareFormat.story
    @State private var rendered: UIImage?
    @State private var failed = false
    @State private var now = Date()

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Picker("Shape", selection: $format) {
                    ForEach(ShareFormat.allCases, id: \.self) { format in
                        Text(format.rawValue).tag(format)
                    }
                }
                .pickerStyle(.segmented)
                if event.isPrivate {
                    Label("Anyone you share this image with can see the countdown.", systemImage: "lock.open")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let rendered {
                    let image = Image(uiImage: rendered)
                    image.resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel(event.title)
                    ShareLink(item: image, preview: SharePreview(event.title, image: image)) {
                        Label("Share Card", systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.borderedProminent)
                } else if failed {
                    ContentUnavailableView("Couldn’t render the card", systemImage: "photo")
                    Button("Try Again") { render() }
                } else {
                    ProgressView().frame(maxHeight: .infinity)
                }
            }
            .padding()
            .frame(maxWidth: 520)
            .navigationTitle("Share Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
            .onChange(of: format, initial: true) { _, _ in render() }
        }
    }

    @MainActor private func render() {
        let reading = EventReading(event, at: now)
        let artwork = VStack(spacing: 0) {
            HStack {
                Image(systemName: event.motif).font(.system(size: 19, weight: .medium))
                    .padding(11)
                    .background(.white.opacity(0.18), in: Circle())
                Spacer()
                Text("Daymark").font(.headline.weight(.semibold))
            }
            Spacer(minLength: 8)
            Text(reading.value)
                .font(.system(size: format == .story ? 114 : 86, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.32)
                .lineLimit(1)
                .monospacedDigit()
            if !reading.unit.isEmpty {
                Text(reading.unit).font(.title3.bold())
            }
            Spacer(minLength: 12)
            Text(event.title)
                .font(.system(size: 30, weight: .bold))
                .lineLimit(3)
                .minimumScaleFactor(0.65)
                .multilineTextAlignment(.center)
            Text(reading.date)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.top, 6)
        }
        .padding(.horizontal, 25)
        .padding(.vertical, format == .story ? 54 : 24)
        .frame(width: 360, height: format.height)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
        .background { EventBackdrop(event: event) }
        .environment(\.dynamicTypeSize, .large)
        .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: artwork)
        renderer.scale = 3
        rendered = renderer.uiImage
        failed = rendered == nil
    }
}
