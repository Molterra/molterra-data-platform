import SwiftUI

struct OnboardingFlow: View {
    @Binding var answers: Onboarding
    let finish: () -> Void

    private enum Sheet: String, Identifiable {
        case sample, terms, policy
        var id: String { rawValue }
    }
    private enum Field { case email, code, first, last, month, day, year, state, zip }

    @State private var step = Onboarding.Step.welcome
    @State private var sheet: Sheet?
    @State private var problem: String?
    @State private var prompts = PermissionPrompts()
    @State private var email = ""
    @State private var code = ""
    @State private var first = ""
    @State private var last = ""
    @State private var month = ""
    @State private var day = ""
    @State private var year = ""
    @State private var state = ""
    @State private var zip = ""
    @FocusState private var focus: Field?

    var body: some View {
        Group {
            if answers.ineligible {
                StepPage("You’re not eligible right now") {
                    Text("Molterra Data is for people aged 18 and over.")
                    Text("We have not kept your date of birth or any other answer you gave.")
                        .foregroundStyle(Color.explanation)
                } actions: { EmptyView() }
            } else {
                current
            }
        }
        .tint(.primary)
        .onChange(of: [email, code, first, last, month, day, year, state, zip]) { problem = nil }
        .sheet(item: $sheet) { item in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        switch item {
                        case .sample:
                            Heading("Sample offer")
                            Banner("Purchase category", SampleStudy.amount(SampleStudy.rewardCents), "offer",
                                   footnote: "Simulated USD credit")
                            Text("An offer asks for one thing, tells you who gets it and why, and waits for your answer. You can decline any offer and nothing is shared.")
                            Terms(expires: nil)
                            Text("Sign up to answer offers. This example is fictional.")
                                .font(.footnote).foregroundStyle(Color.explanation)
                        case .terms: TermsText()
                        case .policy: PolicyText()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(22)
                }
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { sheet = nil }.fontWeight(.semibold)
                    }
                }
            }.tint(.primary)
        }
    }

    private func go(_ next: Onboarding.Step?) {
        guard let next else { return }
        problem = nil
        focus = nil
        step = next
    }

    private func advance() { go(answers.step(after: step)) }

    private var back: (() -> Void)? {
        guard let previous = answers.step(before: step) else { return nil }
        return { go(previous) }
    }

    private var progress: (Int, Int)? {
        guard let index = answers.steps.firstIndex(of: step), index > 0 else { return nil }
        return (index, answers.steps.count - 1)
    }

    private func page<Content: View, Actions: View>(
        _ title: String, @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions
    ) -> some View {
        StepPage(title, progress: progress, back: back, content: {
            content()
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle").font(.subheadline.weight(.medium))
                    .accessibilityIdentifier("problem")
            }
        }, actions: actions)
    }

    @ViewBuilder private var current: some View {
        switch step {
        case .welcome:
            page("Get paid for the data you choose to share") {
                Banner("Sample reward", SampleStudy.amount(SampleStudy.rewardCents), "offer",
                       footnote: "Simulated USD credit per offer")
                Text("You decide which parts of your life to share, one area at a time. Every area starts off.")
                Text("This demo stays on your phone. No real account is created and nothing is sent to Molterra.")
                    .font(.footnote).foregroundStyle(Color.explanation)
            } actions: {
                Action("Get started") { advance() }
                Action("Browse a sample offer", secondary: true) { sheet = .sample }
            }
        case .account:
            page("Create your account") {
                Button {
                    answers.signInWithApple()
                    advance()
                } label: {
                    HStack {
                        Image(systemName: "apple.logo").accessibilityHidden(true)
                        Text("Sign in with Apple").font(.headline)
                        Spacer()
                        Text("Demo").font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(Color(uiColor: .systemBackground))
                    .padding(17).background(Color.primary, in: RoundedRectangle(cornerRadius: 12))
                }.buttonStyle(.plain).accessibilityLabel("Sign in with Apple, demo")
                Text("or use your email").font(.subheadline).foregroundStyle(Color.explanation)
                Entry("Email", text: $email, keyboard: .emailAddress, content: .emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focus, equals: .email)
                Text("Both sign-in options are simulated. No account is created and no email is sent.")
                    .font(.footnote).foregroundStyle(Color.explanation)
                VStack(alignment: .leading, spacing: 4) {
                    Text("By continuing you agree to the Terms and confirm you have read the Privacy Policy.")
                        .font(.footnote)
                    HStack(spacing: 20) {
                        Button("Terms") { sheet = .terms }
                        Button("Privacy Policy") { sheet = .policy }
                    }.font(.footnote.weight(.semibold)).underline()
                }
            } actions: {
                Action("Continue with email") {
                    if answers.signIn(email: email) { advance() } else { problem = "Enter a valid email address." }
                }
            }
        case .code:
            page("Enter your code") {
                if case .email(let address) = answers.signIn {
                    Text("A real build would email a 6-digit code to \(address).")
                }
                Banner("Demo code", Onboarding.demoCode, "privacy", footnote: "No email was sent")
                Entry("6-digit code", text: $code, keyboard: .numberPad, content: .oneTimeCode)
                    .focused($focus, equals: .code).onAppear { focus = .code }
            } actions: {
                Action("Verify code") {
                    if answers.accepts(code: code) { advance() } else { problem = "That code does not match. Use the demo code shown above." }
                }
            }
        case .name:
            page("What’s your legal name?") {
                Text("Use the name on your government ID. Real payouts will need it to match.")
                    .foregroundStyle(Color.explanation)
                Entry("First name", text: $first, content: .givenName)
                    .focused($focus, equals: .first).onAppear { focus = .first }
                Entry("Last name", text: $last, content: .familyName).focused($focus, equals: .last)
            } actions: {
                Action("Continue") {
                    if answers.setName(first: first, last: last) { advance() } else { problem = "Enter your first and last name." }
                }
            }
        case .birth:
            page("When were you born?") {
                Text("You must be 18 or over to use Molterra Data.").foregroundStyle(Color.explanation)
                HStack(alignment: .top, spacing: 10) {
                    Entry("Month", text: $month, keyboard: .numberPad, hint: "MM")
                        .focused($focus, equals: .month).onAppear { focus = .month }
                    Entry("Day", text: $day, keyboard: .numberPad, hint: "DD").focused($focus, equals: .day)
                    Entry("Year", text: $year, keyboard: .numberPad, hint: "YYYY").focused($focus, equals: .year)
                }
            } actions: {
                Action("Continue") {
                    switch answers.setBirth(month: month, day: day, year: year, now: Date()) {
                    case .invalid: problem = "Enter a real date, for example 04 / 23 / 1990."
                    case .adult: advance()
                    case .underAge:
                        focus = nil
                        (email, code, first, last, month, day, year, state, zip) = ("", "", "", "", "", "", "", "", "")
                    }
                }
            }
        case .home:
            page("Where do you live?") {
                Text("Molterra Data is available in the United States only. Your state decides which privacy rules apply to you.")
                    .foregroundStyle(Color.explanation)
                HStack(alignment: .top, spacing: 10) {
                    Entry("State", text: $state, content: .addressState, hint: "Missouri or MO")
                        .autocorrectionDisabled().focused($focus, equals: .state).onAppear { focus = .state }
                    Entry("ZIP code", text: $zip, keyboard: .numberPad, content: .postalCode, hint: "5 digits")
                        .focused($focus, equals: .zip)
                }
                if let match = Onboarding.state(matching: state), match.name.lowercased() != state.lowercased() {
                    Text(match.name).font(.subheadline.weight(.medium))
                }
            } actions: {
                Action("Continue") {
                    if answers.setHome(state: state, zip: zip) { advance() } else {
                        problem = "Enter a US state and a 5-digit ZIP code."
                    }
                }
            }
        case .location:
            page("Turn on location") {
                Banner("Location is used", "Only in the app", "merchant")
                Text("Location lets Molterra show offers near you and, if you later turn on Location and places, confirm the kind of place you visit.")
                Text("Next, iPhone asks for your permission. You can choose approximate location there.")
                Text("If you skip this, Molterra uses ZIP code \(answers.zip ?? "you typed"). You can still use the app and earn the same rewards.")
                    .foregroundStyle(Color.explanation)
            } actions: {
                Action("Continue") {
                    prompts.requestLocation { allowed in
                        answers.location = allowed ? .allowed : .denied
                        if step == .location { advance() }
                    }
                }
                Action("Not now", secondary: true) { answers.location = .skipped; advance() }
            }
        case .notifications:
            page("Turn on notifications") {
                Banner("Offers", "Most expire in 24 hours", "offer")
                Text("A notification tells you when a new offer arrives, so you can answer before it expires.")
                Text("Next, iPhone asks for your permission. Molterra does not use notifications for advertising.")
                Text("If you skip this, offers wait in your inbox. You can still use the app and earn the same rewards.")
                    .foregroundStyle(Color.explanation)
            } actions: {
                Action("Continue") {
                    prompts.requestNotifications { allowed in
                        answers.notifications = allowed ? .allowed : .denied
                        if step == .notifications { advance() }
                    }
                }
                Action("Not now", secondary: true) { answers.notifications = .skipped; advance() }
            }
        case .picture:
            page("Your data picture") {
                Text("Choose the parts of your life you want to share. Each one is separate and starts off.")
                    .foregroundStyle(Color.explanation)
                LifeAreas(answers: $answers)
            } actions: {
                Action("Continue") { advance() }
            }
        case .choices:
            page("Privacy choices") {
                Text("Each choice is separate and optional. None is needed to finish.")
                    .foregroundStyle(Color.explanation)
                PrivacyChoices(answers: $answers)
            } actions: {
                Action("Continue") { advance() }
            }
        case .review:
            page("Review your answers") {
                Text("This is your consent receipt. Go back to change anything.").foregroundStyle(Color.explanation)
                ConsentReceipt(answers: answers)
            } actions: {
                Action("Finish") { answers.finish(at: Date()); finish() }
            }
        }
    }
}

