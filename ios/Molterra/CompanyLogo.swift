import SwiftUI
import UIKit

@MainActor
final class CompanyLogoImages {
    static let shared = CompanyLogoImages()
    private let images = NSCache<NSURL, UIImage>()
    private let bytes = LogoDataCache()
    private var generation = UUID()
    private var enabled = true
    private init() { images.totalCostLimit = 16 * 1024 * 1024; images.countLimit = 96 }
    func prepareForSession() { enabled = true }
    func cached(_ url: URL) -> UIImage? { enabled ? images.object(forKey: url as NSURL) : nil }
    func image(_ url: URL) async -> UIImage? {
        guard enabled else { return nil }
        if let image = cached(url) { return image }
        let generation = generation
        guard let data = await bytes.data(for: url), generation == self.generation else { return nil }
        if let image = cached(url) { return image }
        guard let image = UIImage(data: data)?.preparingThumbnail(of: CGSize(width: 256, height: 256)) else { return nil }
        images.setObject(image, forKey: url as NSURL, cost: Int(image.size.width * image.size.height * image.scale * image.scale * 4))
        return image
    }
    func removeAll() async {
        enabled = false; generation = UUID(); images.removeAllObjects()
        await bytes.removeAll()
    }
}

@MainActor
struct CompanyLogo<Placeholder: View>: View {
    let url: URL
    let size: CGFloat
    let placeholder: Placeholder
    @State private var image: UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(url: URL, size: CGFloat, @ViewBuilder placeholder: () -> Placeholder) {
        self.url = url; self.size = size; self.placeholder = placeholder()
        _image = State(initialValue: CompanyLogoImages.shared.cached(url))
    }
    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFit().padding(size * 0.19)
                    .frame(width: size, height: size).background(.white).transition(.opacity)
            } else { placeholder }
        }
        .task(id: url) {
            guard image == nil else { return }
            let loaded = await CompanyLogoImages.shared.image(url)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { image = loaded }
        }
    }
}
