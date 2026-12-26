import SwiftUI

extension Color {
    static let brandGreen = Color(red: 0.03, green: 0.42, blue: 0.26)
    static let paleGreen = Color(red: 0.87, green: 0.95, blue: 0.90)
    static let ink = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let paper = Color.white
    static let hairline = Color.black.opacity(0.10)
}

/// A company's own mark, bundled in the app. Always drawn on white so it reads in dark mode.
struct BrandMark: View {
    enum Brand: String {
        case chatGPT = "brand-chatgpt", claude = "brand-claude", gemini = "brand-gemini", muse = "brand-muse"
        case uber = "brand-uber", lyft = "brand-lyft", google = "google-g"
        case amazon = "brand-amazon", doorDash = "brand-doordash", instacart = "brand-instacart"
        case spotify = "brand-spotify", netflix = "brand-netflix", airbnb = "brand-airbnb"
        case walmart = "brand-walmart", target = "brand-target", starbucks = "brand-starbucks"
        var bleeds: Bool { [.uber, .lyft, .amazon, .spotify].contains(self) }
    }
    let brand: Brand
    var size: CGFloat = 44

    var body: some View {
        Image(brand.rawValue).resizable().scaledToFit()
            .padding(brand.bleeds ? 0 : size * (brand == .netflix ? 0.04 : 0.2))
            .frame(width: size, height: size)
            .background(Color.paper)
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

/// The product itself: one offer, what it asks for, who gets it, the reward and both answers.
struct OfferTicket: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image("MolterraMark").resizable().frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    Text("Offer").font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("24h left").font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.black.opacity(0.06), in: Capsule())
                }
                Text("Purchase category").font(.system(size: 21, weight: .bold)).tracking(-0.5).padding(.top, 6)
                Text("To Molterra · research · 30 days").font(.system(size: 12)).foregroundStyle(Color.ink.opacity(0.6))
            }
            .padding(.horizontal, 18).padding(.top, 16).frame(height: 102, alignment: .top)
            Line().stroke(Color.ink.opacity(0.22), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                .frame(height: 1).padding(.horizontal, 16)
            HStack(alignment: .center, spacing: 8) {
                Text("$0.25").font(.system(size: 26, weight: .bold)).tracking(-0.8).foregroundStyle(Color.brandGreen).fixedSize()
                Spacer()
                Text("Decline").font(.system(size: 12, weight: .semibold)).fixedSize()
                    .padding(.horizontal, 12).padding(.vertical, 8).background(Color.black.opacity(0.06), in: Capsule())
                Text("Approve").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).fixedSize()
                    .padding(.horizontal, 12).padding(.vertical, 8).background(Color.ink, in: Capsule())
            }
            .padding(.horizontal, 18).frame(height: 62)
        }
        .foregroundStyle(Color.ink)
        .frame(width: 284, height: 165)
        .background(Color.paper)
        .clipShape(TicketShape(notch: 102))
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
        BrandMark(brand: brand, size: size)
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

/// First-screen artwork: one offer, and around it the apps a person can choose to be paid for.
struct OfferArt: View {
    var body: some View {
        Canvas(width: 350, height: 330) {
            ZStack {
                Ellipse().fill(Color.brandGreen.opacity(0.22)).frame(width: 300, height: 220).blur(radius: 46)
                Chip(brand: .amazon, size: 54, x: -122, y: -112, tilt: -8, seconds: 3.4)
                Chip(brand: .uber, size: 42, x: -52, y: -138, tilt: 5, seconds: 2.8)
                Chip(brand: .chatGPT, size: 50, x: 18, y: -122, tilt: -3, seconds: 3.8)
                Chip(brand: .spotify, size: 40, x: 84, y: -140, tilt: 8, seconds: 3.0)
                Chip(brand: .doorDash, size: 52, x: 134, y: -98, tilt: 6, seconds: 3.6)
                Chip(brand: .instacart, size: 40, x: -152, y: -44, tilt: 6, seconds: 3.1)
                Chip(brand: .netflix, size: 40, x: 153, y: -30, tilt: -7, seconds: 2.7)
                Chip(brand: .starbucks, size: 38, x: -154, y: 26, tilt: -5, seconds: 3.7)
                Chip(brand: .muse, size: 38, x: 155, y: 38, tilt: 7, seconds: 3.3)
                Chip(brand: .airbnb, size: 52, x: -124, y: 96, tilt: 7, seconds: 3.9)
                Chip(brand: .gemini, size: 42, x: -54, y: 132, tilt: -6, seconds: 2.9)
                Chip(brand: .claude, size: 50, x: 16, y: 116, tilt: 4, seconds: 3.5)
                Chip(brand: .target, size: 40, x: 84, y: 136, tilt: -8, seconds: 3.2)
                Chip(brand: .walmart, size: 50, x: 132, y: 96, tilt: -4, seconds: 4.0)
                OfferTicket().scaleEffect(0.8).rotationEffect(.degrees(-3))
                    .shadow(color: .black.opacity(0.10), radius: 3, y: 2)
                    .shadow(color: Color.brandGreen.opacity(0.35), radius: 26, y: 18)
            }
        }
    }
}

/// Location: a neighbourhood, an area rather than a trail, and the ZIP code that works instead.
struct LocationArt: View {
    let zip: String
    var body: some View {
        Canvas(width: 350, height: 210) {
            ZStack {
                Color.paleGreen
                Streets().stroke(Color.white, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                Streets().stroke(Color.brandGreen.opacity(0.10), style: StrokeStyle(lineWidth: 1))
                Circle().fill(Color.brandGreen.opacity(0.16)).frame(width: 132, height: 132).offset(x: 34, y: -18)
                Circle().stroke(Color.brandGreen.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .frame(width: 132, height: 132).offset(x: 34, y: -18)
                Circle().fill(Color.ink).frame(width: 26, height: 26)
                    .overlay(Circle().fill(.white).frame(width: 9, height: 9))
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3).offset(x: 34, y: -18)
                HStack(spacing: 8) {
                    Text("$0.25").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.brandGreen)
                    Text("Offer near you").font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 12).padding(.vertical, 9).background(.white, in: Capsule())
                .shadow(color: .black.opacity(0.14), radius: 10, y: 5).offset(x: -78, y: -62)
                HStack(spacing: 6) {
                    Text("or ZIP").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.ink.opacity(0.6))
                    Text(zip).font(.system(size: 13, weight: .bold).monospacedDigit())
                }
                .padding(.horizontal, 12).padding(.vertical, 9).background(.white, in: Capsule())
                .shadow(color: .black.opacity(0.14), radius: 10, y: 5).offset(x: 96, y: 70)
            }
            .foregroundStyle(Color.ink)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }
    }
}

private struct Streets: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let lines: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (-0.05, 0.30, 1.05, 0.12), (-0.05, 0.72, 1.05, 0.58), (-0.05, 1.02, 0.60, 0.92),
            (0.16, -0.05, 0.26, 1.05), (0.46, -0.05, 0.54, 1.05), (0.78, -0.05, 0.88, 1.05),
            (0.54, 0.64, 1.05, 0.98)
        ]
        for line in lines {
            path.move(to: CGPoint(x: rect.width * line.0, y: rect.height * line.1))
            path.addLine(to: CGPoint(x: rect.width * line.2, y: rect.height * line.3))
        }
        return path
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

/// Small artwork for tiles and banners inside the app.
enum Art {
    case offer, source, history, study, privacy

    var symbol: String {
        switch self {
        case .offer: return "ticket.fill"
        case .source: return "bag.fill"
        case .history: return "clock.fill"
        case .study: return "doc.text.fill"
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
