import SwiftUI

/// The same bundled Inter family as the workspace and desktop surfaces.
/// Relative text styles preserve the reader's Dynamic Type preference.
enum TypeStyle {
    // PostScript name verified in Fonts/InterVariable.ttf from rsms/inter
    // 353b61b9f4430d5f420d56605a6e7993e0941470. See Fonts/OFL.txt.
    private static let family = "InterVariable"

    static let display = Font.custom(family, size: 34, relativeTo: .largeTitle).weight(.semibold)
    static let title = Font.custom(family, size: 28, relativeTo: .title).weight(.semibold)
    static let section = Font.custom(family, size: 17, relativeTo: .headline).weight(.semibold)
    static let reading = Font.custom(family, size: 17, relativeTo: .body)
    static let quote = Font.custom(family, size: 22, relativeTo: .title2)
    static let metadata = Font.custom(family, size: 13, relativeTo: .footnote)
    static let row = Font.custom(family, size: 15, relativeTo: .subheadline).weight(.semibold)
    static let body = Font.custom(family, size: 15, relativeTo: .subheadline)
    static let caption = Font.custom(family, size: 12, relativeTo: .caption)
    static let wordmark = Font.custom(family, size: 20, relativeTo: .title3).weight(.semibold)
    static let timer = Font.custom(family, size: 34, relativeTo: .largeTitle).weight(.light)

    // Initials stay inside a fixed identity tile, matching its existing geometry.
    static func monogram(size: CGFloat) -> Font {
        Font.custom(family, fixedSize: size).weight(.medium)
    }
}

enum Palette {
    static let paper = Color(red: 0.97, green: 0.96, blue: 0.94)
    static let ink = Color(red: 0.13, green: 0.19, blue: 0.17)
    static let soft = Color(red: 0.40, green: 0.43, blue: 0.40)
    static let olive = Color(red: 0.23, green: 0.39, blue: 0.30)
    static let teal = Color(red: 0.12, green: 0.29, blue: 0.24)
    static let mint = Color(red: 0.87, green: 0.92, blue: 0.82)
    static let blue = Color(red: 0.26, green: 0.34, blue: 0.53)
    static let lavender = Color(red: 0.92, green: 0.92, blue: 0.97)
    static let peach = Color(red: 0.96, green: 0.90, blue: 0.80)
    static let coral = Color(red: 0.65, green: 0.28, blue: 0.20)
    static let rule = Color(red: 0.87, green: 0.87, blue: 0.82)
}

struct MolterraWordmark: View {
    var size: CGFloat = 28
    var body: some View {
        HStack(spacing: 8) {
            Image("MolterraMark").resizable().frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.23))
            Text("Molterra").font(TypeStyle.wordmark).tracking(-0.7)
        }.dynamicTypeSize(...DynamicTypeSize.xxxLarge).accessibilityElement(children: .ignore).accessibilityLabel("Molterra")
    }
}

@MainActor
struct IdentityMark: View {
    let name: String
    var domain: String? = nil
    var person = false
    var symbol: String? = nil
    var size: CGFloat = 48
    private var tone: Color { [Palette.mint, Palette.lavender, Palette.peach][name.utf8.reduce(0) { ($0 + Int($1)) % 3 }] }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: person ? size / 2 : size * 0.23, style: .continuous) }
    var body: some View {
        Group {
            if !person, !BrandIdentity.publishableToken.isEmpty, let url = BrandIdentity.logoURL(domain: domain) {
                CompanyLogo(url: url, size: size) { fallback }.id(url)
            } else { fallback }
        }.frame(width: size, height: size).clipShape(shape)
            .overlay(shape.strokeBorder(Palette.ink.opacity(0.07), lineWidth: 0.75))
            .accessibilityHidden(true)
    }
    private var fallback: some View {
        ZStack {
            tone
            if let symbol { Image(systemName: symbol).font(.system(size: size * 0.37, weight: .regular)) }
            else { Text(BrandIdentity.initials(name)).font(TypeStyle.monogram(size: size * 0.32)) }
        }.foregroundStyle(Palette.ink)
    }
}

struct Eyebrow: View {
    let title: String
    var color: Color = Palette.soft
    var body: some View { Text(title).font(TypeStyle.caption.weight(.medium)).tracking(0.3).foregroundStyle(color) }
}

struct SectionHeading: View {
    let title: String
    var detail: String? = nil
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) { heading; Spacer(minLength: 12); subtitle }
            VStack(alignment: .leading, spacing: 6) { heading; subtitle }
        }.foregroundStyle(Palette.ink)
    }
    private var heading: some View { Text(title).font(TypeStyle.section).fixedSize(horizontal: false, vertical: true) }
    @ViewBuilder private var subtitle: some View { if let detail { Text(detail).font(TypeStyle.caption).foregroundStyle(Palette.soft).fixedSize() } }
}

struct PageHeading: View {
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(TypeStyle.display).tracking(-0.35).fixedSize(horizontal: false, vertical: true)
            Text(subtitle).font(TypeStyle.body).foregroundStyle(Palette.soft).lineSpacing(4).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
    }
}

struct Hairline: View {
    @Environment(\.displayScale) private var displayScale
    var body: some View {
        Rectangle().fill(Palette.rule).frame(height: 1 / displayScale).accessibilityHidden(true)
    }
}

struct SourceBadge: View {
    let provider: String?
    var body: some View {
        HStack(spacing: 6) {
            IdentityMark(name: label, domain: BrandIdentity.providerDomain(provider), symbol: "waveform", size: 20)
            Text(label).font(TypeStyle.caption).foregroundStyle(Palette.soft)
        }
    }
    private var label: String {
        switch provider?.lowercased() {
        case "zoom": return "Zoom"
        case "google_meet", "google-meet", "meet": return "Google Meet"
        case "teams", "microsoft_teams": return "Microsoft Teams"
        case "in_person": return "In person"
        case "upload", "uploaded", "mobile", "recording": return "Recording"
        case nil, "": return "Conversation"
        default: return "Conversation"
        }
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Palette.olive)
            Text(title).font(TypeStyle.section)
            Text(detail).font(TypeStyle.body).foregroundStyle(Palette.soft).lineSpacing(4)
        }.surface(Palette.mint.opacity(0.45))
    }
}

struct Surface: ViewModifier {
    var color: Color = .white
    @Environment(\.displayScale) private var displayScale
    func body(content: Content) -> some View {
        content.padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.ink.opacity(0.08), lineWidth: 1 / displayScale))
    }
}

struct TactileButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.78 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

extension View { func surface(_ color: Color = .white) -> some View { modifier(Surface(color: color)) } }

struct SearchField: View {
    @Binding var text: String
    let prompt: String
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Palette.soft)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Palette.soft)).accessibilityLabel(prompt).font(TypeStyle.body).autocorrectionDisabled().submitLabel(.search)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Palette.soft).frame(width: 44, height: 44) }
                    .accessibilityLabel("Clear search")
            }
        }.padding(.horizontal, 16).frame(minHeight: 50).background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Palette.rule, lineWidth: 0.75))
    }
}

/// Identical paragraph rhythm for notes, transcripts, and source quotations.
struct ReadingText: View {
    let text: String
    var body: some View {
        Text(text).font(TypeStyle.reading).lineSpacing(5)
            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
}

struct ActionLabel: View {
    let title: String
    let icon: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Image(systemName: icon).font(TypeStyle.body).accessibilityHidden(true)
        }.font(TypeStyle.row).padding(.horizontal, 20).padding(.vertical, 17)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
    }
}
