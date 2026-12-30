import SwiftUI

/// Preserve the selected crop as the frame changes between tiles, full-width
/// cards, the detail header and exported stories.
struct FocalPhoto: View {
    let data: Data
    let x: Double
    let y: Double

    var body: some View {
        GeometryReader { proxy in
            if let photo = UIImage(data: data), photo.size.width > 0, photo.size.height > 0 {
                let scale = max(proxy.size.width / photo.size.width, proxy.size.height / photo.size.height)
                let width = scale * photo.size.width
                let height = scale * photo.size.height
                Image(uiImage: photo)
                    .resizable()
                    .frame(width: width, height: height)
                    .offset(x: (proxy.size.width - width) * CGFloat(x),
                            y: (proxy.size.height - height) * CGFloat(y))
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

struct EventBackdrop: View {
    let event: CountdownEvent

    var body: some View {
        ZStack {
            LinearGradient(colors: event.palette, startPoint: .topLeading, endPoint: .bottomTrailing)
            if event.backgroundMode == "photo", let photo = event.photoData {
                FocalPhoto(data: photo, x: event.photoFocalX, y: event.photoFocalY)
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
