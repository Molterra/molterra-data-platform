import SwiftUI

extension Color {
    static let ivory = Color(red: 249 / 255, green: 248 / 255, blue: 243 / 255)
    static let brandGreen = Color(red: 0.03, green: 0.42, blue: 0.26)
    static let deepGreen = Color(red: 0.02, green: 0.23, blue: 0.17)
    static let paleGreen = Color(red: 0.87, green: 0.95, blue: 0.90)
    static let ink = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let paper = Color.white
    static let hairline = Color.black.opacity(0.10)
}

/// Bundled art only. A source's presence here never connects an account.
struct BrandMark: View {
    enum Brand: String {
        case chatGPT, claude, gemini, muse, uber, lyft, doorDash, instacart, spotify, netflix
        case amazon, airbnb, walmart, target, starbucks, booking, wholeFoods, amex
        case delta, expedia, united, hilton, american, hotels, southwest
        case hulu, disney, youtube, paramount, peacock, max, primeVideo
        case kroger, publix, safeway, costco, aldi
        case nike, sephora, ikea, macys, bestBuy, etsy, zara
        case waymo, curb, sixt, blacklane, bolt, grab, avis
        case uberEats, mcdonalds, grubhub, chipotle, dominos, dunkin, chickFilA, postmates

        var inset: CGFloat {
            switch self {
            case .netflix: return 0.04
            case .chatGPT, .claude, .gemini, .muse, .doorDash, .instacart,
                 .amazon, .airbnb, .walmart, .target, .starbucks: return 0.2
            default: return 0
            }
        }
    }
    let brand: Brand
    var size: CGFloat = 44

    var body: some View {
        Image("brand-" + brand.rawValue.lowercased()).resizable().scaledToFit()
            .padding(size * brand.inset)
            .frame(width: size, height: size)
            .background(brand == .netflix ? Color.black : Color.paper)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).stroke(Color.hairline, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// Artwork is drawn at a fixed size and scaled to the space it is given, so its type never reflows.
struct Canvas<Content: View>: View {
    let width: CGFloat, height: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { proxy in
            let scale = min(proxy.size.width / width, proxy.size.height / height)
            content.frame(width: width, height: height).scaleEffect(scale)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .aspectRatio(width / height, contentMode: .fit)
        .environment(\.colorScheme, .light)
        .dynamicTypeSize(.large)
        .accessibilityHidden(true)
    }
}

private struct TicketShape: Shape {
    let notch: CGFloat
    func path(in rect: CGRect) -> Path {
        var holes = Path()
        holes.addEllipse(in: CGRect(x: rect.minX - 9, y: notch - 9, width: 18, height: 18))
        holes.addEllipse(in: CGRect(x: rect.maxX - 9, y: notch - 9, width: 18, height: 18))
        return Path(roundedRect: rect, cornerRadius: 22, style: .continuous).subtracting(holes)
    }
}

/// Illustrations only. None of these examples starts a source link or issues a study credit.
private struct ExampleOffer {
    let brand: BrandMark.Brand
    let name: String
    let item: String
    typealias Marks = (BrandMark.Brand, BrandMark.Brand, BrandMark.Brand, BrandMark.Brand)
    let top: Marks
    let bottom: Marks

    static let samples = [
        ExampleOffer(brand: .booking, name: "Booking.com", item: "Trip confirmation screenshot",
                     top: (.airbnb, .delta, .expedia, .united), bottom: (.hilton, .american, .hotels, .southwest)),
        ExampleOffer(brand: .netflix, name: "Netflix", item: "Subscription cancellation",
                     top: (.spotify, .hulu, .disney, .youtube), bottom: (.paramount, .peacock, .max, .primeVideo)),
        ExampleOffer(brand: .wholeFoods, name: "Whole Foods", item: "Grocery receipt",
                     top: (.instacart, .kroger, .target, .walmart), bottom: (.publix, .safeway, .costco, .aldi)),
        ExampleOffer(brand: .amex, name: "American Express", item: "Apple Pay purchase",
                     top: (.nike, .sephora, .ikea, .starbucks), bottom: (.macys, .bestBuy, .etsy, .zara)),
        ExampleOffer(brand: .uber, name: "Uber", item: "Airport ride receipt",
                     top: (.lyft, .waymo, .curb, .sixt), bottom: (.blacklane, .bolt, .grab, .avis)),
        ExampleOffer(brand: .doorDash, name: "DoorDash", item: "Delivery confirmation",
                     top: (.uberEats, .mcdonalds, .grubhub, .chipotle), bottom: (.dominos, .dunkin, .chickFilA, .postmates))
    ]
}

private struct OfferTicket: View {
    let example: ExampleOffer

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                BrandMark(brand: example.brand, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Example offer").font(.system(size: 13, weight: .medium)).foregroundStyle(Color.explanation)
                    Text(example.name).font(.system(size: 18, weight: .bold)).tracking(-0.5)
                        .lineLimit(1).minimumScaleFactor(0.75)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Text("$1").font(.system(size: 28, weight: .bold)).tracking(-1)
                    .foregroundStyle(Color.brandGreen).fixedSize()
                    .padding(.horizontal, 13).padding(.vertical, 5)
                    .background(Color.paleGreen, in: Capsule())
            }
            .frame(height: 86)
            Line().stroke(Color.ink.opacity(0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .frame(height: 1)
            Text(example.item).font(.system(size: 20, weight: .semibold)).tracking(-0.6)
                .lineLimit(1).minimumScaleFactor(0.87)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        }
        .padding(.horizontal, 20)
        .foregroundStyle(Color.ink)
        .frame(width: 300)
        .background(Color.paper)
        .clipShape(TicketShape(notch: 86))
    }
}

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// A source mark that drifts gently in place unless motion is reduced.
private struct Chip: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let brand: BrandMark.Brand
    let size: CGFloat, x: CGFloat, y: CGFloat, tilt: Double, seconds: Double
    @State private var up = false

    var body: some View {
        ZStack {
            BrandMark(brand: brand, size: size)
                .id(brand)
                .transition(.scale(scale: 0.78).combined(with: .opacity))
        }
            .shadow(color: .black.opacity(0.07), radius: 2, y: 1)
            .shadow(color: .black.opacity(0.16), radius: size * 0.26, y: size * 0.16)
            .rotationEffect(.degrees(tilt + (up ? 2 : -2)))
            .offset(x: x, y: y + (up ? -size * 0.11 : size * 0.11))
            .onAppear {
                guard !reduceMotion, !ProcessInfo.processInfo.arguments.contains("--still") else { return }
                withAnimation(.easeInOut(duration: seconds).repeatForever(autoreverses: true)) { up = true }
            }
    }
}

/// The card can be advanced by hand even when auto-rotation is paused.
struct OfferArt: View {
    let paused: Bool
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var index = 0
    private let still = ProcessInfo.processInfo.arguments.contains("--still")

