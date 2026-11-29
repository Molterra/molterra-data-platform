import SwiftUI

private struct WorkspaceRevisionKey: EnvironmentKey {
    static let defaultValue = 0
}
extension EnvironmentValues {
    var workspaceRevision: Int {
        get { self[WorkspaceRevisionKey.self] }
        set { self[WorkspaceRevisionKey.self] = newValue }
    }
}

struct WorkspaceRefresh: Equatable {
    let query: String
    let revision: Int
}

struct WorkspaceView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        TabView {
            HomeView(model: model, recordings: model.recordings, sync: model.sync)
                .tabItem { Label("Today", systemImage: "sun.max") }
            CallsView(api: model.api)
                .tabItem { Label("Meetings", systemImage: "text.book.closed") }
            MemoryView(api: model.api)
                .tabItem { Label("Memory", systemImage: "square.stack.3d.up") }
        }.id("\(model.session?.user.id.uuidString ?? "")/\(model.session?.organization.id.uuidString ?? "")").tint(Palette.olive)
            .environment(\.workspaceRevision, model.workspaceRevision)
    }
}

struct CallsView: View {
    @Environment(\.workspaceRevision) private var revision
    let api: APIClient
    @State private var rows: [CallRow] = []
    @State private var marks: [String: CompanyMark] = [:]
    @State private var markRequests: [BrandRequest] = []
    @State private var query = ""
    @State private var cursor: String?
    @State private var loadedQuery: String?
    @State private var loadedPages = 0
    @State private var loading = false
    @State private var error: String?
    @State private var requestID = UUID()
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    MolterraWordmark().padding(.top, 6)
                    PageHeading(title: "Meetings", subtitle: "Notes and transcripts from across your workspace.")
                    SearchField(text: $query, prompt: "Search conversations")
                    if loading && rows.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                    if let error { RetryMessage(message: error) { Task { await load() } } }
                    if rows.isEmpty && !loading && error == nil {
                        EmptyState(symbol: "text.book.closed", title: query.isEmpty ? "No meetings yet" : "No matching meetings", detail: query.isEmpty ? "Notes from your iPhone, Mac, and connected meetings will appear here." : "Try a company, person, or meeting title.")
                    }
                    if !rows.isEmpty { SectionHeading(title: query.isEmpty ? "Recent meetings" : "Search results", detail: "\(rows.count) \(rows.count == 1 ? "meeting" : "meetings")") }
                    ForEach(rows) { row in
                        NavigationLink { MeetingNoteView(meetingId: row.id, title: row.headline, api: api) } label: { meetingRow(row) }
                            .buttonStyle(TactileButtonStyle())
                    }
                    if cursor != nil {
                        Button(loading ? "Loading…" : "Load more meetings") { Task { await load(more: true) } }
                            .font(TypeStyle.row).frame(maxWidth: .infinity, minHeight: 48).disabled(loading)
                    }
                }.padding(24).padding(.bottom, 20)
            }.background(Palette.paper).foregroundStyle(Palette.ink).toolbar(.hidden, for: .navigationBar)
                .task(id: WorkspaceRefresh(query: query, revision: revision)) {
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                    await load()
                }.refreshable { await load() }
        }
    }
    private func meetingRow(_ row: CallRow) -> some View {
        let mark = marks[row.id.uuidString]
        let domain = BrandIdentity.domain(row.counterpart?.domain, or: mark?.domain)
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                IdentityMark(name: row.counterpart?.name ?? mark?.company ?? row.headline, domain: domain, symbol: row.counterpart?.name == nil && mark?.company == nil ? "waveform" : nil, size: 44)
                VStack(alignment: .leading, spacing: 5) {
                    Text(row.counterpart?.name ?? mark?.company ?? "Your conversation").font(TypeStyle.caption.weight(.medium)).foregroundStyle(Palette.ink)
                    if let date = row.occurredAt { Text(date, format: .dateTime.month(.abbreviated).day().hour().minute()).font(TypeStyle.caption).foregroundStyle(Palette.soft) }
                }
                Spacer(minLength: 4)
                Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Palette.soft)
            }
            Text(row.headline).font(TypeStyle.quote).foregroundStyle(Palette.ink).lineLimit(3)
            if let tldr = row.tldr, !tldr.isEmpty { Text(tldr).font(TypeStyle.body).foregroundStyle(Palette.soft).lineSpacing(4).lineLimit(3) }
            Hairline()
            HStack(spacing: 12) {
                SourceBadge(provider: row.channel)
                Spacer(minLength: 0)
                if row.status != "ready" { Text(row.status.replacingOccurrences(of: "_", with: " ").capitalized).font(TypeStyle.caption).foregroundStyle(Palette.olive) }
                else if let minutes = row.durationMin { Text("\(minutes) min").font(TypeStyle.caption).foregroundStyle(Palette.soft) }
            }
        }.surface()
    }
    private func load(more: Bool = false) async {
        let requestQuery = query
        let id = UUID(); requestID = id
        loading = true
        defer { if requestID == id { loading = false } }
        do {
            let appending = more && loadedQuery == requestQuery && cursor != nil
            let pageCount = appending || loadedQuery != requestQuery ? 1 : max(1, loadedPages)
            var next = appending ? cursor : nil
            var fresh: [CallRow] = []
            var fetchedPages = 0
            // Refetch the visible history using fresh cursors. Publishing only
            // after all pages succeed preserves the old list on interruption.
            for _ in 0..<pageCount {
                let page: CallPage = try await api.get(APIQuery.path("/api/notes/calls", items: ["q": requestQuery, "cursor": next]))
                guard !Task.isCancelled, requestID == id, query == requestQuery else { return }
                fresh += page.rows
                fetchedPages += 1
                next = page.cursor
                if next == nil { break }
            }
            var ids = Set(appending ? rows.map(\.id) : [])
            let unique = fresh.filter { ids.insert($0.id).inserted }
            if appending { rows += unique }
            else { rows = unique }
            loadedPages = appending ? loadedPages + fetchedPages : fetchedPages
            loadedQuery = requestQuery
            cursor = next; error = nil
            let missing = unique.filter { BrandIdentity.logoURL(domain: $0.counterpart?.domain) == nil }
            let requests = rows.filter { BrandIdentity.logoURL(domain: $0.counterpart?.domain) == nil }
                .map { BrandRequest(key: $0.id.uuidString, title: $0.counterpart?.name ?? $0.headline, attendees: $0.attendees ?? []) }
            marks = BrandBatch(requests: requests).retaining(marks, from: markRequests)
            markRequests = requests
            let resolved = try? await api.resolveBrands(missing.map { BrandRequest(key: $0.id.uuidString, title: $0.counterpart?.name ?? $0.headline, attendees: $0.attendees ?? []) })
            guard !Task.isCancelled, requestID == id, query == requestQuery else { return }
            marks.merge(resolved ?? [:]) { _, latest in latest }
        } catch is CancellationError { }
        catch { if !Task.isCancelled && requestID == id { self.error = error.localizedDescription } }
    }
}

