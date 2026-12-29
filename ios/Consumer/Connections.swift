import AVFoundation
import SwiftUI
import UniformTypeIdentifiers
import VisionKit

@MainActor
final class ReceiptSync: ObservableObject {
    @Published private(set) var folder: URL?
    @Published private(set) var files: [LocalReceipt] = []
    @Published private(set) var reading = false
    @Published var note: String?
    private var reviewed = Set<Data>()
    var savedFiles = Set<Data>() {
        didSet { files.removeAll { savedFiles.contains($0.id) } }
    }
    private var job: Task<Void, Never>?

    private var access: FolderAccess?
    @Published private(set) var canRemember = false
    @Published private(set) var needsReconnect = false

    var disclosure: String {
        canRemember
            ? "This iPhone remembers your folder for this account and checks it when you return. Files stay on your phone or with your Files provider."
            : "Checks the folder when you return until you quit or sign out."
    }

    func restore(directory: URL, scope: Data) {
        release()
        do {
            let access = try FolderAccess(directory: directory, scope: scope)
            self.access = access
            canRemember = true
            folder = try access.restore()
            refresh()
        } catch {
            needsReconnect = canRemember
            note = "Choose your receipt folder again to resume."
        }
    }

    func connect(_ url: URL) {
        guard disconnect() else { return }
        folder = url
        refresh()
        do { try access?.remember(url) }
        catch { note = "Access lasts for this session. Choose the folder again after signing in." }
    }

    @discardableResult func disconnect() -> Bool {
        do { try access?.forget() }
        catch {
            note = "Couldn’t remove folder access. Unlock your phone and try again."
            return false
        }
        stop()
        return true
    }

    func release() {
        stop()
        access = nil
        canRemember = false
    }

    private func stop() {
        job?.cancel()
        job = nil
        reviewed.removeAll()
        files.removeAll()
        reading = false
        needsReconnect = false
        folder = nil
        note = nil
    }

    func finish(_ receipt: LocalReceipt) {
        reviewed.insert(receipt.id)
        files.removeAll { $0.id == receipt.id }
    }

    func refresh() {
        guard let folder, !reading else { return }
        reading = true
        note = nil
        job = Task {
            defer { if !Task.isCancelled { reading = false } }
            do {
                let scan = try await ReceiptFolder.scan(folder, previous: files, reviewed: reviewed.union(savedFiles))
                try Task.checkCancellation()
                let previous = Set(files.map(\.id))
                files = scan.receipts.filter { !reviewed.contains($0.id) && !savedFiles.contains($0.id) }
                if let new = files.first(where: { !previous.contains($0.id) }) {
                    _ = await AssistantReminders.purchases.send(file: new)
                    guard !Task.isCancelled else { return }
                }
                if scan.skipped > 0 {
                    note = "Some files were skipped. Use up to 20 receipts under 8 MB each."
                }
            } catch {
                guard !Task.isCancelled else { return }
                files = []
                note = "Can’t read this folder. Check Files or choose another folder."
            }
        }
    }
}

struct ReceiptConnection: View {
    @EnvironmentObject private var receipts: ReceiptSync
    @State private var picking = false
    var primary = false
    var compact = false

    var body: some View {
        Group {
            if let folder = receipts.folder {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill").foregroundStyle(Color.brandGreen)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(folder.lastPathComponent).font(.headline).lineLimit(1)
                        Text(receipts.reading ? "Checking receipts…" :
                             receipts.files.isEmpty ? "No new receipts" : "\(receipts.files.count) ready to review")
                            .font(.footnote).foregroundStyle(Color.secondary)
                    }
                    Spacer()
                    if receipts.reading { ProgressView() }
                    Menu {
                        Button("Check for receipts", systemImage: "arrow.clockwise") { receipts.refresh() }
                        Button("Change folder", systemImage: "folder") { picking = true }
                        Button("Disconnect folder", systemImage: "minus.circle", role: .destructive) { receipts.disconnect() }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }.accessibilityLabel("Receipt folder options")
                }.frame(minHeight: 55)
            } else if compact {
                Button { picking = true } label: {
                    Label("Receipt folder", systemImage: "folder").font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color.tile, in: RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain).accessibilityLabel("Sync a receipt folder")
            } else if primary {
                Action("Choose receipt folder") { picking = true }
            } else {
                Button { picking = true } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "folder").font(.title3)
                        Text("Sync a receipt folder").font(.body.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                    }.frame(minHeight: 52).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            if let note = receipts.note { Text(note).font(.footnote).foregroundStyle(.secondary) }
            if receipts.needsReconnect {
                Button("Forget saved folder", role: .destructive) { receipts.disconnect() }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url): receipts.connect(url)
            case .failure: receipts.note = "Couldn’t open that folder. Try again in Files."
            }
        }
    }
}