/// One question per screen. Actions stay above the keyboard, and move into the page at accessibility sizes.
struct StepPage<Content: View, Actions: View>: View {
    let title: String
    let progress: (Int, Int)?
    let back: (() -> Void)?
    let content: Content
    let actions: Actions
    @Environment(\.dynamicTypeSize) private var size

    init(_ title: String, progress: (Int, Int)? = nil, back: (() -> Void)? = nil,
         @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions) {
        self.title = title
        self.progress = progress
        self.back = back
        self.content = content()
        self.actions = actions()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Heading(title)
                content
                if size.isAccessibilitySize { VStack(spacing: 10) { actions } }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    if let back {
                        Button(action: back) {
                            Label("Back", systemImage: "chevron.left").font(.body.weight(.semibold))
                                .padding(.vertical, 8).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    } else {
                        Image("MolterraMark").resizable().frame(width: 28, height: 28)
                            .clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
                        Text("Molterra").font(.title3.bold()).tracking(-0.8)
                    }
                    Spacer()
                    Text("Demo").font(.footnote.weight(.semibold)).padding(.horizontal, 12)
                        .padding(.vertical, 6).background(Color.tile, in: Capsule())
                }
                if let progress {
                    ProgressView(value: Double(progress.0), total: Double(progress.1))
                        .accessibilityLabel("Step \(progress.0) of \(progress.1)")
                }
            }
            .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 8)
            .background(Color(uiColor: .systemBackground))
        }
        .safeAreaInset(edge: .bottom) {
            if !size.isAccessibilitySize {
                VStack(spacing: 10) { actions }
                    .padding(.horizontal, 20).padding(.vertical, 12).background(Color(uiColor: .systemBackground))
            }
        }
    }
}