struct MeetingNoteView: View {
    @Environment(\.workspaceRevision) private var revision
    @Environment(\.dismiss) private var dismiss
    let meetingId: UUID
    let title: String
    let api: APIClient
    @State private var note: CallNote?
    @State private var mark: CompanyMark?
    @State private var error: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 13) {
                    IdentityMark(name: note?.counterpart?.name ?? mark?.company ?? title, domain: BrandIdentity.domain(note?.counterpart?.domain, or: mark?.domain), symbol: note?.counterpart?.name == nil && mark?.company == nil ? "waveform" : nil, size: 52)
                    VStack(alignment: .leading, spacing: 5) {
                        Eyebrow(title: "Meeting notes")
                        if let company = note?.counterpart?.name ?? mark?.company { Text(company).font(TypeStyle.row) }
                    }
                    Spacer(minLength: 0)
                }
                Text(note?.headline ?? title).font(TypeStyle.title).tracking(-0.35).fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("meeting-title")
                if let error { RetryMessage(message: error) { Task { await load() } } }
                if let note {
                    if !note.attendees.isEmpty { Label(note.attendees.joined(separator: " · "), systemImage: "person.2").font(TypeStyle.caption).foregroundStyle(Palette.soft) }
                    if let tldr = note.tldr, !tldr.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Eyebrow(title: "At a glance", color: Palette.olive)
                            ReadingText(text: tldr)
                        }.surface(Palette.mint.opacity(0.55))
                    }
                    if note.status != "ready" { Label("Your note is still being prepared. Pull down to refresh.", systemImage: "clock").font(TypeStyle.metadata).foregroundStyle(Palette.soft) }
                    ForEach(Array(note.sections.enumerated()), id: \.offset) { _, section in
                        VStack(alignment: .leading, spacing: 18) {
                            SectionHeading(title: section.title)
                            Hairline()
                            ForEach(Array(section.bullets.enumerated()), id: \.offset) { _, bullet in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text("•").font(TypeStyle.reading).foregroundStyle(Palette.olive).accessibilityHidden(true)
                                    VStack(alignment: .leading, spacing: 8) {
                                        ReadingText(text: bullet.text)
                                        if let ms = bullet.atMs { timestamp(ms) }
                                        else if let cite = bullet.cite { Text(cite).font(TypeStyle.caption).foregroundStyle(Palette.soft) }
                                    }
                                }
                            }
                        }
                    }
                    ForEach(Array(note.callouts.enumerated()), id: \.offset) { _, callout in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(callout.lead).font(TypeStyle.section)
                            ReadingText(text: callout.text)
                        }.surface(Palette.peach.opacity(0.6))
                    }
                    if !note.leftOpen.isEmpty {
                        SectionHeading(title: "Left open")
                        ForEach(Array(note.leftOpen.enumerated()), id: \.offset) { _, item in
                            VStack(alignment: .leading, spacing: 8) { Text(item.text).font(TypeStyle.reading).lineSpacing(4); if let ms = item.atMs { timestamp(ms) } }
                        }
                    }
                    if !note.sources.isEmpty {
                        SectionHeading(title: "Sources")
                        ForEach(Array(note.sources.enumerated()), id: \.offset) { _, source in
                            DisclosureGroup {
                                VStack(alignment: .leading, spacing: 10) {
                                    if let locator = source.locator { Text(locator).font(TypeStyle.caption).foregroundStyle(Palette.soft) }
                                    ForEach(Array(source.lines.enumerated()), id: \.offset) { _, line in
                                        VStack(alignment: .leading, spacing: 4) {
                                            if let head = line.head { Text(head).font(TypeStyle.caption.weight(.medium)) }
                                            Text(line.body).font(TypeStyle.body).lineSpacing(4).textSelection(.enabled)
                                        }
                                    }
                                    if let url = APIQuery.safeLink(source.url) { Link("Open source", destination: url) }
                                }.padding(.vertical, 10)
                            } label: {
                                HStack(spacing: 10) {
                                    IdentityMark(name: source.label, domain: BrandIdentity.providerDomain(source.tool ?? source.channel), symbol: "doc.text", size: 32)
                                    Text(source.label).font(TypeStyle.body).foregroundStyle(Palette.ink)
                                }
                            }
                        }
                    }
                } else if error == nil { ProgressView("Opening your note…") }
                NavigationLink { TranscriptView(meetingId: meetingId, title: title, api: api) } label: {
                    ActionLabel(title: "Read the transcript", icon: "arrow.right").background(.white, in: RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(TactileButtonStyle())
            }.padding(24).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
        }.background(Palette.paper).foregroundStyle(Palette.ink).toolbar(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    DeleteMeetingButton(meetingId: meetingId) { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let note, note.status == "ready" {
                        ShareLink(item: NoteExport.text(note)) { Label("Share note", systemImage: "square.and.arrow.up") }
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline).task(id: WorkspaceRefresh(query: meetingId.uuidString, revision: revision)) { await load() }.refreshable { await load() }
    }
    private func timestamp(_ milliseconds: Int) -> some View {
        Text(Duration.seconds(Double(milliseconds) / 1000).formatted(.time(pattern: .minuteSecond)))
            .font(TypeStyle.caption.monospacedDigit()).foregroundStyle(Palette.olive)
    }
    private func load() async {
        do {
            let fresh: CallNote = try await api.get("/api/notes/call/\(meetingId)")
            guard !Task.isCancelled else { return }
            if note?.counterpart?.name != fresh.counterpart?.name || note?.counterpart?.domain != fresh.counterpart?.domain || note?.headline != fresh.headline || note?.attendees != fresh.attendees { mark = nil }
            note = fresh; error = nil
            if BrandIdentity.logoURL(domain: fresh.counterpart?.domain) == nil {
                let result = try? await api.resolveBrands([BrandRequest(key: "note", title: fresh.counterpart?.name ?? fresh.headline, attendees: fresh.attendees)])
                guard !Task.isCancelled else { return }
                if let result { mark = result["note"] }
            }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

struct MemoryView: View {
    @Environment(\.workspaceRevision) private var revision
    let api: APIClient
    @State private var rows: [MemoryRow] = []
    @State private var marks: [String: CompanyMark] = [:]
    @State private var markRequests: [BrandRequest] = []
    @State private var query = ""
    @State private var loading = false
    @State private var error: String?
    @State private var requestID = UUID()
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 24) {
                    MolterraWordmark().padding(.top, 6)
                    PageHeading(title: "Memory", subtitle: "People, companies, and the context you share.")
                    SearchField(text: $query, prompt: "Find a person or company")
                    if loading && rows.isEmpty { ProgressView().frame(maxWidth: .infinity) }
                    if let error { RetryMessage(message: error) { Task { await load() } } }
                    if rows.isEmpty && !loading && error == nil {
                        EmptyState(symbol: "square.stack.3d.up", title: query.isEmpty ? "Your workspace memory" : "No matches", detail: query.isEmpty ? "Your conversations and connected sources build this shared record." : "Try a person or company name.")
                    }
                    if !rows.isEmpty { SectionHeading(title: query.isEmpty ? "People and companies" : "Search results", detail: "\(rows.count) \(rows.count == 1 ? "connection" : "connections")") }
                    if !rows.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                                if index > 0 { Hairline().padding(.leading, 67).padding(.vertical, 20) }
                                NavigationLink { MemoryDetail(entityId: row.id, api: api) } label: { memoryRow(row) }
                                    .buttonStyle(TactileButtonStyle())
                            }
                        }.surface()
                    }
                }.padding(24).padding(.bottom, 20)
            }.background(Palette.paper).foregroundStyle(Palette.ink).toolbar(.hidden, for: .navigationBar)
                .task(id: WorkspaceRefresh(query: query, revision: revision)) {
                    do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                    await load()
                }.refreshable { await load() }
        }
    }
    private func memoryRow(_ row: MemoryRow) -> some View {
        HStack(spacing: 15) {
            IdentityMark(name: row.name, domain: BrandIdentity.domain(row.domain, or: marks[row.id.uuidString]?.domain), person: row.kind == "person", size: 52)
            VStack(alignment: .leading, spacing: 7) {
                Text(row.name).font(TypeStyle.row).fixedSize(horizontal: false, vertical: true)
                Text(row.relation ?? row.kind.capitalized).font(TypeStyle.caption).foregroundStyle(Palette.soft)
                Text("\(row.meetings) \(row.meetings == 1 ? "meeting" : "meetings") · \(row.threads) \(row.threads == 1 ? "thread" : "threads")")
                    .font(TypeStyle.caption).foregroundStyle(Palette.soft)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(TypeStyle.caption).foregroundStyle(Palette.soft)
        }.foregroundStyle(Palette.ink).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
    }

    private func load() async {
        let requestQuery = query
        let id = UUID(); requestID = id
        loading = true
        defer { if requestID == id { loading = false } }
        do {
            let page: MemoryPage = try await api.get(APIQuery.path("/api/notes/memory", items: ["q": requestQuery]))
            guard !Task.isCancelled, requestID == id, requestQuery == query else { return }
            rows = page.rows; error = nil
            let missing = rows.filter { $0.kind == "company" && BrandIdentity.logoURL(domain: $0.domain) == nil }
            let requests = missing.map { BrandRequest(key: $0.id.uuidString, title: $0.name) }
            marks = BrandBatch(requests: requests).retaining(marks, from: markRequests)
            markRequests = requests
            let result = try? await api.resolveBrands(requests)
            guard !Task.isCancelled, requestID == id, requestQuery == query else { return }
            if let result { marks.merge(result) { _, latest in latest } }
        } catch { if !Task.isCancelled && requestID == id { self.error = error.localizedDescription } }
    }
}

