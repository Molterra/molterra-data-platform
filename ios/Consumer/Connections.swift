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

    func connect(_ url: URL) {
        disconnect()
        folder = url
        refresh()
    }

    func disconnect() {
        job?.cancel()
        job = nil
        reviewed.removeAll()
        files.removeAll()
        reading = false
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
                .sheet(isPresented: $pairing) { PairingSheet().presentationDetents([.medium, .large]).presentationBackground(Color(uiColor: .systemBackground)) }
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

private struct PairingSheet: View {
    @EnvironmentObject private var account: ParticipantAccount
    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var scanError = false
    @State private var pass = ""

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Heading("Pair a store")
                    Text("Scan or paste your private store pass to get a review request after each eligible checkout.")
                    Text("Disconnect anytime to stop new offers. Molterra keeps the link record until account deletion.")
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
            .fullScreenCover(isPresented: $camera) {
                ZStack(alignment: .bottom) {
                    PassScanner { result in
                        camera = false
                        if let result { connect(result) } else { scanError = true }
                    }.ignoresSafeArea()
                    Button("Cancel") { camera = false }.buttonStyle(.borderedProminent).tint(.black)
                }
            }
        }.disabled(account.checkingStore).interactiveDismissDisabled(account.checkingStore)
    }

    private func connect(_ value: String) {
        guard !account.pairing else { return }
        pass = ""
        Task {
            await account.syncStore(.connect(value.trimmingCharacters(in: .whitespacesAndNewlines)))
            if account.checkout?.linked == true { dismiss() }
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
