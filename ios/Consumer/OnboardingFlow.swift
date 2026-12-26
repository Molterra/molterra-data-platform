import SwiftUI

struct OnboardingFlow: View {
    @EnvironmentObject private var account: ParticipantAccount
    @Binding var answers: Onboarding
    let finish: () -> Void

    private enum Sheet: String, Identifiable {
        case signIn, terms, policy
        var id: String { rawValue }
    }
    private enum Field { case email, code, first, last, month, day, year, state, zip }

    @State private var step = Onboarding.Step.start
    @State private var done = false
    @State private var confirmRestart = false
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
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if answers.ineligible {
                StepPage("You’re not eligible right now") {
                    Text("Molterra Data is for people aged 18 and over.")
                    Text(account.demo ? "We have not kept your date of birth or any other answer you gave." :
                            (account.notice.isEmpty ? "Your sign-in record was removed." : "Your setup answers weren’t saved. You can remove your sign-in record below."))
                        .foregroundStyle(Color.explanation)
                } actions: {
                    if !account.demo && !account.notice.isEmpty {
                        Action("Remove sign-in record") { account.perform { try await account.end(erase: true) } }
                    }
                }
            } else if done {
                landing
            } else if step == .start {
                start
            } else {
                current
            }
        }
        .tint(.primary)
        .confirmationDialog("Sign out and clear your setup answers?", isPresented: $confirmRestart, titleVisibility: .visible) {
            Button("Sign out and start over", role: .destructive) { restart() }
            Button("Keep editing", role: .cancel) {}
        } message: {
            Text("For your privacy, answers can’t transfer to another account.")
        }
        .onChange(of: [email, code, first, last, month, day, year, state, zip]) {
            problem = nil
            if step == .code, code.count == 6 { submitCode() }
        }
        .sheet(item: $sheet) { item in
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        switch item {
                        case .signIn: SignInPrivacy(demo: account.demo)
                        case .terms: TermsText()
                        case .policy: PolicyText()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(24)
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
        if !account.demo && step == .name { return { confirmRestart = true } }
        return { go(previous) }
    }

    private func restart() {
        account.perform {
            try await account.end(erase: false)
            answers = Onboarding()
            (email, code, first, last, month, day, year, state, zip) = ("", "", "", "", "", "", "", "", "")
            go(.start)
        }
    }

    private var progress: (Int, Int)? {
        guard let index = answers.steps.firstIndex(of: step), index > 0 else { return nil }
        return (index, answers.steps.count - 1)
    }

    private func page<Content: View, Actions: View>(
        _ title: String, _ reason: String? = nil,
        @ViewBuilder content: () -> Content, @ViewBuilder actions: () -> Actions
    ) -> some View {
        StepPage(title, progress: progress, back: back, content: {
            if let reason { Text(reason).foregroundStyle(Color.explanation) }
            content()
            if let problem {
                Label(problem, systemImage: "exclamationmark.circle.fill").font(.subheadline.weight(.medium))
                    .foregroundStyle(.red).accessibilityIdentifier("problem")
            }
        }, actions: actions)
    }

    private func choose(_ method: Onboarding.Method) {
        if account.demo || method == .email {
            answers.choose(method)
            advance()
        } else {
            authenticate(method == .apple ? .apple : .google)
        }
    }

    private func authenticate(_ method: Onboarding.SignIn, proof: String? = nil) {
        account.perform {
            if let restored = try await account.signIn(method, proof: proof) {
                answers = restored
                finish()
            } else {
                switch method {
                case .apple: answers.choose(.apple)
                case .google: answers.choose(.google)
                case .email(let email): _ = answers.signIn(email: email)
                }
                code = ""
                go(.name)
            }
        }
    }

    // MARK: Start

    private var start: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Wordmark().padding(.top, 10)
                    if !size.isAccessibilitySize {
                        OfferArt(paused: sheet != nil || account.busy)
                            .frame(height: min(340, max(150, proxy.size.height - 480))).frame(maxWidth: .infinity)
                            .padding(.top, 6).layoutPriority(-1)
                    }
                    Text("Get paid for the data you choose to share")
                        .font(.largeTitle.bold()).tracking(-1.2).accessibilityAddTraits(.isHeader)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
                    Button { sheet = .signIn } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "lock.fill").accessibilityHidden(true)
                            Text("Signing in won’t sync your activity.")
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "chevron.right").font(.caption.bold()).accessibilityHidden(true)
                        }
                        .font(.subheadline.weight(.medium)).foregroundStyle(Color.explanation)
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("See what Apple, Google and email sign-in share with Molterra.")
                    Spacer(minLength: 12)
                    VStack(spacing: 10) {
                        SignInButton(.apple) { choose(.apple) }
                        SignInButton(.google) { choose(.google) }
                        SignInButton(.email) { choose(.email) }
                    }
                    VStack(spacing: 4) {
                        Text("By continuing you agree to the Terms and Privacy Policy.")
                            .multilineTextAlignment(.center).foregroundStyle(Color.explanation)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 18) {
                            Button("Terms") { sheet = .terms }
                            Button("Privacy Policy") { sheet = .policy }
                        }.fontWeight(.semibold).underline().buttonStyle(.plain)
                    }
                    .font(.caption).frame(maxWidth: .infinity).padding(.top, 14)
                }
                .padding(.horizontal, 24).padding(.bottom, 12)
                .frame(minHeight: proxy.size.height)
            }
        }
        .background((colorScheme == .light ? Color.ivory : Color(uiColor: .systemBackground)).ignoresSafeArea())
    }

    // MARK: Questions

    @ViewBuilder private var current: some View {
        switch step {
        case .start: EmptyView()
        case .email:
            page("What’s your email?", account.demo ? "We send a 6-digit code to confirm it’s yours. In this demo no email is sent." : "We’ll email a 6-digit code to confirm it’s yours.") {
                Entry("Email", text: $email, keyboard: .emailAddress, content: .emailAddress, hint: "name@example.com")
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .focused($focus, equals: .email).onAppear { focus = .email }
                    .submitLabel(.continue).onSubmit { submitEmail() }
            } actions: {
                Action("Continue") { submitEmail() }
            }
        case .code:
            page("Enter the 6-digit code",
                 account.demo ? "A real build would email it to \(emailAddress). In this demo the code is \(Onboarding.demoCode)." : "Check \(emailAddress). The code expires in 10 minutes.") {
                CodeEntry(code: $code).focused($focus, equals: .code).onAppear { focus = .code }
            } actions: {
                Action("Verify") { submitCode() }
                if !account.demo {
                    Action("Send another code", secondary: true) {
                        account.perform {
                            try await account.requestCode(emailAddress)
                            code = ""
                            focus = .code
                        }
                    }
                }
            }
        case .name:
            page("What’s your legal name?", "Use the name on your government ID. Real payouts will need it to match.") {
                Entry("First name", text: $first, content: .givenName).autocorrectionDisabled()
                    .focused($focus, equals: .first).onAppear { focus = .first }
                    .submitLabel(.next).onSubmit { focus = .last }
                Entry("Last name", text: $last, content: .familyName).autocorrectionDisabled().focused($focus, equals: .last)
                    .submitLabel(.continue).onSubmit { submitName() }
            } actions: {
                Action("Continue") { submitName() }
            }
        case .birth:
            page("When were you born?", "You must be 18 or over. If you are younger, we discard your setup answers.") {
                HStack(alignment: .top, spacing: 10) {
                    Entry("Month", text: $month, keyboard: .numberPad, hint: "MM")
                        .focused($focus, equals: .month).onAppear { focus = .month }
                        .onChange(of: month) { carry($month, 2, into: $day, .day) }
                    Entry("Day", text: $day, keyboard: .numberPad, hint: "DD").focused($focus, equals: .day)
                        .onChange(of: day) { carry($day, 2, into: $year, .year) }
                    Entry("Year", text: $year, keyboard: .numberPad, hint: "YYYY").focused($focus, equals: .year)
                        .onChange(of: year) { carry($year, 4, into: nil, nil) }
                        .frame(minWidth: 110)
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
            page("Where do you live?", "Molterra Data is available in the United States. Your state decides which privacy rules apply to you.") {
                HStack(alignment: .top, spacing: 10) {
                    Entry("State", text: $state, content: .addressState, hint: "Missouri or MO")
                        .autocorrectionDisabled().focused($focus, equals: .state).onAppear { focus = .state }
                    Entry("ZIP code", text: $zip, keyboard: .numberPad, content: .postalCode, hint: "5 digits")
                        .focused($focus, equals: .zip)
                }
                if let match = Onboarding.state(matching: state), match.name.lowercased() != state.lowercased() {
                    Label(match.name, systemImage: "checkmark.circle.fill").font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.brandGreen)
                }
            } actions: {
                Action("Continue") {
                    if answers.setHome(state: state, zip: zip) { advance() } else {
                        problem = "Enter a US state and a 5-digit ZIP code."
                    }
                }
            }
        case .location:
            page("See offers near you", "Optional. Next, iPhone asks for your permission.") {
                LocationArt(zip: answers.zip ?? "")
                    .frame(maxWidth: .infinity)
                Points([
                    ("location.fill", "Used only while the app is open."),
                    ("scope", "You can choose approximate location in the iPhone prompt."),
                    ("mappin.and.ellipse", "If you skip this, Molterra uses ZIP code \(answers.zip ?? "you typed"). You can still use the app and earn the same rewards.")
                ])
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
            page("Know when an offer arrives", "Optional. Next, iPhone asks for your permission.") {
                NotificationArt().frame(maxWidth: .infinity)
                Points([
                    ("clock.fill", "Most offers expire in 24 hours. A notification tells you one has arrived."),
                    ("megaphone.fill", "Molterra does not use notifications for advertising."),
                    ("tray.fill", "If you skip this, offers wait in your inbox. You can still use the app and earn the same rewards.")
                ])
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
            page("Choose what to share", "Every area starts off. Open one to see exactly what it covers, then decide. You can skip this and change it later in Privacy.") {
                LifeAreas(answers: $answers)
            } actions: {
                Action("Continue") { advance() }
            }
        case .choices:
            page("Privacy choices", "Three separate choices, all off. None is needed to finish.") {
                PrivacyChoices(answers: $answers)
            } actions: {
                Action("Continue") { advance() }
            }
        case .review:
            page("Check your answers", "This is your consent receipt. Edit anything before you finish.") {
                ConsentReceipt(answers: answers) { section in
                    switch section {
                    case .account:
                        if account.demo { go(.start) } else { confirmRestart = true }
                    case .you: go(.name)
                    case .permissions: go(.location)
                    case .sharing: go(.picture)
                    case .choices: go(.choices)
                    }
                }
                if !account.demo {
                    Text(account.notice).font(.subheadline)
                    Action("Save setup to my account") {
                        account.perform {
                            let setup = try AccountSetup(first: first, last: last, answers: answers)
                            try await account.save(setup)
                            answers.finish(at: Date())
                            done = true
                        }
                    }
                    Action("Continue without saving", secondary: true) { answers.finish(at: Date()); done = true }
                }
            } actions: {
                if account.demo {
                    Action("Finish setup") { answers.finish(at: Date()); done = true }
                }
            }
        }
    }

    private var emailAddress: String {
        if case .email(let address) = answers.signIn { return address }
        return email
    }

    /// Keeps a date part to its digits and moves on, with any digits typed past the end, once it is full.
    private func carry(_ part: Binding<String>, _ length: Int, into next: Binding<String>?, _ field: Field?) {
        if let whole = Onboarding.birthParts(in: part.wrappedValue) {
            (month, day, year) = whole
            focus = .year
            return
        }
        // A separator, as in 4/ or 4/2, ends this part and sends the rest to the next box.
        if let cut = part.wrappedValue.firstIndex(where: { !($0.isASCII && $0.isNumber) }), let next, let field {
            let head = String(part.wrappedValue[..<cut].prefix(length))
            let rest = String(part.wrappedValue[part.wrappedValue.index(after: cut)...])
            part.wrappedValue = head.count == 1 ? "0" + head : head
            guard !head.isEmpty else { return }
            if !rest.isEmpty { next.wrappedValue = rest }
            focus = field
            return
        }
        let digits = part.wrappedValue.filter { $0.isASCII && $0.isNumber }
        if digits != part.wrappedValue || digits.count > length { part.wrappedValue = String(digits.prefix(length)) }
        guard digits.count >= length, let next, let field, focus != field else { return }
        if digits.count > length { next.wrappedValue = String(digits.dropFirst(length)) }
        focus = field
    }

    private func submitEmail() {
        guard let address = Onboarding.validEmail(email) else { problem = "Enter a valid email address."; return }
        if account.demo { _ = answers.signIn(email: address); code = ""; advance(); return }
        account.perform {
            try await account.requestCode(address)
            email = address
            code = ""
            advance()
        }
    }

    private func submitCode() {
        if !account.demo {
            guard code.count == 6 else { problem = "Enter all six digits."; return }
            authenticate(.email(email), proof: code)
            return
        }
        if answers.accepts(code: code) { advance() } else { problem = "That code does not match. Use the demo code shown above." }
    }

    private func submitName() {
        if answers.setName(first: first, last: last) { advance() } else { problem = "Enter your first and last name." }
    }

    // MARK: Landing

    private var landing: some View {
        StepPage("You’re set up\(answers.name.flatMap { $0.split(separator: " ").first }.map { ", \($0)" } ?? "")") {
            Text("Here is where things stand. Change any of it in Privacy.").foregroundStyle(Color.explanation)
            VStack(spacing: 0) {
                Fact("Sharing", answers.picture)
                Fact("Notifications", answers.notifications == .allowed ? "On" : "Off · Offers wait in your inbox")
                Fact("Location", answers.location == .allowed ? "On while using the app" : "Off · ZIP \(answers.zip ?? "")")
                Fact("Reward program", answers.rewardProgram ? "Joined" : "Not joined")
            }
            .padding(.horizontal, 16).padding(.top, 4)
            .background(Color.tile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Points([
                ("tray.fill", "Offers arrive in your inbox. Each one asks for one thing and waits for your answer."),
                ("lock.fill", account.profile == nil ? "Setup stays on this phone. Credits are simulated." : "Your setup is saved with Molterra. Credits are simulated.")
            ])
        } actions: {
            Action("Open Molterra") { finish() }
        }
    }
}

// MARK: - Page

struct Wordmark: View {
    var large = false

    var body: some View {
        HStack(spacing: large ? 12 : 8) {
            Image("MolterraMark").resizable()
                .frame(width: large ? 54 : 28, height: large ? 54 : 28)
                .clipShape(RoundedRectangle(cornerRadius: large ? 15 : 8, style: .continuous))
                .accessibilityHidden(true)
            Text("Molterra")
                .font(large ? .system(size: 44, weight: .bold) : .title3.bold())
                .tracking(large ? -2 : -0.8)
        }
    }
}

struct DemoTag: View {
    @EnvironmentObject private var account: ParticipantAccount
    var body: some View {
        Text(account.demo ? "Demo" : "Sample study").font(.footnote.weight(.semibold)).padding(.horizontal, 12)
            .padding(.vertical, 6).background(Color.tile, in: Capsule())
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
        // The bars sit beside the page, not over it: on iOS 18 a tap on a bar over the page also reached the control beneath.
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                if let back {
                    Button(action: back) {
                        Image(systemName: "chevron.left").font(.body.weight(.semibold))
                            .frame(width: 44, height: 44).background(Color.tile, in: Circle())
                    }.buttonStyle(.plain).accessibilityLabel("Back")
                } else {
                    Wordmark()
                }
                if let progress {
                    GeometryReader { proxy in
                        Capsule().fill(Color.tile)
                        Capsule().fill(Color.primary)
                            .frame(width: proxy.size.width * CGFloat(progress.0) / CGFloat(progress.1))
                    }
                    .frame(height: 4)
                    .accessibilityElement().accessibilityLabel("Step \(progress.0) of \(progress.1)")
                } else {
                    Spacer()
                }
                DemoTag()
            }
            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 6)
            .background(Color(uiColor: .systemBackground))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Heading(title).fixedSize(horizontal: false, vertical: true)
                    content
                    if size.isAccessibilitySize { VStack(spacing: 10) { actions } }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, 18).padding(.bottom, 32)
            }
            .scrollDismissesKeyboard(.interactively)
            if !size.isAccessibilitySize {
                VStack(spacing: 10) { actions }
                    .padding(.horizontal, 24).padding(.vertical, 12).background(Color(uiColor: .systemBackground))
            }
        }
    }
}