    private var example: ExampleOffer { ExampleOffer.samples[index] }
    private var autoPlay: Bool { phase == .active && !paused && !reduceMotion && !voiceOver && !still }

    private func advance() {
        withAnimation(reduceMotion || still ? nil : .smooth(duration: 0.48)) {
            index = (index + 1) % ExampleOffer.samples.count
        }
    }

    var body: some View {
        Button(action: advance) {
            Canvas(width: 350, height: 320) {
                ZStack {
                    Ellipse().fill(Color.brandGreen.opacity(0.16)).frame(width: 300, height: 220).blur(radius: 46)
                    Chip(brand: example.top.0, size: 46, x: -129, y: -116, tilt: -9, seconds: 3.4)
                    Chip(brand: example.top.1, size: 43, x: -46, y: -131, tilt: 6, seconds: 3.8)
                    Chip(brand: example.top.2, size: 44, x: 39, y: -123, tilt: -7, seconds: 3.0)
                    Chip(brand: example.top.3, size: 45, x: 126, y: -122, tilt: 8, seconds: 3.1)
                    Chip(brand: example.bottom.0, size: 48, x: -124, y: 120, tilt: 7, seconds: 3.9)
                    Chip(brand: example.bottom.1, size: 40, x: -35, y: 128, tilt: -7, seconds: 3.5)
                    Chip(brand: example.bottom.2, size: 44, x: 46, y: 120, tilt: 8, seconds: 3.2)
                    Chip(brand: example.bottom.3, size: 42, x: 131, y: 117, tilt: -5, seconds: 4.0)
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color.paleGreen).frame(width: 292, height: 144)
                        .rotationEffect(.degrees(4)).offset(y: 3)
                        .shadow(color: Color.brandGreen.opacity(0.24), radius: 24, y: 13)
                    OfferTicket(example: example)
                        .compositingGroup()
                        .rotationEffect(.degrees(-3))
                        .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
                        .shadow(color: .black.opacity(0.10), radius: 14, y: 7)
                        .id(index)
                        .transition(.asymmetric(
                            insertion: .scale(scale: 0.9).combined(with: .opacity),
                            removal: .offset(x: -28, y: -16).combined(with: .opacity)
                        ))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("exampleOffer")
        .accessibilityLabel("Example offer, \(example.name), \(example.item), $1")
        .accessibilityHint("Show the next example.")
        .task(id: autoPlay ? index : nil) {
            guard autoPlay else { return }
            do { try await Task.sleep(for: .seconds(3.5)) } catch { return }
            advance()
        }
    }
}

/// Fixed example geography. Displaying the map needs no device coordinate, ZIP lookup or tile request.
struct LocationArt: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase
    private let still = ProcessInfo.processInfo.arguments.contains("--still")

    var body: some View {
        Canvas(width: 350, height: 210) {
            ZStack {
                Image("FlatironMap").resizable().scaledToFill()
                ZStack {
                    Circle().fill(Color.brandGreen.opacity(0.13))
                    Circle().stroke(Color.brandGreen.opacity(0.42), lineWidth: 1)
                    if !reduceMotion && !still && phase == .active {
                        AreaPulse()
                    }
                    Image(systemName: "person.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Color.ink, in: Circle())
                        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
                        .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
                    HStack(spacing: 10) {
                        Image("MolterraMark").resizable().frame(width: 30, height: 30)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("You can earn by sharing").font(.system(size: 13.5, weight: .bold))
                            Text("the types of places you visit.").font(.system(size: 12.5, weight: .medium))
                        }
                    }
                    .fixedSize()
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 3).fill(.white).frame(width: 15, height: 15)
                            .rotationEffect(.degrees(45)).offset(y: 6)
                        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white)
                    }
                    .compositingGroup()
                    .shadow(color: .black.opacity(0.16), radius: 8, y: 3)
                    .offset(y: -68)
                }
                .frame(width: 112, height: 112)
                .offset(x: -37, y: 6)
            }
            .foregroundStyle(Color.ink)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
        .accessibilityRepresentation {
            Text("Example map. You can earn by sharing the types of places you visit.")
        }
        .overlay(alignment: .bottomLeading) {
            if let url = URL(string: "https://www.openstreetmap.org/copyright") {
                Link(destination: url) {
                    Text("© OpenStreetMap contributors")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Color.ink)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(.white.opacity(0.95), in: Capsule())
                        .frame(minHeight: 44, alignment: .bottom)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Map data and license, OpenStreetMap contributors")
                .accessibilityIdentifier("mapAttribution")
                .padding(.leading, 14).padding(.bottom, 8)
            }
        }
    }
}

