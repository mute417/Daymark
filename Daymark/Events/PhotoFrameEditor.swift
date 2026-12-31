import SwiftUI

struct PhotoFrameRequest: Identifiable {
    let id = UUID()
    let data: Data
    let image: UIImage
    let initial: PhotoCrop

    init?(data: Data, initial: PhotoCrop = PhotoCrop()) {
        guard let image = UIImage(data: data) else { return nil }
        self.data = data
        self.image = image
        self.initial = initial
    }
}

struct PhotoFrameEditor: View {
    let request: PhotoFrameRequest
    let onDone: (PhotoCrop) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var crop: PhotoCrop
    @State private var aspect: CGFloat = 2.35
    @GestureState private var drag: CGSize = .zero
    @GestureState private var scale: CGFloat = 1

    init(request: PhotoFrameRequest, onDone: @escaping (PhotoCrop) -> Void) {
        self.request = request
        self.onDone = onDone
        _crop = State(initialValue: request.initial)
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let compact = proxy.size.height < 420
                let space = max(90, proxy.size.height - (compact ? 116 : 206))
                let width = max(60, min(proxy.size.width - 32, space * aspect, 720))
                let size = CGSize(width: width, height: width / aspect)
                VStack(spacing: compact ? 6 : 18) {
                    Picker("Preview", selection: $aspect) {
                        Text("Bar").tag(CGFloat(2.35))
                        Text("Hero").tag(CGFloat(1.75))
                        Text("Tile").tag(CGFloat(1))
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 360).padding(.horizontal, 16)
                    Spacer(minLength: 1)
                    frame(size)
                    Spacer(minLength: 1)
                    if !compact {
                        Text("Drag to position • Pinch to zoom")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    controls(size)
                }
                .padding(.vertical, compact ? 4 : 18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color(hex: "0B1020").ignoresSafeArea())
            .navigationTitle("Frame Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { onDone(crop); dismiss() }.accessibilityIdentifier("crop.done")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func frame(_ size: CGSize) -> some View {
        let live = crop.adjusted(source: request.image.size, frame: size, drag: drag, scale: scale)
        return FramedImage(image: request.image, crop: live)
            .frame(width: size.width, height: size.height)
            .overlay {
                Canvas { context, bounds in
                    var grid = Path()
                    for i in 1...2 {
                        let x = bounds.width * CGFloat(i) / 3
                        let y = bounds.height * CGFloat(i) / 3
                        grid.move(to: CGPoint(x: x, y: 0))
                        grid.addLine(to: CGPoint(x: x, y: bounds.height))
                        grid.move(to: CGPoint(x: 0, y: y))
                        grid.addLine(to: CGPoint(x: bounds.width, y: y))
                    }
                    context.stroke(grid, with: .color(.white.opacity(0.54)), lineWidth: 0.7)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white, lineWidth: 2) }
            .contentShape(Rectangle())
            .gesture(DragGesture()
                .updating($drag) { value, state, _ in state = value.translation }
                .onEnded { value in crop = crop.adjusted(source: request.image.size, frame: size, drag: value.translation) })
            .simultaneousGesture(MagnifyGesture()
                .updating($scale) { value, state, _ in state = value.magnification }
                .onEnded { value in crop = crop.adjusted(source: request.image.size, frame: size, scale: value.magnification) })
            .onTapGesture(count: 2) { crop = PhotoCrop() }
            .accessibilityElement(children: .ignore)
            .accessibilityHidden(false)
            .accessibilityIdentifier("crop.frame")
            .accessibilityLabel("Photo frame")
            .accessibilityAction(named: "Move left") { pan(-20, 0, size) }
            .accessibilityAction(named: "Move right") { pan(20, 0, size) }
            .accessibilityAction(named: "Move up") { pan(0, -20, size) }
            .accessibilityAction(named: "Move down") { pan(0, 20, size) }
    }

    private func pan(_ dx: CGFloat, _ dy: CGFloat, _ bounds: CGSize) {
        crop = crop.adjusted(source: request.image.size, frame: bounds, drag: CGSize(width: dx, height: dy))
    }

    private func controls(_ size: CGSize) -> some View {
        HStack(spacing: 12) {
            Button {
                crop = crop.adjusted(source: request.image.size, frame: size, scale: 0.8)
            } label: { Image(systemName: "minus.magnifyingglass").frame(width: 44, height: 44) }
            .accessibilityLabel("Zoom out").disabled(crop.zoom <= 1)
            Text(crop.zoom, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit().font(.headline).frame(minWidth: 58)
            Button {
                crop = crop.adjusted(source: request.image.size, frame: size, scale: 1.25)
            } label: { Image(systemName: "plus.magnifyingglass").frame(width: 44, height: 44) }
            .accessibilityLabel("Zoom in").accessibilityIdentifier("crop.zoomIn").disabled(crop.zoom >= 6)
            Button("Reset") { crop = PhotoCrop() }.buttonStyle(.bordered)
        }
        .font(.title3).tint(.white)
    }
}