private struct SignInMark: View {
    let method: Onboarding.Method

    var body: some View {
        Group {
            switch method {
            case .apple: Image(systemName: "apple.logo").font(.title3)
            case .google: Image("google-g").resizable().scaledToFit().frame(width: 22, height: 22)
            case .email: Image(systemName: "envelope.fill").font(.body)
            }
        }.frame(width: 28).accessibilityHidden(true)
    }
}

private struct SignInPrivacy: View {
    let demo: Bool

    var body: some View {
        Heading("Sign-in & privacy")
        if demo {
            Text("This offline demo creates no account and sends no email. Here’s how sign-in works when connected.")
                .foregroundStyle(Color.explanation)
        } else {
            Text("When sign-in is enabled, use the same method each time to return to your account.")
                .foregroundStyle(Color.explanation)
        }
        VStack(alignment: .leading, spacing: 16) {
            method(.apple, "Apple confirms your identity. Molterra doesn’t ask Apple for your name or email.")
            method(.google, "Google may share your basic profile and email. We don’t request access to your inbox, calendar or search history.")
            method(.email, "Molterra sends your address to Resend to deliver a one-time code.")
        }
        Divider()
        VStack(alignment: .leading, spacing: 8) {
            Text("Your account").font(.headline)
            Text("Each method creates a separate account. Molterra keeps a coded ID and a session record even if you leave setup. You can delete your account in Privacy.")
            Text("The logos show examples. Signing in doesn’t connect those apps or import your activity. You choose whether to save your setup or approve each offer.")
        }
    }

