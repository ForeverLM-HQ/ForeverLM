import OSLog
import SwiftUI

// MARK: - Concept card links and Circle on the iPhone
//
// The Mac's two concept card features, on the phone (product owner,
// 2026-12-19: "if ideas in these visual explainers 'work together' or link to
// each other then those links should also be there; and i should be able to
// dynamically click to generate new explanation visuals based on an existing
// one; let me maybe circle some stuff and then type"). Under an open card, the
// cards it links to and the cards that link to it (`ConceptLinkGraph`), each a
// tap away; and Circle: loops drawn with a finger over the card and a line on
// what the new card should show, drawn in the background on the learner's chat
// model and saved under Concepts as a close-up of the card it came from. What
// was circled, the writing call, the new card's page and the loop script are
// the Mac's own (`Shared/Models/ConceptBranchWriting.swift`).
//
// And two of the phone's own (product owner, 2026-12-21: "an easy way to, from
// my phone, give feedback on these concept cards and update / edit / change
// them"; "phone also should be able to create concept cards"): Change, said or
// typed under the open card itself or on the Circle sheet, which redraws the
// card in place with an Undo; and New Card, a card drawn from what the learner says it should
// show, about the source they are reading or have Concepts narrowed to.

// MARK: - Links

/// The links between concept cards as the phone reads them: each card's
/// `concept.json`, from its unpacked files
/// (`MobileAnimationSiteStore.conceptManifest`), kept by card at the revision
/// it was read from. A link is kept by the card that makes it, so the cards
/// that link to an open card are found by reading every card; each is read
/// once a revision, the open card first, and a strip fills in as they arrive.
/// A card too large to fetch for its links alone (a video card) is read once
/// it is shown, its files unpacked to play it (`shown`).
@MainActor
@Observable
final class MobileConceptLinkStore {
    static let shared = MobileConceptLinkStore()

    /// A card's package is fetched for its links only up to this size: a video
    /// card's stays in iCloud, its links unread until it is opened.
    static let manifestFetchLimit: Int64 = 3 * 1_024 * 1_024

    /// Each card's links, by card id: only the cards that keep some.
    private(set) var manifests: [String: ConceptCardManifest] = [:]
    /// The revision each card was last asked for at, and the one it was read at.
    @ObservationIgnored private var revisions: [String: String] = [:]
    @ObservationIgnored private var readRevisions: [String: String] = [:]
    @ObservationIgnored private var queue: [(id: String, revision: String)] = []
    @ObservationIgnored private var reading: Task<Void, Never>?
    private static let logger = Logger(subsystem: "com.foreverlm.mobile", category: "ConceptLinks")

    /// The cards linked to `cardID` among `cards`, both ways round, in the
    /// strip's order.
    func neighbours(of cardID: String, among cards: [ConceptReview.Card]) -> [ConceptNeighbour] {
        let titles = Dictionary(cards.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        return ConceptLinkGraph.neighbours(of: cardID, manifests: manifests, titles: titles)
    }

    /// Reads the links of every card in `cards` not yet read at its current
    /// revision, `first` before the rest.
    func read(_ cards: [MobileSpacePage], first: String?) {
        for card in cards { revisions[card.id] = card.bodyRevision ?? "" }
        let queued = Set(queue.map(\.id))
        let wanted = cards
            .filter { readRevisions[$0.id] != ($0.bodyRevision ?? "") && !queued.contains($0.id) }
            .map { (id: $0.id, revision: $0.bodyRevision ?? "") }
        queue.append(contentsOf: wanted)
        if let first, let index = queue.firstIndex(where: { $0.id == first }), index > 0 {
            queue.insert(queue.remove(at: index), at: 0)
        }
        startReading()
    }

    /// A card on screen, its files unpacked to show it: its links, when they
    /// were too large to fetch before.
    func shown(_ cardID: String) {
        guard let revision = revisions[cardID], readRevisions[cardID] != revision else { return }
        queue.removeAll { $0.id == cardID }
        queue.insert((id: cardID, revision: revision), at: 0)
        startReading()
    }

    private func startReading() {
        guard reading == nil, !queue.isEmpty else { return }
        reading = Task { await self.drain() }
    }

    private func drain() async {
        while !queue.isEmpty {
            let next = queue.removeFirst()
            do {
                let read = try await MobileAnimationSiteStore.shared.conceptManifest(
                    forArtifactID: next.id,
                    revision: next.revision.isEmpty ? nil : next.revision,
                    maxBytes: Self.manifestFetchLimit
                )
                if manifests[next.id] != read.manifest { manifests[next.id] = read.manifest }
                // Not current: asked again when next shown.
                if read.current { readRevisions[next.id] = next.revision }
            } catch {
                // Left unread: the next strip shown asks again.
                Self.logger.error("A concept card's links could not be read: \(error.localizedDescription, privacy: .public)")
            }
        }
        reading = nil
    }
}

/// The cards an open card is linked to, under its picture, as the Mac's
/// `ConceptLinkStrip`: how each stands to it and its title, each opening that
/// card. Nothing is drawn while it has none.
struct MobileConceptLinkStrip: View {
    let cardID: String
    let open: (String) -> Void
    @Environment(MobileSpaceStore.self) private var spaceStore
    private let links = MobileConceptLinkStore.shared