struct Entry: View {
    let label: String, keyboard: UIKeyboardType, content: UITextContentType?, hint: String
    @Binding var text: String

    init(_ label: String, text: Binding<String>, keyboard: UIKeyboardType = .default,
         content: UITextContentType? = nil, hint: String = "") {
        self.label = label
        self._text = text
        self.keyboard = keyboard
        self.content = content
        self.hint = hint
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.medium)).accessibilityHidden(true)
            TextField(hint, text: $text).keyboardType(keyboard).textContentType(content)
                .font(.title3).padding(14).background(Color.tile, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityLabel(label)
        }
    }
}

struct Check: View {
    let title: String, detail: String?, ticked: Bool, action: () -> Void
    init(_ title: String, detail: String? = nil, ticked: Bool, action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.ticked = ticked
        self.action = action
    }
    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: ticked ? "checkmark.square.fill" : "square").font(.title3).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(Color.explanation) }
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }.padding(14).background(Color.tile, in: RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title).accessibilityHint(detail ?? "")
        .accessibilityValue(ticked ? "Ticked" : "Not ticked")
        .accessibilityAddTraits(ticked ? .isSelected : [])
    }
}

/// One card per area of life. Opening a card shows its own terms; both answers carry equal weight.
struct LifeAreas: View {
    @Binding var answers: Onboarding
    @State private var open: Onboarding.LifeArea?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Data picture").font(.subheadline.weight(.medium))
            Text(answers.picture).font(.title.bold()).tracking(-0.7).accessibilityIdentifier("picture")
            ProgressView(value: Double(answers.areas.count), total: Double(Onboarding.LifeArea.allCases.count))
                .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18).background(Color.tile, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
        VStack(spacing: 0) {
            ForEach(Onboarding.LifeArea.allCases) { area in
                Row(area.title, answers.status(of: area), area.icon) { open = open == area ? nil : area }
                    .accessibilityIdentifier(area.rawValue)
                if open == area { card(area).padding(.bottom, 16) }
                Divider()
            }
        }
        Text("Demo: turning an area on records your choice only. Nothing is linked or collected, and nothing leaves this phone.")
            .font(.footnote).foregroundStyle(Color.explanation)
    }

    @ViewBuilder private func card(_ area: Onboarding.LifeArea) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                Fact("Collected", area.collected)
                Fact("How", area.how)
                Fact("Recipient", Onboarding.recipient)
                Fact("Purpose", area.purpose)
                Fact("Retention", Onboarding.retention)
                Fact("Reward", Onboarding.reward)
            }
            if let share = answers.areas[area] {
                if area == .assistants {
                    Text("Which assistants do you use?").font(.headline)
                    ForEach(Onboarding.Assistant.allCases, id: \.self) { assistant in
                        Check(assistant.rawValue, ticked: answers.assistants.contains(assistant)) {
                            answers.toggle(assistant)
                        }
                    }
                }
                Text("Connect").font(.headline)
                ForEach(area.routes, id: \.self) { route in
                    Check(route, detail: "Simulated in this demo", ticked: share.route == route) {
                        answers.connect(area, route: route)
                    }
                }
                Action("Turn off \(area.title)", secondary: true) { answers.turnOff(area) }
            } else {
                Action("Turn on \(area.title)", secondary: true) { answers.turnOn(area, at: Date()) }
                Action("Not now", secondary: true) { open = nil }
            }
        }
    }
}