    private func method(_ method: Onboarding.Method, _ description: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            SignInMark(method: method)
            VStack(alignment: .leading, spacing: 4) {
                Text(method.rawValue).font(.headline)
                Text(description).foregroundStyle(Color.explanation)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Apple, Google and email carry the same weight: one height, one shape, each with its own mark.
struct SignInButton: View {
    let method: Onboarding.Method, action: () -> Void
    init(_ method: Onboarding.Method, action: @escaping () -> Void) {
        self.method = method
        self.action = action
    }

    var body: some View {
        let dark = method == .apple
        Button(action: action) {
            ZStack {
                Text("Continue with \(method == .email ? "email" : method.rawValue)").font(.headline)
                    .frame(maxWidth: .infinity).padding(.horizontal, 44)
                HStack {
                    SignInMark(method: method)
                    Spacer()
                }
            }
            .foregroundStyle(dark ? Color(uiColor: .systemBackground) : Color.primary)
            .padding(.horizontal, 18).frame(maxWidth: .infinity, minHeight: 54)
            .background(dark ? Color.primary : Color(uiColor: .systemBackground),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.primary.opacity(dark ? 0 : 0.22), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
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
            Text(label).font(.subheadline.weight(.medium)).foregroundStyle(Color.explanation).accessibilityHidden(true)
            TextField(hint, text: $text).keyboardType(keyboard).textContentType(content)
                .font(.title3).padding(.horizontal, 14).frame(minHeight: 54)
                .background(Color.tile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel(label)
        }
    }
}

/// Six boxes over one field, so paste and the iPhone code suggestion both work.
struct CodeEntry: View {
    @Binding var code: String
    @FocusState private var focused: Bool

    var body: some View {
        let digits = Array(code)
        ZStack {
            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { index in
                    Text(index < digits.count ? String(digits[index]) : " ")
                        .font(.title.weight(.semibold).monospacedDigit())
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .background(Color.tile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(Color.primary, lineWidth: focused && index == min(digits.count, 5) ? 2 : 0))
                }
            }.accessibilityHidden(true)
            TextField("", text: $code).keyboardType(.numberPad).textContentType(.oneTimeCode)
                .focused($focused).foregroundStyle(.clear).tint(.clear)
                .frame(maxWidth: .infinity, minHeight: 60).contentShape(Rectangle())
                .accessibilityLabel("6-digit code")
                .onChange(of: code) {
                    let clean = String(code.filter { $0.isASCII && $0.isNumber }.prefix(6))
                    if clean != code { code = clean }
                }
        }
    }
}

struct Points: View {
    let items: [(icon: String, text: String)]
    init(_ items: [(String, String)]) { self.items = items.map { (icon: $0.0, text: $0.1) } }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(items, id: \.text) { item in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: item.icon).font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandGreen)
                        .frame(width: 24, height: 22).accessibilityHidden(true)
                    Text(item.text).fixedSize(horizontal: false, vertical: true)
                }
            }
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
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.semibold))
                    if let detail { Text(detail).font(.subheadline).foregroundStyle(Color.explanation) }
                }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: ticked ? "checkmark.circle.fill" : "circle").font(.title2)
                    .foregroundStyle(ticked ? Color.brandGreen : Color.primary.opacity(0.3)).accessibilityHidden(true)
            }
            .padding(.horizontal, 16).frame(minHeight: 56).padding(.vertical, 6)
            .background(Color.tile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.primary, lineWidth: ticked ? 1.5 : 0))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title).accessibilityHint(detail ?? "")
        .accessibilityValue(ticked ? "Ticked" : "Not ticked")
        .accessibilityAddTraits(ticked ? .isSelected : [])
    }
}