private struct AreaPulse: View {
    @State private var expanded = false
    var body: some View {
        Circle().stroke(Color.brandGreen, lineWidth: 2)
            .scaleEffect(expanded ? 1 : 0.35)
            .opacity(expanded ? 0 : 0.55)
            .onAppear {
                withAnimation(.easeOut(duration: 2.2).repeatForever(autoreverses: false)) {
                    expanded = true
                }
            }
    }
}

/// Notifications: the alert a person would get, and the inbox where the same offer waits without it.
struct NotificationArt: View {
    var body: some View {
        Canvas(width: 350, height: 210) {
            ZStack {
                Color.paleGreen
                VStack(alignment: .leading, spacing: 8) {
                    Text("Inbox").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.ink.opacity(0.55))
                    ForEach(0..<2, id: \.self) { index in
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.brandGreen.opacity(index == 0 ? 0.9 : 0.25))
                                .frame(width: 26, height: 26)
                            VStack(alignment: .leading, spacing: 5) {
                                Capsule().fill(Color.ink.opacity(0.75)).frame(width: index == 0 ? 120 : 92, height: 7)
                                Capsule().fill(Color.ink.opacity(0.18)).frame(width: index == 0 ? 78 : 110, height: 6)
                            }
                            Spacer()
                        }
                        .padding(10).background(.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
                .frame(width: 250).offset(y: 62)
                HStack(alignment: .top, spacing: 11) {
                    Image("MolterraMark").resizable().frame(width: 36, height: 36)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Molterra Data").font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Text("now").font(.system(size: 12)).foregroundStyle(Color.ink.opacity(0.5))
                        }
                        Text("New offer · $0.25").font(.system(size: 14, weight: .bold))
                        Text("Purchase category. Expires in 24 hours.").font(.system(size: 13))
                            .foregroundStyle(Color.ink.opacity(0.7))
                    }
                }
                .padding(13).frame(width: 306)
                .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: .black.opacity(0.18), radius: 18, y: 10).offset(y: -44)
            }
            .foregroundStyle(Color.ink)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }
}

