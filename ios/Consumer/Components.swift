import SwiftUI

extension Color {
    static let tile = Color(uiColor: .secondarySystemBackground)
    static let explanation = Color.primary.opacity(0.68)
}

struct Heading: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.largeTitle.bold()).tracking(-1.2).accessibilityAddTraits(.isHeader)
    }
}

struct Tile: View {
    let title: String, image: String, small: Bool, action: () -> Void

    init(_ title: String, image: String, small: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.image = image
        self.small = small
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: small ? 8 : 0) {
                Image(image).resizable().scaledToFit().accessibilityHidden(true)
                    .frame(width: small ? 56 : 78, height: small ? 56 : 78)
                    .frame(maxWidth: .infinity, minHeight: small ? 82 : 88, alignment: small ? .center : .trailing)
                    .padding(.horizontal, small ? 0 : 10)
                    .background(Color.tile, in: RoundedRectangle(cornerRadius: 14))
                Text(title).font(small ? .subheadline.weight(.medium) : .body.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: small ? .center : .leading)
                    .padding(.horizontal, small ? 0 : 14).padding(.bottom, small ? 0 : 14)
            }.background(small ? Color.clear : Color.tile, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(.plain)
    }
}

struct Row: View {
    let title: String, subtitle: String, icon: String, action: () -> Void
    init(_ title: String, _ subtitle: String, _ icon: String, action: @escaping () -> Void) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: icon).frame(width: 42, height: 42)
                    .background(Color.tile, in: RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(subtitle).font(.subheadline).foregroundStyle(Color.explanation)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).accessibilityHidden(true)
            }.padding(.vertical, 13).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct Banner: View {
    let label: String, value: String, art: String, footnote: String?
    init(_ label: String, _ value: String, _ art: String, footnote: String? = nil) {
        self.label = label
        self.value = value
        self.art = art
        self.footnote = footnote
    }
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                Text(label).font(.subheadline.weight(.medium))
                Text(value).font(.title.bold()).tracking(-0.7)
                if let footnote { Text(footnote).font(.footnote) }
            }
            Spacer()
            Image(art).resizable().scaledToFit().frame(width: 82).accessibilityHidden(true)
        }.padding(18).background(Color.tile, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct Action: View {
    @Environment(\.isEnabled) private var isEnabled
    let title: String, secondary: Bool, action: () -> Void
    init(_ title: String, secondary: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.secondary = secondary
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Image(systemName: "arrow.right").accessibilityHidden(true)
            }
            .foregroundStyle(isEnabled ? (secondary ? Color.primary : Color(uiColor: .systemBackground)) : .explanation)
            .padding(17).background(secondary || !isEnabled ? Color.tile : .primary, in: RoundedRectangle(cornerRadius: 12))
        }.buttonStyle(.plain)
    }
}

struct Fact: View {
    let title: String, value: String
    @Environment(\.dynamicTypeSize) private var size
    init(_ title: String, _ value: String) { self.title = title; self.value = value }
    var body: some View {
        let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
                                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 16))
        layout {
            Text(title).foregroundStyle(Color.explanation)
            if !size.isAccessibilitySize { Spacer(minLength: 0) }
            Text(value).fontWeight(.medium).multilineTextAlignment(size.isAccessibilitySize ? .leading : .trailing)
        }.font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 11).accessibilityElement(children: .combine)
        Divider()
    }
}

struct Terms: View {
    let expires: Date?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Sharing terms").font(.title2.bold()).padding(.bottom, 8)
            Fact("Field", "Purchase category")
            Fact("Recipient", "Molterra")
            Fact("Purpose", "First-party purchase category research")
            Fact("Demo retention", "Up to 30 days from approval")
            Fact("Offer expires", expires?.formatted(date: .abbreviated, time: .shortened) ?? "24 hours after linking")
            Fact("Reward", "$0.25 simulated USD")
        }
    }
}

struct ReviewOffer: View {
    let expires: Date
    let decide: (SampleStudy.Decision) -> Void
    @State private var selected: SampleStudy.Category?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Heading("Purchase category")
        Text("Choose a sample category. It stays on this phone until you remove it, reset the demo or quit, for up to 30 days.").foregroundStyle(Color.explanation)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: size.isAccessibilitySize ? 1 : 2)) {
            ForEach(SampleStudy.Category.allCases, id: \.self) { category in
                let picked = selected == category
                Button {
                    selected = category
                } label: {
                    HStack {
                        Text(category.rawValue).font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: picked ? "checkmark.circle.fill" : "circle").accessibilityHidden(true)
                    }
                    .foregroundStyle(picked ? Color(uiColor: .systemBackground) : Color.primary)
                    .padding(13).background(picked ? Color.primary : .tile, in: RoundedRectangle(cornerRadius: 10))
                }.buttonStyle(.plain).accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
        Terms(expires: expires)
        VStack(spacing: 10) {
            Action("Approve category") { if let selected { decide(.accept(selected)) } }
                .disabled(selected == nil)
            Action("Decline offer", secondary: true) { decide(.decline) }
        }
    }
}