    var body: some View {
        let pages = spaceStore.pages.filter { $0.spaceKind == .animation }
        let neighbours = links.neighbours(of: cardID, among: MobileConceptReviewView.cards(in: pages))
        Group {
            if !neighbours.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        Text("Linked")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 2)
                        ForEach(neighbours) { neighbour in
                            Button {
                                open(neighbour.id)
                            } label: {
                                HStack(spacing: 5) {
                                    Text(neighbour.label)
                                        .foregroundStyle(.secondary)
                                    Text(neighbour.title)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                }
                                .font(.footnote)
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(Capsule().fill(Color.primary.opacity(0.06)))
                                .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("\(neighbour.label) \(neighbour.title)")
                            .accessibilityHint(neighbour.why ?? "Opens this card")
                            .accessibilityIdentifier("concept.link.\(neighbour.id)")
                        }
                    }
                    .padding(.horizontal)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Linked concept cards")
            }
        }
        .onAppear { links.read(pages, first: cardID) }
        .onChange(of: pages) { _, now in links.read(now, first: cardID) }
    }
}

// MARK: - Drawing a new card

enum MobileConceptBranchError: LocalizedError {
    case notSignedIn
    case badResponse(String)
    case tooLarge

    var errorDescription: String? {
        switch self {
        case .notSignedIn: return "Sign in to ForeverLM to draw or change a card."
        case .badResponse(let message): return message
        case .tooLarge: return "This card's page is too large to change on the iPhone. Change it on the Mac, by pointing at a part and saying what should change."
        }
    }
}

/// The cards being drawn or changed on the phone, as the Mac's
/// `ConceptBranchCoordinator`: each in the background on the learner's chat
/// model (they asked for it), listed with a Cancel at the foot of the screens
/// that show cards (`MobileConceptDrawingBanner`). A card drawn from another is
/// saved under Concepts as a close-up of it, a card drawn from words as a card
/// of its own, and a changed card in place, its page as it was kept for Undo.
@MainActor
@Observable
final class MobileConceptBranchCoordinator {
    static let shared = MobileConceptBranchCoordinator()

    struct Drawing: Identifiable, Equatable {
        let id: String
        /// What is being done, with what was asked cut short.
        let label: String
    }

    /// A changed card's page as it was, and the revision the change wrote:
    /// Undo puts the page back while the card still holds that revision.
    struct Undo: Equatable {
        let cardID: String
        let title: String
        let page: String
        let revision: String
    }

    /// How a drawing ended, until the learner puts it away; a card drawn, or a
    /// drawing stopped, goes by itself after a while. A change stays, with its
    /// Undo, until it is put away.
    struct Outcome: Identifiable, Equatable {
        let id: String
        let message: String
        let succeeded: Bool
        /// The card drawn, to open; nil for a change, made on the card shown.
        var cardID: String? = nil
        var undo: Undo? = nil
    }