/// A ticket with a perforated stub. Text and the arrow remain native SwiftUI controls.
struct OfferPass: View {
    let subtitle: String
    let openInbox: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    private let stub: CGFloat = 76

    var body: some View {
        Button(action: openInbox) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Find offers").font(.largeTitle.bold()).tracking(-1.2)
                    Text(subtitle).font(.subheadline.weight(.medium))
                }
                .fixedSize(horizontal: false, vertical: true)
                .multilineTextAlignment(.leading)
                .padding(.leading, 22).padding(.trailing, 10).padding(.vertical, 28)
                .frame(maxWidth: .infinity, alignment: .leading)
                if !typeSize.isAccessibilitySize {
                    Image(systemName: "arrow.forward").font(.title2.weight(.semibold))
                        .frame(width: stub).accessibilityHidden(true)
                }
            }
            .foregroundStyle(.white)
            .frame(minHeight: 148)
            .background {
                SwiftUI.Canvas { context, bounds in
                    let area = CGRect(origin: .zero, size: bounds)
                    let seam = bounds.width - stub
                    var mask = Path(roundedRect: area, cornerRadius: 22, style: .continuous)
                    if !typeSize.isAccessibilitySize {
                        for edge in [area.minY, area.maxY] {
                            mask.addEllipse(in: CGRect(x: seam - 9, y: edge - 9, width: 18, height: 18))
                        }
                    }
                    context.clip(to: mask, style: FillStyle(eoFill: true))
                    context.fill(Path(area), with: .linearGradient(
                        Gradient(colors: [.deepGreen, .brandGreen]),
                        startPoint: .zero, endPoint: CGPoint(x: area.maxX, y: area.maxY)))
                    // Fine contour lines run across the ticket like engraved paper.
                    var contours = Path()
                    for index in 0..<26 {
                        let step = CGFloat(index)
                        contours.move(to: CGPoint(x: 0, y: area.maxY + 8 + step * 3))
                        contours.addCurve(to: CGPoint(x: area.maxX + 8, y: -26 + step * 6),
                                          control1: CGPoint(x: area.maxX * 0.55, y: area.maxY - 60 + step * 6),
                                          control2: CGPoint(x: area.maxX * 0.59, y: area.maxY + 12 - step * 3))
                    }
                    context.stroke(contours, with: .color(.white.opacity(0.17)), lineWidth: 0.65)
                    if !typeSize.isAccessibilitySize {
                        var divider = Path()
                        divider.move(to: CGPoint(x: seam, y: 14))
                        divider.addLine(to: CGPoint(x: seam, y: area.maxY - 14))
                        context.stroke(divider, with: .color(.white.opacity(0.5)),
                                       style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                }
                .flipsForRightToLeftLayoutDirection(true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Find offers")
        .accessibilityValue(subtitle)
        .accessibilityHint("Opens your inbox.")
    }
}

/// Small artwork for banners inside the app.
enum Art {
    case offer, source, history, privacy

    var symbol: String {
        switch self {
        case .offer: return "ticket.fill"
        case .source: return "bag.fill"
        case .history: return "clock.fill"
        case .privacy: return "lock.fill"
        }
    }
}

struct MiniArt: View {
    let art: Art
    var size: CGFloat = 64

    var body: some View {
        Canvas(width: 80, height: 80) {
            if art == .offer {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.brandGreen)
                        .frame(width: 60, height: 40).rotationEffect(.degrees(8)).offset(x: 4, y: 4)
                    VStack(alignment: .leading, spacing: 5) {
                        Capsule().fill(Color.ink).frame(width: 30, height: 5)
                        Capsule().fill(Color.ink.opacity(0.2)).frame(width: 22, height: 4)
                        Text("$0.25").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.brandGreen)
                    }
                    .padding(9).frame(width: 62, height: 44, alignment: .leading)
                    .background(.white, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.18), radius: 6, y: 3).rotationEffect(.degrees(-5)).offset(x: -3)
                }
            } else {
                Image(systemName: art.symbol).font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(art == .privacy ? Color.brandGreen : Color.ink)
                    .frame(width: 58, height: 58).background(.white, in: Circle())
                    .shadow(color: .black.opacity(0.12), radius: 6, y: 3)
            }
        }
        .frame(width: size, height: size)
    }
}