struct PrivacyChoices: View {
    @Binding var answers: Onboarding

    var body: some View {
        Check("Join the reward program",
              detail: "Molterra offers \(Onboarding.reward) for data you choose to share. Joining is optional. You can leave at any time in Privacy, and you are not treated differently if you do not join.",
              ticked: answers.rewardProgram) { answers.rewardProgram.toggle() }
        Check("Use my precise location",
              detail: "Precise location is sensitive personal information. Without this, Molterra uses your ZIP code or approximate area only.",
              ticked: answers.preciseLocation) { answers.preciseLocation.toggle() }
        Check("Share app analytics",
              detail: "Content-free usage counts that help fix the app. This never affects offers or rewards.",
              ticked: answers.analytics) { answers.analytics.toggle() }
        Text("Rewards in this demo are simulated and have no cash value.")
            .font(.footnote).foregroundStyle(Color.explanation)
    }
}

struct ConsentReceipt: View {
    let answers: Onboarding
    var body: some View {
        VStack(spacing: 0) {
            ForEach(answers.receipt(), id: \.title) { line in Fact(line.title, line.value) }
            if let finished = answers.finishedAt {
                Fact("Recorded", finished.formatted(date: .abbreviated, time: .shortened))
            }
        }
        Text("These answers are held in memory on this phone and clear when you quit. Nothing was sent to Molterra.")
            .font(.footnote).foregroundStyle(Color.explanation)
    }
}

struct TermsText: View {
    var body: some View {
        Heading("Terms")
        Text("Molterra Data · Offline demo").font(.headline)
        Text("This build is a sample. It creates no account, links no source, collects no data and pays nothing. Credits are simulated and have no cash value.")
        Text("You must be 18 or over and live in the United States.")
        Text("Joining the reward program, sharing precise location and sharing analytics are separate choices. They are not part of these terms, and you can use the app without any of them.")
        Text("Location and notification permissions are optional. Declining either does not limit the app or your rewards.")
    }
}

struct PolicyText: View {
    var body: some View {
        Heading("Privacy policy")
        Text("Molterra Data · Offline demo").font(.headline)
        Text("This build uses fictional examples. Your sign-up answers, consent choices, selection, decision, timestamps and simulated credit stay in memory on this device. The app sends nothing to Molterra or other companies. It uses no tracking, advertising or analytics.")
        Text("Sign-up asks for your name, date of birth, home state and ZIP code. If you are under 18 the app keeps none of your answers. Turning on a life area records that choice only. The app asks iPhone for location and notification permission but does not read your location or send notifications in this build.")
        Text("An approved category appears on your sample receipt for up to 30 days. Choose Remove category in Privacy at any time. The decision and credit remain until you reset the demo or quit the app.")
        Text("Choose Delete my account and answers in Privacy to clear everything and start again. Quitting the app clears it too.")
        Text("Connecting a source simulates a checkout. The demo cannot read your purchases, messages or recordings. Disconnecting closes a pending offer.")
        Text("If you use TestFlight, Apple handles beta diagnostics and feedback separately. Send questions through TestFlight without including personal information.")
    }
}