    private(set) var drawings: [Drawing] = []
    private(set) var outcomes: [Outcome] = []
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]

    func cancel(_ id: String) {
        tasks[id]?.cancel()
    }

    func dismiss(_ outcomeID: String) {
        outcomes.removeAll { $0.id == outcomeID }
    }

    private static func quoted(_ ask: String) -> String {
        "\u{201C}" + (ask.count > 60 ? String(ask.prefix(57)) + "…" : ask) + "\u{201D}"
    }

    /// Runs `work` in the background as a drawing labelled `label`, its outcome
    /// listed when it ends. Returns at once.
    private func start(_ label: String, failure: String, _ work: @escaping @MainActor (String) async throws -> (Outcome, fades: Bool)) {
        let id = UUID().uuidString
        drawings.append(Drawing(id: id, label: label))
        tasks[id] = Task {
            defer {
                self.tasks[id] = nil
                self.drawings.removeAll { $0.id == id }
            }
            do {
                let ended = try await work(id)
                self.finish(ended.0, fades: ended.fades)
            } catch {
                let stopped = error is CancellationError || Task.isCancelled || (error as? URLError)?.code == .cancelled
                self.finish(Outcome(id: id, message: stopped ? "Stopped" : "\(failure): \(error.localizedDescription)", succeeded: false),
                            fades: stopped)
            }
        }
    }

    /// Draw a new card from `card`: what the learner asked, with what they
    /// circled. Returns at once.
    func draw(from card: ConceptReview.Card, ask rawAsk: String, circle: ConceptCircle?, store: MobileSpaceStore) {
        let ask = rawAsk.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ask.isEmpty else { return }
        start("Drawing \(Self.quoted(ask))", failure: "Could not draw the new card") { id in
            try await self.branch(id: id, card: card, ask: ask, circle: circle, store: store)
        }
    }

    /// Draw a card from what the learner says it should show, about
    /// `sourceIDs`. Returns at once.
    func create(ask rawAsk: String, sourceIDs: [String], store: MobileSpaceStore) {
        let ask = rawAsk.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ask.isEmpty else { return }
        start("Drawing \(Self.quoted(ask))", failure: "Could not draw the card") { id in
            let sources = await Self.sources(sourceIDs, about: ask)
            let drawn = try await Self.write(
                system: ConceptBranchWriting.newCardSystemPrompt,
                user: { _ in ConceptBranchWriting.newCardUserMessage(ask: ask, sources: sources.excerpts) },
                picture: nil,
                failure: "Drawing the card failed"
            ) { try ConceptBranchWriting.card(in: $0, fallbackTitle: ask) }
            try Task.checkCancellation()
            let saved = try await store.saveConceptCard(
                title: drawn.title,
                markdown: ConceptBranchWriting.textCopy(
                    description: ConceptBranchWriting.description(ofNew: drawn, ask: ask),
                    card: drawn,
                    sourceTitles: sources.titles
                ),
                siteFiles: [SiteFile(path: SiteFilePath.entryFile, data: Data(ConceptBranchWriting.page(for: drawn).utf8))],
                sourceIDs: sourceIDs
            )
            return (Outcome(id: id, message: "Drew \u{201C}\(drawn.title)\u{201D}", succeeded: true, cardID: saved.id), true)
        }
    }

    /// Change `card` in place: what the learner asked, with what they
    /// circled, the rest of its page as it was. Returns at once.
    func change(_ card: ConceptReview.Card, ask rawAsk: String, circle: ConceptCircle?, store: MobileSpaceStore) {
        let ask = rawAsk.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ask.isEmpty else { return }
        start("Changing \u{201C}\(card.title)\u{201D}: \(Self.quoted(ask))", failure: "Could not change \u{201C}\(card.title)\u{201D}") { id in
            let held = try await store.conceptCardPage(card.id)
            guard ConceptBranchWriting.canChange(page: held.page) else { throw MobileConceptBranchError.tooLarge }
            let query = ([ask, circle?.text ?? ""] + (circle?.parts.flatMap { [$0.question, $0.text] } ?? [])).joined(separator: " ")
            let sources = await Self.sources(held.sourceIDs, about: query)
            let changed = try await Self.write(
                system: ConceptBranchWriting.changeSystemPrompt,
                user: { hasPicture in
                    ConceptBranchWriting.changeUserMessage(
                        cardTitle: card.title, ask: ask, circle: circle, hasPicture: hasPicture,
                        page: held.page, otherFiles: held.otherFiles, sources: sources.excerpts
                    )
                },
                picture: circle?.picture,
                failure: "Changing the card failed"
            ) { try ConceptBranchWriting.change(in: $0, from: held.page) }
            try Task.checkCancellation()
            let revision = try await store.replaceConceptCardPage(card.id, with: changed.page, expectedRevision: held.revision)
            let said = changed.summary.isEmpty ? "" : ": \(changed.summary)"
            return (Outcome(
                id: id,
                message: "Changed \u{201C}\(card.title)\u{201D}\(said)",
                succeeded: true,
                undo: Undo(cardID: card.id, title: card.title, page: held.page, revision: revision)
            ), false)
        }
    }

    /// Puts a changed card's page back as it was, while the card still holds
    /// what the change wrote.
    func undo(_ outcome: Outcome, store: MobileSpaceStore) {
        guard let undo = outcome.undo else { return }
        dismiss(outcome.id)
        start("Putting \u{201C}\(undo.title)\u{201D} back", failure: "Could not put \u{201C}\(undo.title)\u{201D} back") { id in
            _ = try await store.replaceConceptCardPage(undo.cardID, with: undo.page, expectedRevision: undo.revision)
            return (Outcome(id: id, message: "Put \u{201C}\(undo.title)\u{201D} back as it was", succeeded: true), true)
        }
    }

    private func branch(id: String, card: ConceptReview.Card, ask: String, circle: ConceptCircle?, store: MobileSpaceStore) async throws -> (Outcome, fades: Bool) {
        let held = try await store.conceptCard(card.id)
        let query = ([ask, circle?.text ?? ""] + (circle?.parts.flatMap { [$0.question, $0.text] } ?? [])).joined(separator: " ")
        let sources = await Self.sources(held.sourceIDs, about: query)
        let drawn = try await Self.write(
            system: ConceptBranchWriting.systemPrompt,
            user: { hasPicture in
                ConceptBranchWriting.userMessage(
                    cardTitle: card.title, cardText: held.markdown, ask: ask, circle: circle,
                    hasPicture: hasPicture, sources: sources.excerpts
                )
            },
            picture: circle?.picture,
            failure: "Drawing the new card failed"
        ) { try ConceptBranchWriting.card(in: $0, fallbackTitle: ask) }
        try Task.checkCancellation()
        let description = ConceptBranchWriting.description(of: drawn, from: card.title, ask: ask)
        let manifest = ConceptBranchWriting.manifest(from: card.id, title: card.title, ask: ask, circle: circle)
        let saved = try await store.saveConceptCard(
            title: drawn.title,
            markdown: ConceptBranchWriting.textCopy(description: description, card: drawn, sourceTitles: sources.titles),
            siteFiles: [
                SiteFile(path: SiteFilePath.entryFile, data: Data(ConceptBranchWriting.page(for: drawn).utf8)),
                SiteFile(path: ConceptCardManifest.fileName, data: manifest.encoded()),
            ],
            sourceIDs: held.sourceIDs
        )
        return (Outcome(id: id, message: "Drew \u{201C}\(drawn.title)\u{201D}, a close-up of \u{201C}\(card.title)\u{201D}", succeeded: true, cardID: saved.id), true)
    }

    private func finish(_ outcome: Outcome, fades: Bool) {
        outcomes.append(outcome)
        guard fades else { return }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(12))
            self?.dismiss(outcome.id)
        }
    }

    /// A few passages of the first sources the card explains, the passages
    /// most about the request, and every source's title for the card's text.
    nonisolated static func sources(_ ids: [String], about query: String) async -> (excerpts: [ConceptBranchWriting.SourceExcerpt], titles: [String]) {
        let held = await MobileCloudSourceCatalog.shared.currentSources(ids: ids)
        var excerpts: [ConceptBranchWriting.SourceExcerpt] = []
        for source in held.prefix(ConceptBranchWriting.sourceLimit) {
            guard let text = try? await MobileCloudSourceTextStore.shared.loadSourceText(sourceID: source.id),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }
            excerpts.append(ConceptBranchWriting.SourceExcerpt(title: source.title, text: ConceptBranchWriting.excerpt(of: text, about: query)))
        }
        return (excerpts, held.map(\.title))
    }

    // MARK: The writing call

    private struct PictureRefused: Error {}

    /// Long enough for a card's whole answer: the timeout is the gap between
    /// bytes, and the router's keepalive comments fill a slow model's silence.
    private nonisolated static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 180
        return URLSession(configuration: configuration)
    }()

    /// A card written on the chat model and read by `read`: `user` is the
    /// message, told whether the card as the learner saw it goes along. A model
    /// that does not read pictures refuses it, and is asked again with the
    /// words alone.
    nonisolated static func write<Answer>(
        system: String,
        user: (_ hasPicture: Bool) -> String,
        picture first: Data?,
        failure: String,
        read: (String) throws -> Answer
    ) async throws -> Answer {
        guard ManagedAI.isSignedIn else { throw MobileConceptBranchError.notSignedIn }
        let route = try await MobileModelPreferenceStore.shared.resolve(.chat)
        var picture = first
        while true {
            do {
                let answer = try await streamedAnswer(route: route, system: system, user: user(picture != nil), picture: picture, failure: failure)
                return try read(answer)
            } catch is PictureRefused {
                picture = nil
            }
        }
    }

    private nonisolated static func streamedAnswer(route: ResolvedAITextRoute, system: String, user: String, picture: Data?, failure: String) async throws -> String {
        var request = try MobileOpenRouterChat.request(
            route: route,
            system: system,
            messages: [(role: "user", content: user)],
            maxTokens: ConceptBranchWriting.maxTokens,
            stream: true,
            imageJPEGData: picture
        )
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 180
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MobileConceptBranchError.badResponse("The AI provider did not return an HTTP response.")
        }
        guard (200...299).contains(http.statusCode) else {
            var body = ""
            for try await line in bytes.sseLines {
                body += line
                if body.count > 4_000 { break }
            }
            if picture != nil, ConceptBranchWriting.refusesPicture(status: http.statusCode, body: body) { throw PictureRefused() }
            // OpenRouter's data-policy refusals answer a switch in Settings; say so, as the Mac does.
            if AIDataPolicy.isTrainingPolicyRefusal(body) {
                throw MobileConceptBranchError.badResponse(
                    AIDataPolicy.trainingRefusalExplanation(providerMessage: AIProviderErrorText.fromResponseBody(Data(body.utf8)))
                )
            }
            if route.deniesDataCollection, AIDataPolicy.isDataPolicyRefusal(body) {
                throw MobileConceptBranchError.badResponse(
                    AIDataPolicy.refusalExplanation(providerMessage: AIProviderErrorText.fromResponseBody(Data(body.utf8)))
                )
            }
            throw MobileConceptBranchError.badResponse("\(failure) (\(http.statusCode)): \(body.isEmpty ? "No response body." : body)")
        }
        var answer = MobileOpenRouterChat.StreamedAnswer()
        var checkedModel = false
        for try await line in bytes.sseLines {
            try Task.checkCancellation()
            answer.consume(line: line)
            if !checkedModel, let served = answer.servedModel {
                var identity = AIUsageReport.empty
                identity.servedModel = served
                try MobileOpenRouterChat.requireSelectedModel(report: identity, route: route)
                checkedModel = true
            }
            if answer.isFinished { break }
        }
        if let providerError = answer.providerError {
            if picture != nil, ConceptBranchWriting.refusesPicture(status: 400, body: providerError) { throw PictureRefused() }
            throw MobileConceptBranchError.badResponse("\(failure): \(providerError)")
        }
        // A stream that closed without its end mark was cut off.
        guard answer.isFinished else { throw URLError(.networkConnectionLost) }
        return answer.text
    }
}

