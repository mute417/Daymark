import SwiftUI

/// Coordinates are fractions of the overflow, so a saved crop can adapt
/// to cards, square tiles and story exports without exposing empty edges.
struct PhotoCrop: Equatable {
    var x = 0.5
    var y = 0.5
    var zoom = 1.0

    func imageSize(_ source: CGSize, in frame: CGSize) -> CGSize {
        guard source.width > 0, source.height > 0 else { return frame }
        let scale = max(frame.width / source.width, frame.height / source.height) * CGFloat(zoom)
        return CGSize(width: max(source.width * scale, frame.width), height: max(source.height * scale, frame.height))
    }

    func adjusted(source: CGSize, frame: CGSize, drag: CGSize = .zero, scale: CGFloat = 1) -> PhotoCrop {
        var result = self
        result.zoom = min(6, max(1, zoom * Double(scale)))
        let old = imageSize(source, in: frame)
        let new = result.imageSize(source, in: frame)
        func fraction(_ value: Double, _ span: CGFloat, _ before: CGFloat, _ after: CGFloat, _ shift: CGFloat) -> Double {
            guard after > span + 0.01, before > 0 else { return 0.5 }
            let center = ((before - span) * CGFloat(value) + span / 2) / before
            return Double(max(0, min(1, (center * after - span / 2 - shift) / (after - span))))
        }
        result.x = fraction(x, frame.width, old.width, new.width, drag.width)
        result.y = fraction(y, frame.height, old.height, new.height, drag.height)
        return result
    }
}

struct FramedImage: View {
    let image: UIImage
    let crop: PhotoCrop

    var body: some View {
        GeometryReader { proxy in
            let size = crop.imageSize(image.size, in: proxy.size)
            Image(uiImage: image).resizable()
                .frame(width: size.width, height: size.height)
                .offset(x: (proxy.size.width - size.width) * CGFloat(crop.x),
                        y: (proxy.size.height - size.height) * CGFloat(crop.y))
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

struct FocalPhoto: View {
    let data: Data
    let x: Double
    let y: Double
    var zoom = 1.0

    var body: some View {
        if let photo = UIImage(data: data) {
            FramedImage(image: photo, crop: PhotoCrop(x: x, y: y, zoom: zoom))
        }
    }
}

struct EventBackdrop: View {
    let event: CountdownEvent

    var body: some View {
        ZStack {
            LinearGradient(colors: event.palette, startPoint: .topLeading, endPoint: .bottomTrailing)
            if event.backgroundMode == "photo", let photo = event.photoData {
                FocalPhoto(data: photo, x: event.photoFocalX, y: event.photoFocalY, zoom: event.photoZoom ?? 1)
                LinearGradient(colors: [.black.opacity(0.18), .black.opacity(0.55)],
                               startPoint: .top, endPoint: .bottom)
            } else {
                if event.backgroundMode == "auto" {
                    GeometryReader { proxy in
                        Image(systemName: event.motif)
                            .font(.system(size: min(proxy.size.height, proxy.size.width) * 0.73, weight: .bold))
                            .foregroundStyle(.white.opacity(0.065))
                            .rotationEffect(.degrees(-15))
                            .position(x: proxy.size.width * 0.8, y: proxy.size.height * 0.48)
                    }
                }
                LinearGradient(colors: [.black.opacity(0.045), .black.opacity(0.15)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

extension View {
    func daymarkCanvas() -> some View {
        background(Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.045, green: 0.066, blue: 0.102, alpha: 1)
                : .systemGroupedBackground
        }).ignoresSafeArea())
    }
}