// MARK: - Life areas

extension Onboarding.Assistant {
    var brand: BrandMark.Brand? {
        switch self {
        case .chatGPT: return .chatGPT
        case .claude: return .claude
        case .gemini: return .gemini
        case .muse: return .muse
        case .other: return nil
        }
    }
}

/// What an area looks like: the companies' own marks where the area is about them, a glyph otherwise.
struct AreaBadge: View {
    let area: Onboarding.LifeArea
    var size: CGFloat = 40

    private var brands: [BrandMark.Brand] {
        switch area {
        case .rides: return [.uber, .lyft]
        case .assistants: return [.chatGPT, .claude, .gemini, .muse]
        default: return []
        }
    }

    var body: some View {
        if brands.isEmpty {
            Image(systemName: area.icon + ".fill").font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(Color.brandGreen).frame(width: size, height: size)
                .background(Color.paleGreen, in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
                .accessibilityHidden(true)
        } else {
            let each = brands.count > 2 ? size * 0.68 : size
            HStack(spacing: -each * 0.26) {
                ForEach(Array(brands.enumerated()), id: \.offset) { index, brand in
                    BrandMark(brand: brand, size: each).zIndex(Double(brands.count - index))
                }
            }
            .frame(height: size)
        }
    }
}

/// A compact chooser. Each tile opens that area's own sheet; nothing changes until the sheet is confirmed.
struct LifeAreas: View {
    @Binding var answers: Onboarding
    @State private var open: Onboarding.LifeArea?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: size.isAccessibilitySize ? 1 : 2),
                  spacing: 12) {
            ForEach(Onboarding.LifeArea.allCases) { area in
                let on = answers.areas[area] != nil
                Button { open = area } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top) {
                            AreaBadge(area: area)
                            Spacer(minLength: 4)
                            Text(on ? "On" : "Off").font(.caption.weight(.bold))
                                .foregroundStyle(on ? Color.white : Color.explanation)
                                .padding(.horizontal, 9).padding(.vertical, 4).fixedSize()
                                .background(on ? Color.brandGreen : Color.primary.opacity(0.07), in: Capsule())
                        }
                        Spacer(minLength: 14)
                        Text(area.title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                        Text(area.summary).font(.caption).foregroundStyle(Color.explanation)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                    }
                    .multilineTextAlignment(.leading)
                    .padding(14).frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
                    .background(Color.tile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(Color.brandGreen, lineWidth: on ? 1.5 : 0))
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(area.title).accessibilityValue(answers.status(of: area))
                .accessibilityHint("Opens the details for this area").accessibilityAddTraits(.isButton)
                .accessibilityIdentifier(area.rawValue)
            }
        }
        Text(answers.picture).font(.subheadline.weight(.semibold)).accessibilityIdentifier("picture")
        Text("Turning an area on records your choice only. No source is linked and no content is collected.")
            .font(.footnote).foregroundStyle(Color.explanation)
            .sheet(item: $open) { area in
                AreaSheet(area: area, answers: answers) { share, route, assistants in
                    answers.confirm(area, share: share, route: route, assistants: assistants, at: Date())
                    open = nil
                } cancel: { open = nil }
            }
    }
}