struct MemoryDetail: View {
    @Environment(\.workspaceRevision) private var revision
    let entityId: UUID
    let api: APIClient
    @State private var note: MemoryNote?
    @State private var marks: [String: CompanyMark] = [:]
    @State private var markRequests: [BrandRequest] = []
    @State private var error: String?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let error { RetryMessage(message: error) { Task { await load() } } }
                if let note {
                    VStack(alignment: .leading, spacing: 20) {
                        HStack {
                            IdentityMark(name: note.name, domain: BrandIdentity.domain(note.domain, or: marks["company"]?.domain), person: note.kind == "person", size: 68)
                            Spacer()
                            Eyebrow(title: note.kind?.capitalized ?? "Workspace memory")
                        }
                        Text(note.name).font(TypeStyle.display).tracking(-0.35)
                        if let relation = note.relation { Text(relation).font(TypeStyle.body).foregroundStyle(Palette.soft) }
                        if let company = note.orgName {
                            HStack(spacing: 9) { IdentityMark(name: company, domain: BrandIdentity.domain(note.orgDomain, or: marks["employer"]?.domain), size: 28); Text(company).font(TypeStyle.body) }
                        }
                    }
                    Hairline()
                    if let stands = note.stands {
                        VStack(alignment: .leading, spacing: 12) {
                            Eyebrow(title: "Where things stand", color: Palette.olive)
                            ReadingText(text: stands)
                        }.surface(Palette.mint.opacity(0.55))
                    }
                    facts("What we know", values: note.facts)
                    facts("Decisions", values: note.decisions)
                    if !note.people.isEmpty {
                        SectionHeading(title: "People")
                        VStack(spacing: 16) {
                            ForEach(Array(note.people.enumerated()), id: \.offset) { index, person in
                                if index > 0 { Hairline().padding(.leading, 50) }
                                HStack(spacing: 12) {
                                    IdentityMark(name: person.name, person: true, size: 38)
                                    VStack(alignment: .leading, spacing: 5) {
                                        Text(person.name).font(TypeStyle.row)
                                        if let role = person.roleTag { Text(role).font(TypeStyle.caption).foregroundStyle(Palette.soft) }
                                    }
                                    Spacer(minLength: 0)
                                }
                            }
                        }.surface()
                    }
                    if !note.meetings.isEmpty {
                        SectionHeading(title: "Related meetings")
                        ForEach(Array(note.meetings.enumerated()), id: \.offset) { _, meeting in
                            if let id = meeting.sessionId {
                                NavigationLink { MeetingNoteView(meetingId: id, title: meeting.gist, api: api) } label: { recordRow(meeting, note: note) }.buttonStyle(TactileButtonStyle())
                            } else if let url = APIQuery.safeLink(meeting.url) { Link(destination: url) { recordRow(meeting, note: note) }.buttonStyle(TactileButtonStyle()) }
                            else { Text(meeting.gist).font(TypeStyle.body).foregroundStyle(Palette.soft) }
                        }
                    }
                } else if error == nil { ProgressView("Opening workspace memory…") }
            }.padding(24).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
        }.background(Palette.paper).foregroundStyle(Palette.ink).toolbar(.visible, for: .navigationBar)
            .navigationBarTitleDisplayMode(.inline).task(id: WorkspaceRefresh(query: entityId.uuidString, revision: revision)) { await load() }.refreshable { await load() }
    }
    private func recordRow(_ meeting: MemoryMeeting, note: MemoryNote) -> some View {
        HStack(spacing: 12) {
            IdentityMark(name: note.name, domain: BrandIdentity.domain(note.domain, or: marks["company"]?.domain), person: note.kind == "person", size: 36)
            VStack(alignment: .leading, spacing: 5) {
                Text(meeting.gist).font(TypeStyle.row)
                if let date = meeting.occurredAt { Text(date, format: .dateTime.month(.abbreviated).day().year()).font(TypeStyle.caption).foregroundStyle(Palette.soft) }
            }
            Spacer(minLength: 0)
            Image(systemName: "arrow.up.right").font(.caption).foregroundStyle(Palette.soft)
        }.foregroundStyle(Palette.ink).surface()
    }
    private func facts(_ title: String, values: [MemoryFact]) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if !values.isEmpty { SectionHeading(title: title); Hairline() }
            ForEach(Array(values.enumerated()), id: \.offset) { _, fact in
                VStack(alignment: .leading, spacing: 8) {
                    ReadingText(text: fact.text)
                    if let cite = fact.cite { Label(cite, systemImage: "text.quote").font(TypeStyle.caption).foregroundStyle(Palette.soft) }
                }
            }
        }
    }
    private func load() async {
        do {
            let fresh: MemoryNote = try await api.get("/api/notes/memory/\(entityId)")
            guard !Task.isCancelled else { return }
            note = fresh; error = nil
            var requests: [BrandRequest] = []
            if fresh.kind == "company", BrandIdentity.logoURL(domain: fresh.domain) == nil { requests.append(BrandRequest(key: "company", title: fresh.name)) }
            if let company = fresh.orgName, BrandIdentity.logoURL(domain: fresh.orgDomain) == nil { requests.append(BrandRequest(key: "employer", title: company)) }
            marks = BrandBatch(requests: requests).retaining(marks, from: markRequests)
            markRequests = requests
            let result = try? await api.resolveBrands(requests)
            guard !Task.isCancelled else { return }
            if let result { marks.merge(result) { _, latest in latest } }
        } catch { if !Task.isCancelled { self.error = error.localizedDescription } }
    }
}

struct RetryMessage: View {
    let message: String
    let retry: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(message, systemImage: "exclamationmark.circle").font(TypeStyle.metadata)
            Button("Try again", action: retry).font(TypeStyle.row).padding(.vertical, 8)
        }.foregroundStyle(Palette.soft).surface(Palette.peach.opacity(0.5))
    }
}