// MARK: - Circle

/// What the Circle sheet is for: a new card drawn from the open one, or the
/// open one changed in place.
enum MobileConceptCirclePurpose: String, Identifiable {
    case branch
    case change

    var id: String { rawValue }
}

/// Circle on the phone, as on the Mac: the card as a sheet to draw loops on
/// with a finger, and a line on what the new card should show. The arrow
/// starts the drawing in the background and closes the sheet; the screen
/// below shows it with its Cancel. Change is the same sheet, its line saying
/// what should change, the loops (if any) pointing at where.
struct MobileConceptCircleScreen: View {
    let card: ConceptReview.Card
    var purpose: MobileConceptCirclePurpose = .branch
    @Environment(\.dismiss) private var dismiss
    @Environment(MobileSpaceStore.self) private var spaceStore
    @State private var page: MobileAnimationSiteStore.Page?
    @State private var failure: String?
    @State private var circle: ConceptCircle?
    @State private var ask = ""
    @State private var clearGeneration = 0

    private var hasLoops: Bool { (circle?.loopCount ?? 0) > 0 }
    private var placeholder: String {
        switch purpose {
        case .branch: return hasLoops ? "What should the new card show?" : "Circle a part, or say what to draw"
        case .change: return hasLoops ? "What should change here?" : "Say what should change, or circle where"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Group {
                    if let page {
                        MobileAnimationPageWebView(
                            page: page,
                            onCircle: { circle = $0 },
                            circleClearGeneration: clearGeneration
                        )
                    } else if let failure {
                        ContentUnavailableView("Concept Unavailable", systemImage: "play.rectangle", description: Text(failure))
                    } else {
                        ProgressView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                MobileConceptComposer(
                    ask: $ask,
                    placeholder: placeholder,
                    submitLabel: purpose == .change ? "Change the card" : "Draw the new card",
                    identifierPrefix: "concept.circle",
                    onClear: hasLoops ? { clearGeneration += 1 } : nil,
                    onSubmit: submit
                ) {
                    Image(systemName: "lasso")
                        .font(.body.weight(.medium))
                        .foregroundStyle(hasLoops ? Color.warningText : Color.secondary)
                        .frame(width: MobileDesign.Metrics.minimumTouchTarget, height: MobileDesign.Metrics.minimumTouchTarget)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .navigationTitle(card.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .task(id: card.id) {
            do { page = try await MobileAnimationSiteStore.shared.page(forArtifactID: card.id, isAnimation: true) }
            catch { if !Task.isCancelled { failure = error.localizedDescription } }
        }
    }

    private func submit() {
        guard !ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        switch purpose {
        case .branch: MobileConceptBranchCoordinator.shared.draw(from: card, ask: ask, circle: circle, store: spaceStore)
        case .change: MobileConceptBranchCoordinator.shared.change(card, ask: ask, circle: circle, store: spaceStore)
        }
        dismiss()
    }
}

/// What the learner types or says about a card, at the foot of it, as the
/// chat's composer: on the open card itself (product owner, 2026-12-25: "Here i
/// want the ability to chat and talk to give feedback with voice") and on the
/// sheet to circle on. It does not take the keyboard by itself, so the whole
/// card stays clear. The mic is the chat composer's, on this device; what was
/// said lands in the field to read over, and the arrow sends it.
struct MobileConceptComposer<Leading: View>: View {
    @Binding var ask: String
    let placeholder: String
    let submitLabel: String
    /// Names the composer's parts for accessibility: `<prefix>.ask`, `.dictate`, `.send`.
    let identifierPrefix: String
    /// Takes the loops away; nil where there are none.
    var onClear: (() -> Void)? = nil
    let onSubmit: () -> Void
    @ViewBuilder let leading: Leading
    @StateObject private var dictation = MobileComposerDictation()
    @FocusState private var focused: Bool

    private var isListening: Bool { dictation.state == .listening }
    private var canSubmit: Bool {
        !(isListening ? dictation.partialText : ask).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    private var dictationProblem: String? {
        switch dictation.state {
        case .denied(let message), .failed(let message): return message
        case .idle, .requestingPermission, .listening: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let dictationProblem {
                Text(dictationProblem)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
            HStack(spacing: 0) {
                leading
                TextField(placeholder, text: shownText, axis: .vertical)
                    .lineLimit(1...4)
                    .focused($focused)
                    .disabled(isListening)
                    .submitLabel(.send)
                    .onSubmit(submit)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("\(identifierPrefix).ask")
                if let onClear {
                    Button("Clear", action: onClear)
                        .font(.subheadline)
                        .frame(minWidth: MobileDesign.Metrics.minimumTouchTarget, minHeight: MobileDesign.Metrics.minimumTouchTarget)
                        .accessibilityHint("Takes away the loops")
                        .accessibilityIdentifier("\(identifierPrefix).clear")
                }
                if dictation.isAvailable {
                    Button {
                        dictation.toggle(onFinalText: append)
                    } label: {
                        Image(systemName: isListening ? "stop.fill" : "mic")
                            .font(.body.weight(.medium))
                            .foregroundStyle(isListening ? Color.stopRed : Color.secondary)
                            .frame(width: MobileDesign.Metrics.minimumTouchTarget, height: MobileDesign.Metrics.minimumTouchTarget)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(isListening ? "Stop dictation" : "Say it")
                    .accessibilityIdentifier("\(identifierPrefix).dictate")
                }
                if canSubmit || !dictation.isAvailable {
                    Button(action: submit) {
                        MobileComposerDiscLabel(systemImage: "arrow.up")
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit)
                    .accessibilityLabel(submitLabel)
                    .accessibilityIdentifier("\(identifierPrefix).send")
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(.regularMaterial))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.primary.opacity(0.1)))
        }
        .task { await dictation.refreshAvailability() }
        // Typing instead puts away why the mic could not listen.
        .onChange(of: focused) { if focused, dictationProblem != nil { Task { await dictation.cancel() } } }
        .onDisappear { Task { await dictation.cancel() } }
    }

    /// The words as they are said, after anything already typed; no typing while the mic listens.
    private var shownText: Binding<String> {
        Binding(
            get: { isListening ? joined(dictation.partialText) : ask },
            set: { if !isListening { ask = $0 } }
        )
    }

    private func joined(_ spoken: String) -> String {
        let typed = ask.trimmingCharacters(in: .whitespacesAndNewlines)
        return typed.isEmpty ? spoken : spoken.isEmpty ? typed : "\(typed) \(spoken)"
    }

    private func append(_ spoken: String) {
        ask = joined(spoken)
    }

    /// The arrow while the mic listens ends the utterance first, so its last words go along.
    private func submit() {
        guard canSubmit else { return }
        focused = false
        guard isListening else {
            onSubmit()
            return
        }
        Task {
            await dictation.finish()
            onSubmit()
        }
    }
}

/// The composer on an open card: what should change, typed or said, changes the
/// card in place. The lasso offers the two sheets to circle on. Each card
/// keeps its own unsent words, so give it the card's identity.
struct MobileConceptChangeBar: View {
    let card: ConceptReview.Card
    /// Where the card stands among those being gone through, as "3 of 12".
    var place: String? = nil
    let circle: (MobileConceptCirclePurpose) -> Void
    @Environment(MobileSpaceStore.self) private var spaceStore
    @State private var ask = ""

    var body: some View {
        MobileConceptComposer(
            ask: $ask,
            placeholder: "What should change?",
            submitLabel: "Change the card",
            identifierPrefix: "concept.change",
            onSubmit: {
                MobileConceptBranchCoordinator.shared.change(card, ask: ask, circle: nil, store: spaceStore)
                ask = ""
            }
        ) {
            Menu {
                Section(place.map { "\(card.title) (\($0))" } ?? card.title) {
                    Button("Circle What to Change", systemImage: "pencil") { circle(.change) }
                    Button("New Card from a Part", systemImage: "plus.rectangle.on.rectangle") { circle(.branch) }
                }
            } label: {
                Image(systemName: "lasso")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: MobileDesign.Metrics.minimumTouchTarget, height: MobileDesign.Metrics.minimumTouchTarget)
                    .contentShape(Rectangle())
            }
            .tint(.secondary)
            .accessibilityLabel("Circle")
            .accessibilityIdentifier("concept.circle")
        }
        .frame(maxWidth: 640)
    }
}

/// The cards being drawn and how the last ones ended, at the foot of a screen
/// that shows cards: each drawing with its Cancel, each card drawn with Open.
/// Nothing is drawn while there is neither.
struct MobileConceptDrawingBanner: View {
    /// Opens a card drawn; nil where none can be opened from here.
    var open: ((String) -> Void)? = nil
    /// Its margin at the sides: none where the screen already has one.
    var inset: CGFloat = 12
    @Environment(MobileSpaceStore.self) private var spaceStore
    private let coordinator = MobileConceptBranchCoordinator.shared

    var body: some View {
        if !coordinator.drawings.isEmpty || !coordinator.outcomes.isEmpty {
            VStack(spacing: 6) {
                ForEach(coordinator.drawings) { drawing in
                    row {
                        ProgressView()
                            .controlSize(.small)
                        Text(drawing.label)
                            .lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button("Cancel") { coordinator.cancel(drawing.id) }
                            .accessibilityIdentifier("concept.drawing.cancel")
                    }
                }
                ForEach(coordinator.outcomes) { outcome in
                    row {
                        Image(systemName: outcome.succeeded ? "checkmark.circle" : "exclamationmark.circle")
                            .foregroundStyle(outcome.succeeded ? Color.warningText : Color.secondary)
                            .accessibilityHidden(true)
                        Text(outcome.message)
                            .lineLimit(3)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if let cardID = outcome.cardID, let open {
                            Button("Open") {
                                coordinator.dismiss(outcome.id)
                                open(cardID)
                            }
                            .accessibilityIdentifier("concept.drawing.open")
                        }
                        if outcome.undo != nil {
                            Button("Undo") { coordinator.undo(outcome, store: spaceStore) }
                                .accessibilityHint("Puts the card back as it was")
                                .accessibilityIdentifier("concept.drawing.undo")
                        }
                        Button {
                            coordinator.dismiss(outcome.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .minimumTouchTarget(drawnAt: 12)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss")
                    }
                }
            }
            .padding(.horizontal, inset)
            .padding(.bottom, 6)
            .animation(.default, value: coordinator.drawings)
            .animation(.default, value: coordinator.outcomes)
        }
    }

    private func row<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        HStack(spacing: 10) {
            content()
        }
        .font(.subheadline)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
    }
}

// MARK: - New Card

/// New Card: what the card should show, typed or dictated, and the source it
/// is about when there is one (the source being read, or the one Concepts is
/// narrowed to), which the learner can take away. Draw starts the drawing in
/// the background and closes the sheet; Concepts lists it with its Cancel and,
/// once drawn, Open.
struct MobileConceptNewCardSheet: View {
    struct Source: Equatable {
        let id: String
        let title: String
    }

    var source: Source?
    @Environment(\.dismiss) private var dismiss
    @Environment(MobileSpaceStore.self) private var spaceStore
    @State private var ask = ""
    @State private var keepsSource = true
    @FocusState private var focused: Bool

    private var canDraw: Bool { !ask.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What should the card show?", text: $ask, axis: .vertical)
                        .lineLimit(3...8)
                        .focused($focused)
                        .accessibilityIdentifier("concept.new.ask")
                } footer: {
                    Text("Drawn on your chat model while you carry on, then filed under Concepts.")
                }
                if let source, keepsSource {
                    Section("About") {
                        HStack {
                            Text(source.title)
                                .lineLimit(2)
                            Spacer(minLength: 8)
                            Button {
                                keepsSource = false
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.tertiary)
                                    .minimumTouchTarget(drawnAt: 20)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Not about this source")
                        }
                    }
                }
            }
            .navigationTitle("New Concept Card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Draw") {
                        let ids = keepsSource ? source.map { [$0.id] } ?? [] : []
                        MobileConceptBranchCoordinator.shared.create(ask: ask, sourceIDs: ids, store: spaceStore)
                        dismiss()
                    }
                    .disabled(!canDraw)
                    .accessibilityIdentifier("concept.new.draw")
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium, .large])
    }
}