/// One area's terms and choices. Choices are staged here and applied only by Confirm.
struct AreaSheet: View {
    let area: Onboarding.LifeArea
    let confirm: (Bool, String?, Set<Onboarding.Assistant>) -> Void
    let cancel: () -> Void
    @State private var share: Bool
    @State private var route: String?
    @State private var assistants: Set<Onboarding.Assistant>
    @Environment(\.dynamicTypeSize) private var size

    init(area: Onboarding.LifeArea, answers: Onboarding,
         confirm: @escaping (Bool, String?, Set<Onboarding.Assistant>) -> Void, cancel: @escaping () -> Void) {
        self.area = area
        self.confirm = confirm
        self.cancel = cancel
        _share = State(initialValue: answers.areas[area] != nil)
        _route = State(initialValue: answers.areas[area]?.route)
        _assistants = State(initialValue: answers.assistants)
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    AreaBadge(area: area, size: 52)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(area.title).font(.title.bold()).tracking(-0.8).accessibilityAddTraits(.isHeader)
                        Text("Read what this covers, then choose. Nothing changes until you confirm.")
                            .foregroundStyle(Color.explanation)
                    }
                    VStack(spacing: 0) {
                        Fact("Collected", area.collected)
                        Fact("How", area.how)
                        Fact("Recipient", Onboarding.recipient)
                        Fact("Purpose", area.purpose)
                        Fact("Retention", Onboarding.retention)
                        Fact("Reward", Onboarding.reward)
                    }
                    Text("Your choice").font(.title3.bold())
                    VStack(spacing: 8) {
                        Check("Share this area", ticked: share) { share = true }
                        Check("Not now", ticked: !share) { share = false }
                    }
                    if share {
                        if area == .assistants {
                            Text("Which assistants do you use?").font(.title3.bold())
                            VStack(spacing: 8) {
                                ForEach(Onboarding.Assistant.allCases, id: \.self) { assistant in
                                    AssistantChip(assistant: assistant, assistants: $assistants)
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("How to connect").font(.title3.bold())
                            Text("Optional. Simulated in this demo.").font(.subheadline).foregroundStyle(Color.explanation)
                        }
                        VStack(spacing: 8) {
                            ForEach(area.routes, id: \.self) { item in
                                Check(item, ticked: route == item) { route = route == item ? nil : item }
                            }
                        }
                    }
                    if size.isAccessibilitySize { buttons }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 24)
            }
            .contentShape(Rectangle())
            if !size.isAccessibilitySize {
                buttons.padding(.horizontal, 24).padding(.vertical, 12).background(Color(uiColor: .systemBackground))
            }
        }
        .tint(.primary)
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(false)
    }

    private var buttons: some View {
        VStack(spacing: 10) {
            Action("Confirm") { confirm(share, share ? route : nil, share ? assistants : []) }
            Action("Cancel", secondary: true, action: cancel)
        }
    }
}