struct ReceiptInbox: View {
    @EnvironmentObject private var receipts: ReceiptSync
    @EnvironmentObject private var account: ParticipantAccount
    @Binding var answers: Onboarding
    @State private var selected: LocalReceipt?
    @State private var checkout: ShoppingOffer?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(account.checkout?.offers ?? [], id: \.offerId) { offer in
                Divider()
                Row("Store checkout", "Review by " + offer.expiresAt.formatted(date: .abbreviated, time: .shortened),
                    "bag") { checkout = offer }
            }
            ForEach(receipts.files) { receipt in
                Divider()
                Row(receipt.choices.count == 1 ? receipt.choices[0].title : "Review receipt", receipt.name, "doc.text") {
                    selected = receipt
                }
            }
        }
        .sheet(item: $selected) { file in
            DecisionSheet(start: .receipt(file))
        }
        .sheet(item: $checkout) { offer in
            DecisionSheet(start: .store(offer))
        }
    }
}

struct StoreConnection: View {
    @EnvironmentObject private var account: ParticipantAccount
    var compact = false
    @State private var pairing = false
    @State private var disconnect = false
    var body: some View {
        if !account.demo {
            if account.checkout?.linked == true {
                HStack {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brandGreen)
                    Text("Store connected").font(.headline)
                    Spacer()
                    Menu {
                        Button("Refresh", systemImage: "arrow.clockwise") { Task { await account.syncStore() } }
                        Button("Disconnect store", systemImage: "minus.circle", role: .destructive) { disconnect = true }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }.accessibilityLabel("Store options")
                }
                .confirmationDialog("Stop receiving new checkouts? Existing offers keep their expiry.",
                                    isPresented: $disconnect, titleVisibility: .visible) {
                    Button("Disconnect store", role: .destructive) { Task { await account.syncStore(.disconnect) } }
                }
                if !compact { StorePushControl() }
            } else if account.checkout?.available == true {
                Button { pairing = true } label: {
                    if compact {
                        Label("Pair a store", systemImage: "qrcode.viewfinder").font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(Color.tile, in: RoundedRectangle(cornerRadius: 14))
                    } else {
                        HStack(spacing: 12) {
                            Image(systemName: "qrcode.viewfinder").font(.title3)
                            Text("Pair a store").font(.body.weight(.semibold))
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.secondary)
                        }.frame(minHeight: 50).contentShape(Rectangle())
                    }
                }.buttonStyle(.plain)
                .sheet(isPresented: $pairing) { PairingSheet().presentationDetents([.large]).presentationBackground(Color(uiColor: .systemBackground)) }
            }
            if !compact { StoreRetry() }
        }
    }
}

struct StoreRetry: View {
    @EnvironmentObject private var account: ParticipantAccount
    var body: some View {
        if let problem = account.storeProblem {
            Button { Task { await account.syncStore() } } label: {
                Label(problem, systemImage: "arrow.clockwise").font(.footnote).multilineTextAlignment(.leading)
            }
        }
    }
}

struct PairingSheet: View {
    @EnvironmentObject private var account: ParticipantAccount
    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var scanError = false
    @State private var pass = ""
    @State private var notify = false
    @State private var connecting = false
    @State private var failedAlerts = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Heading("Link a store")
                    Text("Use the private pass from a participating store to get checkout offers on your account.")
                    if account.checkout?.pushAvailable == true {
                        Toggle("Alert me after checkout", isOn: $notify).font(.headline).tint(.brandGreen)
                        Text("Optional. Apple delivers alerts to this phone. Molterra keeps its push token for up to 30 days, replacing any previous phone.")
                            .font(.footnote).foregroundStyle(Color.explanation)
                    }
                    Text("You choose what to share each time. Disconnect anytime. Molterra keeps the link record until account deletion.")
                        .font(.subheadline).foregroundStyle(Color.explanation)
                    if DataScannerViewController.isSupported {
                        Action("Scan store pass") {
                            Task {
                                let allowed = await AVCaptureDevice.requestAccess(for: .video)
                                guard allowed && DataScannerViewController.isAvailable else { scanError = true; return }
                                scanError = false
                                camera = true
                            }
                        }
                    }
                    PasteButton(payloadType: String.self) { values in
                        if values.count == 1, let value = values.first { connect(value) }
                    }.tint(.brandGreen).accessibilityLabel("Paste and link store")
                    HStack {
                        SecureField("Paste store pass", text: $pass)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onChange(of: pass) { pass = String(pass.prefix(80)) }
                        Button("Pair") { connect(pass) }.fontWeight(.semibold).disabled(pass.isEmpty)
                    }.padding().background(Color.tile, in: RoundedRectangle(cornerRadius: 14))
                    if scanError { Text("Couldn’t open the camera. Paste the pass instead.").font(.footnote) }
                    if account.checkingStore { ProgressView("Connecting…") }
                    if let problem = account.storeProblem { Text(problem).font(.subheadline) }
                }.padding(.horizontal, 24).padding(.bottom, 24)
            }
            .toolbar { Button("Cancel") { dismiss() } }
            .alert("Store linked", isPresented: $failedAlerts) {
                Button("Done") { dismiss() }
            } message: { Text("Alerts couldn’t start. Your offers will still appear in Inbox.") }
            .fullScreenCover(isPresented: $camera) {
                ZStack(alignment: .bottom) {
                    PassScanner { result in
                        camera = false
                        if let result { connect(result) } else { scanError = true }
                    }.ignoresSafeArea()
                    Button("Cancel") { camera = false }.buttonStyle(.borderedProminent).tint(.black)
                }
            }
        }.disabled(connecting).interactiveDismissDisabled(connecting)
    }

    private func connect(_ value: String) {
        guard !account.pairing, !connecting else { return }
        pass = ""
        connecting = true
        Task {
            defer { connecting = false }
            await account.syncStore(.connect(value.trimmingCharacters(in: .whitespacesAndNewlines)))
            guard account.checkout?.linked == true else { return }
            if notify {
                do { try await account.changeCheckoutAlerts(enabled: true) }
                catch { failedAlerts = true; return }
            }
            dismiss()
        }
    }
}