struct AssistantChip: View {
    let assistant: Onboarding.Assistant
    @Binding var assistants: Set<Onboarding.Assistant>

    var body: some View {
        HStack(spacing: 10) {
            if let brand = assistant.brand {
                BrandMark(brand: brand, size: 34)
            } else {
                Image(systemName: "ellipsis").font(.subheadline.weight(.bold)).frame(width: 34, height: 34)
                    .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 9.5, style: .continuous))
                    .accessibilityHidden(true)
            }
            Text(assistant.rawValue).font(.body.weight(.semibold)).accessibilityHidden(true)
            Spacer(minLength: 0)
            // Only the native switch changes consent; the rest of the row is a safe scroll surface.
            Toggle(assistant.rawValue, isOn: Binding(
                get: { assistants.contains(assistant) },
                set: { enabled in
                    if enabled { assistants.insert(assistant) } else { assistants.remove(assistant) }
                }
            )).labelsHidden().tint(Color.brandGreen).accessibilityLabel(assistant.rawValue)
        }
        .padding(.horizontal, 12).frame(minHeight: 56)
        .background(Color.tile, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Choices and receipt

struct PrivacyChoices: View {
    @Binding var answers: Onboarding

    var body: some View {
        VStack(spacing: 12) {
            choice("Join the reward program", $answers.rewardProgram,
                   "Molterra offers \(Onboarding.reward) for data you choose to share. Joining is optional. You can leave at any time in Privacy, and you are not treated differently if you do not join.")
            choice("Use my precise location", $answers.preciseLocation,
                   "Precise location is sensitive personal information. Without this, Molterra uses your ZIP code or approximate area only.")
            choice("Share app analytics", $answers.analytics,
                   "Content-free usage counts that help fix the app. This never affects offers or rewards.")
        }
        Text("Rewards in this demo are simulated and have no cash value.")
            .font(.footnote).foregroundStyle(Color.explanation)
    }

    private func choice(_ title: String, _ value: Binding<Bool>, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: value) { Text(title).font(.body.weight(.semibold)) }.tint(Color.brandGreen)
                .accessibilityHint(detail)
            Text(detail).font(.subheadline).foregroundStyle(Color.explanation).accessibilityHidden(true)
        }
        .padding(16).background(Color.tile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

struct ConsentReceipt: View {
    @EnvironmentObject private var account: ParticipantAccount
    let answers: Onboarding
    var edit: ((Onboarding.Section) -> Void)?

    var body: some View {
        let lines = answers.receipt(demo: account.demo)
        ForEach(Onboarding.Section.allCases, id: \.self) { section in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(section.rawValue).font(.headline)
                    Spacer()
                    if let edit {
                        Button("Edit") { edit(section) }.font(.subheadline.weight(.semibold)).underline()
                            .buttonStyle(.plain).accessibilityLabel("Edit \(section.rawValue)")
                    }
                }
                .padding(.bottom, 4)
                ForEach(lines.filter { $0.section == section }, id: \.title) { line in Fact(line.title, line.value) }
                if section == .sharing { Fact("Total", answers.picture) }
                if section == .choices, let finished = answers.finishedAt {
                    Fact("Recorded", finished.formatted(date: .abbreviated, time: .shortened))
                }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 2)
            .background(Color.tile, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        Text(account.demo ? "These answers are held in memory on this phone and clear when you quit. Nothing was sent to Molterra." :
                "Device permissions, connection routes and assistant names stay on this phone. Saving setup doesn’t approve an offer.")
            .font(.footnote).foregroundStyle(Color.explanation)
    }
}

struct TermsText: View {
    @EnvironmentObject private var account: ParticipantAccount
    var body: some View {
        Heading("Terms")
        Text("Molterra Data · Sample study").font(.headline)
        Text(account.demo ? "This offline sample creates no account. Credits are simulated and have no cash value." :
                "Signing in creates a Molterra Data account. Saving your setup is optional. The study links no real sources and credits have no cash value.")
        Text("You must be 18 or over and live in the United States.")
        Text("Joining the reward program, sharing precise location and sharing analytics are separate choices. They are not part of these terms, and you can use the app without any of them.")
        Text("Location and notification permissions are optional. Declining either does not limit the app or your rewards.")
    }
}

struct PolicyText: View {
    @EnvironmentObject private var account: ParticipantAccount
    var body: some View {
        Heading("Privacy policy")
        Text("Molterra Data · Sample study").font(.headline)
        if account.demo {
            Text("Your answers and choices stay in memory on this phone. The offline demo sends nothing to Molterra.")
        } else {
            Text("Molterra verifies your Apple or Google token, or sends your address and a one-time code to Resend for delivery. We keep a coded account identifier and a session record, not the raw address, code or provider token. Quit and sign in again to restore a saved setup.")
            Text("Only if you choose Save setup, Molterra keeps your legal name, birth date, state, ZIP, area and privacy choices and save time for eligibility and setup until account deletion. These records aren’t sent to Foundry. Changes to saved choices are sent when you tap Done.")
            Text("You can delete your account in Privacy. This removes the profile and sign-in link, not any records required for accounting. If you don’t finish setup, the sign-in record remains until deletion.")
        }
        Text("Turning on a life area records that choice only. The app asks iPhone for location and notification permission but does not read your location or send notifications in this build.")
        Text("An approved category appears on your sample receipt for up to 30 days. Choose Remove category in Privacy at any time. The decision and credit remain until you reset the demo or quit the app.")
        Text("Connecting a source simulates a checkout. The demo cannot read your purchases, messages or recordings. Disconnecting closes a pending offer.")
        Text("If you use TestFlight, Apple handles beta diagnostics and feedback separately. Send questions through TestFlight without including personal information.")
    }
}