private struct PassScanner: UIViewControllerRepresentable {
    let finish: (String?) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(finish) }
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(recognizedDataTypes: [.barcode(symbologies: [.qr])],
                                                recognizesMultipleItems: false, isHighlightingEnabled: true)
        scanner.delegate = context.coordinator
        let coordinator = context.coordinator
        Task { @MainActor in
            do { try scanner.startScanning() } catch { coordinator.complete(nil) }
        }
        return scanner
    }
    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {}
    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator: Coordinator) {
        scanner.stopScanning()
        coordinator.done = true
    }

    @MainActor final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var done = false
        let finish: (String?) -> Void
        init(_ finish: @escaping (String?) -> Void) { self.finish = finish }
        func complete(_ pass: String?) {
            guard !done else { return }
            done = true
            finish(pass)
        }
        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem],
                         allItems: [RecognizedItem]) {
            for case .barcode(let barcode) in addedItems {
                if let value = barcode.payloadStringValue, value.hasPrefix("sq1_") { complete(value) }
            }
        }
        func dataScanner(_ dataScanner: DataScannerViewController, becameUnavailableWithError error: DataScannerViewController.ScanningUnavailable) {
            complete(nil)
        }
    }
}

struct SourceSetup: View {
    let store: Bool
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var account: ParticipantAccount
    @EnvironmentObject private var receipts: ReceiptSync
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var alerts = AssistantReminders.purchases
    @State private var sample = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: store ? "bag.fill" : "icloud.fill")
                        .font(.largeTitle).foregroundStyle(store ? Color.brandGreen : .blue)
                    Heading(store ? "Store account" : "Receipt folder")
                    if store {
                        if account.demo {
                            Text("Link a participating store once. When you check out, an offer arrives in Inbox.")
                            Action("Try a sample checkout") { sample = true }
                            Text("Preview only. No store will be linked.").font(.footnote).foregroundStyle(.secondary)
                        } else {
                            if account.checkout == nil && account.checkingStore { ProgressView("Checking your account…") }
                            else if account.checkout?.linked == true {
                                Text("Eligible checkouts arrive in Inbox. You decide whether to share each category.")
                            } else if account.checkout?.available != true && account.storeProblem == nil {
                                Text("Store pairing isn’t available for this account yet. You can still use a receipt folder.")
                            }
                            StoreConnection()
                        }
                    } else {
                        Text("Pick a folder just for receipts. Molterra suggests categories from images, PDFs and text files.")
                        Text(receipts.disclosure).font(.subheadline).foregroundStyle(Color.explanation)
                        ReceiptConnection(primary: true)
                        if receipts.folder != nil {
                            Text("Review new receipts in Inbox. Only the category you approve goes to the study.")
                                .foregroundStyle(Color.explanation)
                            if alerts.enabled && !alerts.blocked {
                                Label("Purchase alerts enabled", systemImage: "bell.badge").font(.headline)
                            } else if alerts.blocked, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                                Link("Open notification settings", destination: url)
                            } else {
                                Action("Turn on purchase alerts") { Task { await alerts.enable() } }
                            }
                        }
                    }
                }.padding(22).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toolbar { Button("Done") { dismiss() } }
        }.tint(.primary)
        .presentationDetents([.medium, .large])
        .task(id: phase) { if phase == .active { await alerts.refresh() } }
        .sheet(isPresented: $sample) { DecisionSheet(start: .store(.sample())) }
    }
}
