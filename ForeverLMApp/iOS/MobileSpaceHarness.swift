#if DEBUG
import CloudKit
import OSLog
import SwiftUI

// `-foreverlm-uitest-space`: the Space's real screens over a library made on the spot, with no account
// and no iCloud, for a Simulator screenshot of the Space and for the Space's UI tests. The library is
// the real thing in miniature: a replica in memory with the personal library's zones and root, written
// through the phone's own generation-2 writer (`MobileRecordWriter`) and read by the real store, as the
// unit tests' fixtures make theirs. Only the server is stood in for: a transport that keeps each
// uploaded satellite in memory and answers every save, so a page's body uploads before its record names
// it exactly as it would. Nothing leaves the process.
//
// - `-foreverlm-uitest-space-page <name>` opens straight into a sample page: `krebs`, `membranes`,
//   `channels`, `reading`, `daily`, `site`, `google`, `team`, `trash`, or `concept`, a concept card.
// - `-foreverlm-uitest-space-place <key>` opens a place: `all`, `pages`, `sites`, `drive`, `trash`, or
//   `lab`, the sample space.
// - `-foreverlm-uitest-space-board <list id>` shows the Board (with `-foreverlm-uitest-space-place board`)
//   under one of its standing lists, such as `bl_conferences` or `bl_professors`.
// - `-foreverlm-uitest-space-web <what>` adds two sets of concept cards, one with sets opening under its
//   cards, and shows `list` (Concepts), `card` (the top set's first card), `middle` (a set under it),
//   `deeper` (five sets down) or `map` (the whole web).
// - `-foreverlm-uitest-space-story <card>` adds a story made of cards (`ConceptStorySample`) and opens it at
//   the card named, such as `chapter-1`, `voltage` or `quench`; with `-foreverlm-uitest-space-web story`
//   it opens in One by One. With `-foreverlm-uitest-space-explain` that card is being explained.
// - `-foreverlm-uitest-space-deck <what>` adds a deck of slides: `list` opens where the place argument says
//   (`slides`, or `deck:deck-harness` for the deck), `slide` opens its second slide.
// - `-foreverlm-uitest-space-sheet move-to-page` opens Move to Page… for the open page.
enum MobileSpaceHarness {
    static let launchArgument = "-foreverlm-uitest-space"
    static let pageArgument = "-foreverlm-uitest-space-page"
    static let placeArgument = "-foreverlm-uitest-space-place"
    static let sheetArgument = "-foreverlm-uitest-space-sheet"
    static let webArgument = "-foreverlm-uitest-space-web"
    static let storyArgument = "-foreverlm-uitest-space-story"
    static let explainArgument = "-foreverlm-uitest-space-explain"
    static let deckArgument = "-foreverlm-uitest-space-deck"
    static let boardArgument = "-foreverlm-uitest-space-board"

    /// The scope the launch line opens the Board under.
    static var boardLens: NotebookTaskBoard.Lens? {
        guard isEnabled, let list = value(of: boardArgument) else { return nil }
        return NotebookTaskBoard.Lens.allCases.first { $0.standingList?.rawValue == list }
    }

    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains(launchArgument)
    }

    /// The value after `argument` on the launch line.
    static func value(of argument: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: argument), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }

    /// The sample pages by the names the launch line uses.
    static let pageIDs: [String: String] = [
        "krebs": "harness-krebs",
        "membranes": "harness-membranes",
        "channels": "harness-channels",
        "reading": "harness-reading",
        "site": "harness-site",
        "google": "harness-google",
        "team": "harness-team",
        "trash": "harness-uncoupling",
    ]
}

/// The harness on screen: the Space as the phone or the split view draws it, once its library is made.
struct MobileSpaceHarnessView: View {
    private static let logger = Logger(subsystem: "com.foreverlm.mobile", category: "SpaceHarness")

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var library: MobileSpaceHarnessLibrary?
    @State private var failure: String?
    @State private var path: [MobileShellRoute] = []

    private static let notebookTitles = ["harness-notebook": "Mitochondria"]

    var body: some View {
        Group {
            if let library {
                shown(library)
                    .environment(library.store)
                    .environment(library.recents)
                    .environment(\.spaceNotebookTitles, Self.notebookTitles)
            } else if let failure {
                ContentUnavailableView("The sample library could not be made", systemImage: "exclamationmark.triangle",
                                       description: Text(failure))
            } else {
                ProgressView()
            }
        }
        .task {
            do {
                let made = try await MobileSpaceHarnessLibrary.make()
                if [MobileSpaceHarness.webArgument, MobileSpaceHarness.storyArgument, MobileSpaceHarness.deckArgument].contains(where: { MobileSpaceHarness.value(of: $0) != nil }) {
                    // A card's page is read through the shared satellites, so they read this library.
                    MobileAppHarness.backend = MobileAppHarness.Backend(projection: made.projection, writer: made.writer,
                                                                       satellites: made.satellites)
                }
                path = initialPath(made)
                library = made
            } catch {
                Self.logger.error("space harness: \(String(describing: error), privacy: .public)")
                failure = error.localizedDescription
            }
        }
        .accessibilityIdentifier("space.harness")
    }

    /// The Space, or one screen of the sample web of concept cards.
    @ViewBuilder
    private func shown(_ library: MobileSpaceHarnessLibrary) -> some View {
        let sets = library.store.conceptSets
        let web = MobileSpaceListing.conceptWeb(in: library.store.pages, sets: sets)
        switch MobileSpaceHarness.value(of: MobileSpaceHarness.webArgument) {
        case "card":
            MobileConceptReviewView(review: review(of: MobileSpaceHarnessLibrary.webTop, in: library.store))
        case "middle":
            MobileConceptReviewView(review: review(of: MobileSpaceHarnessLibrary.webMiddle, in: library.store))
        case "deeper":
            MobileConceptReviewView(review: review(of: MobileSpaceHarnessLibrary.webDeepest, in: library.store))
        case "story":
            if let id = library.storyID {
                MobileConceptReviewView(review: ConceptReview(cards: [ConceptReview.Card(id: id, title: ConceptStorySample.story.title),
                                                                      ConceptReview.Card(id: library.conceptID, title: "")], mode: .look))
            }
        case "map":
            if let root = sets.first(where: { $0.id == MobileSpaceHarnessLibrary.webTop }) {
                MobileConceptWebMap(web: web, root: root, openCard: web.set(MobileSpaceHarnessLibrary.webMiddle)?.cardIDs.first) { _ in }
            }
        default:
            if MobileSpaceHarness.value(of: MobileSpaceHarness.deckArgument) == "slide",
               let deck = library.store.decks.deck(MobileSpaceHarnessLibrary.deckID) {
                MobileDeckPlayer(showing: MobileDeckShowing(
                    slides: MobileSpaceListing.slides(of: deck, held: library.store.slides).map(\.slide), index: 1,
                    talks: library.store.slides.values.reduce(into: [:]) { $0[$1.id] = library.store.slideTalks.url(of: deck.id) },
                    notes: library.store.slides.values.reduce(into: [:]) { $0[$1.id] = library.store.slideNotes.text(of: $1.id) }
                )) { _ in }
            } else {
                space
            }
        }
    }

    private func review(of setID: String, in store: MobileSpaceStore) -> ConceptReview {
        let titles = Dictionary(uniqueKeysWithValues: store.pages.map { ($0.id, $0.title) })
        let set = store.conceptSets.first { $0.id == setID }
        return ConceptReview(cards: (set?.cardIDs ?? []).map { ConceptReview.Card(id: $0, title: titles[$0] ?? "") },
                             mode: .look, heading: set?.name)
    }

    @ViewBuilder
    private var space: some View {
        if MobileSpaceLayout.usesSplitView(isRegularWidth: horizontalSizeClass == .regular,
                                           isRegularHeight: verticalSizeClass == .regular) {
            MobileSpaceSplitView(request: MobileSpaceCoverRequest(place: initialPlace ?? .all, pageID: initialPageID))
                .modifier(MobileSpaceHarnessSheet(pageID: initialPageID))
        } else {
            NavigationStack(path: $path) {
                MobileSpaceScreen(place: nil)
                    .navigationDestination(for: MobileShellRoute.self) { route in
                        switch route {
                        case .space(let place):
                            MobileSpaceScreen(place: place)
                        case .page(let pageID), .doc(let pageID, _):
                            MobileSpaceItemScreen(pageID: pageID)
                                .modifier(MobileSpaceHarnessSheet(pageID: pageID == initialPageID ? pageID : nil))
                        default:
                            Text("Not in the harness")
                        }
                    }
            }
            .environment(\.spaceNavigation, .stack($path))
            .environment(\.openURL, OpenURLAction { url in
                guard let link = MobileDeepLink.parse(url) else { return .systemAction }
                if case .doc = link {
                    path = MobileShellRoute.following(link, from: path, fromInsideApp: true)
                } else {
                    Self.logger.notice("follow \(url.absoluteString, privacy: .public)")
                }
                return .handled
            })
        }
    }

    private var initialPlace: MobileSpacePlace? {
        if MobileSpaceHarness.value(of: MobileSpaceHarness.webArgument) != nil { return .animations }
        guard let key = MobileSpaceHarness.value(of: MobileSpaceHarness.placeArgument) else { return nil }
        if key == "lab", let lab = library?.labSpaceID { return .space(lab) }
        return MobileSpacePlace(key: key)
    }

    private var initialPageID: String? {
        guard let name = MobileSpaceHarness.value(of: MobileSpaceHarness.pageArgument) else { return nil }
        if name == "daily" { return DailyNote.id(for: Date()) }
        if name == "concept" { return library?.conceptID }
        if name == "story" { return library?.storyID }
        return MobileSpaceHarness.pageIDs[name] ?? name
    }

    /// The stack a launch line asks for on a phone: the sidebar, then the place, then the page.
    private func initialPath(_ made: MobileSpaceHarnessLibrary) -> [MobileShellRoute] {
        var routes: [MobileShellRoute] = []
        if let key = MobileSpaceHarness.value(of: MobileSpaceHarness.placeArgument) {
            routes.append(.space(key == "lab" ? .space(made.labSpaceID) : MobileSpacePlace(key: key)))
        } else if MobileSpaceHarness.value(of: MobileSpaceHarness.webArgument) != nil {
            routes.append(.space(.animations))
        }
        if MobileSpaceHarness.value(of: MobileSpaceHarness.pageArgument) == "concept" {
            routes.append(.page(made.conceptID))
        } else if MobileSpaceHarness.value(of: MobileSpaceHarness.pageArgument) == "story", let story = made.storyID {
            routes.append(.page(story))
        } else if let pageID = initialPageID {
            routes.append(.page(pageID))
        }
        return routes
    }
}

/// `-foreverlm-uitest-space-sheet move-to-page`: Move to Page… over the page the launch line opened.
private struct MobileSpaceHarnessSheet: ViewModifier {
    let pageID: String?

    @Environment(MobileSpaceStore.self) private var store
    @State private var shown: MobileSpacePage?

    func body(content: Content) -> some View {
        content
            .sheet(item: $shown) { page in
                MobileSpaceParentPicker(page: page) { _ in }
                    .environment(store)
            }
            .task {
                guard MobileSpaceHarness.value(of: MobileSpaceHarness.sheetArgument) == "move-to-page", let pageID else { return }
                try? await Task.sleep(for: .milliseconds(600))
                shown = store.pages.first { $0.id == pageID }
            }
    }
}

// MARK: - The sample library

/// A library in memory, made through the phone's writer: a space, a page with two levels of subpages,
/// a pinned page, today's daily note, a site and a linked Google Doc, a team's page whose text has not
/// arrived, and a page in Trash.
@MainActor
final class MobileSpaceHarnessLibrary {
    let store: MobileSpaceStore
    let recents: MobileSpaceRecents
    let labSpaceID: String
    /// A concept card drawn on the phone, for `-foreverlm-uitest-space-page concept`.
    let conceptID: String
    let storyID: String?
    /// What the library was made on, for the whole-app preview (`MobileAppHarness`), which adds
    /// sources, notebooks and cards through the same writer and reads them from the same replica.
    let writer: MobileRecordWriter
    let satellites: MobileSatellites
    let projection: MobileProjection

    private init(store: MobileSpaceStore, recents: MobileSpaceRecents, labSpaceID: String, conceptID: String, storyID: String?,
                 writer: MobileRecordWriter, satellites: MobileSatellites, projection: MobileProjection) {
        self.store = store
        self.recents = recents
        self.labSpaceID = labSpaceID
        self.conceptID = conceptID
        self.storyID = storyID
        self.writer = writer
        self.satellites = satellites
        self.projection = projection
    }

    /// Eight base32 characters, as every stamp's device id is.
    private static let deviceID = "harnessb"
    private static let librarySalt = Data(repeating: 3, count: 32)
    private static let teamSalt = Data(repeating: 7, count: 32)
    private static let teamZoneKey = "private/Space-acme"

    static func make() async throws -> MobileSpaceHarnessLibrary {
        let replica = try MobileReplica(path: ":memory:")
        let root = try rootRecord(["kind": .string("personal")], salt: librarySalt, in: PrivateSyncZones.library)
        let teamRoot = try rootRecord(["kind": .string("team"), "name": .string("Acme Lab"),
                                       "owner": SyncPerson(user: "harness", name: "Harness").value],
                                      salt: teamSalt, in: CloudZoneID("Space-acme"))
        try await replica.perform { state in
            for zone in PrivateSyncZones.all {
                try state.replica.upsertZone(ReplicaZone(zoneKey: PrivateSyncZones.key(zone), database: .private, zoneName: zone.zoneName,
                                                         kind: PrivateSyncZones.kind(zone), saltID: RecordNaming.saltID(librarySalt)))
            }
            try state.replica.upsertRecord(ReplicaRecord(root, zoneKey: PrivateSyncZones.libraryKey, wireID: SyncSchema.rootRecordName, seenPass: nil))
            try state.replica.upsertZone(ReplicaZone(zoneKey: teamZoneKey, database: .private, zoneName: "Space-acme", kind: "space",
                                                     role: "owner", permission: "readWrite", saltID: RecordNaming.saltID(teamSalt)))
            try state.replica.upsertRecord(ReplicaRecord(teamRoot, zoneKey: teamZoneKey, wireID: SyncSchema.rootRecordName, seenPass: nil))
            try state.replica.recordServerTime(Date(), sentAt: Date(), deviceID: deviceID)
            try state.replica.setEngineState(ReplicaStore.EngineScope.account, Data("harness".utf8))
        }

        var pacing = SyncPacerState.Configuration()
        pacing.capacity = 1_000_000
        pacing.refillPerSecond = 1_000_000
        let pacer = SyncPacer(configuration: pacing)
        let blobs = BlobStore(transport: MobileSpaceHarnessTransport(), store: replica, deviceID: deviceID, pacer: { _ in pacer })
        let clock = MobileSpaceHarnessClock()
        let writer = MobileRecordWriter(replica: replica, deviceID: deviceID, blobs: blobs, clock: { clock.now })
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ForeverLMSpaceHarness-\(UUID().uuidString)", isDirectory: true)
        let projection = MobileProjection(replica: replica)
        let satellites = MobileSatellites(projection: projection, blobs: blobs, disk: MobileSatelliteDisk(
            cacheRoot: folder.appendingPathComponent("cache", isDirectory: true),
            durableRoot: folder.appendingPathComponent("durable", isDirectory: true)
        ))
        let backend = MobileSpaceStore.Backend(writer: writer, satellites: satellites)
        let recents = MobileSpaceRecents(defaults: nil)
        let store = MobileSpaceStore(connect: { backend }, recents: recents)
        await store.refresh()

        // Made oldest first, each on its own day, so the lists read as a library that grew.
        let day: TimeInterval = 86_400
        clock.now = Date().addingTimeInterval(-40 * day)
        let lab = try await store.createSpace(named: "🧪 Lab")
        let krebs = try await store.createPage(title: "Krebs cycle", markdown: Samples.krebs, spaceID: lab, parentID: nil, id: "harness-krebs")
        if MobileSpaceHarness.isEnabled {
            _ = try await store.writeBoard { writer in
                try writer.saveBoardCard(NotebookTaskRecord(notebookID: NotebookTaskBoard.notebookID, title: "Map the energy cycle",
                    notes: "Review [Krebs cycle](foreverlm://doc/harness-krebs) and note the two regulated steps."), editing: nil)
                try writer.saveBoardCard(NotebookTaskRecord(notebookID: NotebookTaskBoard.notebookID, title: "Compare membrane models",
                    status: .doing), editing: nil)
                try writer.saveBoardCard(NotebookTaskRecord(notebookID: NotebookTaskBoard.notebookID, title: "Find a reference",
                    status: .done), editing: nil)
                try writer.changeBoardList(.ensure(.conferences))
                try writer.changeBoardList(.ensure(.professors))
                try writer.saveBoardCard(NotebookTaskRecord(notebookID: NotebookTaskBoard.notebookID, title: "Example Metabolism Meeting",
                    notes: "Location: Springfield, Exampleland\nThree days on energy in cells. [Program](https://example.org/meeting)",
                    dueAt: Date().addingTimeInterval(60 * 86_400), listID: NotebookTaskBoard.conferencesListID), editing: nil)
                try writer.saveBoardCard(NotebookTaskRecord(notebookID: NotebookTaskBoard.notebookID, title: "Zara Holt",
                    notes: "Location: Example University, Springfield\nCompanies: [Acme Lab](https://example.org), scientific cofounder\nPatents: [Imaging of cell metabolism](https://example.org/patent)\nLicensing: ask the university's technology transfer office.",
                    listID: NotebookTaskBoard.professorsListID), editing: nil)
            }
        }

        clock.now = Date().addingTimeInterval(-21 * day)
        let membranes = try await store.createPage(title: "Membranes", markdown: Samples.membranes, spaceID: nil, parentID: krebs.id,
                                                   id: "harness-membranes")
        clock.now = Date().addingTimeInterval(-12 * day)
        _ = try await store.createPage(title: "Ion channels", markdown: Samples.channels, spaceID: nil, parentID: membranes.id,
                                       id: "harness-channels")
        clock.now = Date().addingTimeInterval(-9 * day)
        try await writer.transaction { write in
            try write.write(linkedPage("harness-site", kind: "site", title: "Bench lab site", url: "foreverlm-site://harness-site/"),
                            in: PrivateSyncZones.libraryKey)
            try write.write(linkedPage("harness-google", kind: "linkedDoc", title: "Lab protocol",
                                       url: "https://docs.google.com/document/d/1harness/edit"), in: PrivateSyncZones.libraryKey)
            var team = RecordPatch(.artifact, id: "harness-team")
            team.changes["kind"] = .value(.string("doc"))
            team.changes["title"] = .value(.string("Weekly sync notes"))
            team.changes["status"] = .value(.string("active"))
            team.changes["isDraft"] = .value(.bool(false))
            team.changes["createdAt"] = .value(SyncJSON(write.milliseconds))
            try write.write(team, in: teamZoneKey)
        }
        clock.now = Date().addingTimeInterval(-5 * day)
        let uncoupling = try await store.createPage(title: "Uncoupling proteins", markdown: Samples.uncoupling, spaceID: nil, parentID: nil,
                                                    id: "harness-uncoupling")
        clock.now = Date().addingTimeInterval(-2 * day)
        let reading = try await store.createPage(title: "Reading list", markdown: Samples.reading, spaceID: nil, parentID: nil,
                                                 id: "harness-reading")
        clock.now = Date().addingTimeInterval(-4 * 3600)
        var storyID: String?
        let drawn = ConceptBranchWriting.Card(title: "Protons turn the rotor", idea: "", quizIntro: "What turns ATP synthase?",
                                              svg: Samples.conceptPicture)
        let concept = try await store.saveConceptCard(
            title: drawn.title,
            markdown: "The proton gradient pushes protons back through ATP synthase, and their flow turns its rotor.",
            siteFiles: [SiteFile(path: SiteFilePath.entryFile, data: Data(ConceptBranchWriting.page(for: drawn).utf8))],
            sourceIDs: []
        )
        if let card = MobileSpaceHarness.value(of: MobileSpaceHarness.storyArgument) {
            let story = try await store.saveConceptCard(
                title: ConceptStorySample.story.title, markdown: "How a flow of protons becomes ATP, in three chapters.",
                siteFiles: ConceptStorySample.files.map { SiteFile(path: $0.path, data: Data($0.text.utf8)) }, sourceIDs: []
            )
            storyID = story.id
            ConceptStoryPlace(card: card, seen: ["chapter-1", "gradient"]).keep(for: story.id)
        }
        if MobileSpaceHarness.value(of: MobileSpaceHarness.webArgument) != nil {
            try await makeWeb(in: store, startingWith: concept.id)
        }
        if MobileSpaceHarness.value(of: MobileSpaceHarness.deckArgument) != nil {
            try await makeDeck(in: store)
        }
        clock.now = Date().addingTimeInterval(-3 * 3600)
        let today = try await store.ensureDailyNote(dayKey: DailyNote.dayKey(for: Date()))
        try await store.saveBody(Samples.daily, of: today.id, expectedRevision: today.bodyRevision)
        clock.now = Date()

        try await store.moveToTrash(uncoupling.id)
        try await store.setPinned(reading.id, true)
        try await store.setPinned(krebs.id, true)
        recents.note(membranes.id, at: Date().addingTimeInterval(-600))
        recents.note(today.id, at: Date().addingTimeInterval(-300))
        recents.note(krebs.id)
        MobileSpaceExpansion.expand(krebs.id)
        await store.refresh()
        return MobileSpaceHarnessLibrary(store: store, recents: recents, labSpaceID: lab, conceptID: concept.id, storyID: storyID,
                                         writer: writer, satellites: satellites, projection: projection)
    }

    static let webTop = "set-harness-top"
    static let webMiddle = "set-harness-force"
    static let webDeepest = "set-harness-dyes"

    /// A top set of eight cards with two sets under its first card and more under those, five rows
    /// deep, a set beside it, and a card in no set. `first` is the top set's first card.
    private static func makeWeb(in store: MobileSpaceStore, startingWith first: String) async throws {
        let backgrounds = ["#FBF8F2", "#DBEAFE", "#DCFCE7", "#FEE2E2", "#1E3A8A", "#134E4A"]
        var made = 0
        func cards(_ titles: String...) async throws -> [String] {
            var ids: [String] = []
            for title in titles {
                let svg = Samples.conceptPicture.replacingOccurrences(of: "#FBF8F2", with: backgrounds[made % backgrounds.count])
                made += 1
                let drawn = ConceptBranchWriting.Card(title: title, idea: "", quizIntro: title, svg: svg)
                ids.append(try await store.saveConceptCard(
                    title: title, markdown: title + ".",
                    siteFiles: [SiteFile(path: SiteFilePath.entryFile, data: Data(ConceptBranchWriting.page(for: drawn).utf8))],
                    sourceIDs: []
                ).id)
            }
            return ids
        }
        let top = [first] + (try await cards("Each turn makes three ATP", "ATP leaves in exchange for ADP", "Electrons pass down the chain",
                                             "Oxygen takes the electrons", "The membrane holds the charge", "Uncouplers let protons back",
                                             "How much ATP a cell makes"))
        let force = try await cards("Voltage and pH add up to one force", "The chain pumps protons out", "Complex I pumps four",
                                    "Complex III pumps four", "Complex IV pumps two")
        let voltage = try await cards("What a membrane voltage is", "How the voltage is measured", "How large the voltage is")
        let measured = try await cards("Dyes that follow the voltage", "Electrodes for one mitochondrion")
        let sets = [
            ConceptSet(id: webTop, name: "How mitochondria make ATP", cardIDs: top, position: 1),
            ConceptSet(id: webMiddle, name: "What pushes the protons", cardIDs: force, position: 2, opensFrom: [first]),
            ConceptSet(id: "set-harness-ring", name: "How the ring turns",
                       cardIDs: try await cards("Eight subunits, eight protons", "The shaft inside the ring"), position: 3, opensFrom: [first]),
            ConceptSet(id: "set-harness-voltage", name: "Where the voltage comes from", cardIDs: voltage, position: 4, opensFrom: [force[0]]),
            ConceptSet(id: "set-harness-measured", name: "Measuring the voltage", cardIDs: measured, position: 5, opensFrom: [voltage[0]]),
            ConceptSet(id: webDeepest, name: "Dyes and their limits", cardIDs: try await cards("How a dye collects inside", "When a dye misleads"),
                       position: 6, opensFrom: [measured[0]]),
            ConceptSet(id: "set-harness-heat", name: "How brown fat makes heat",
                       cardIDs: try await cards("A leak turns the force into heat"), position: 7),
        ]
        _ = try await cards("Cristae give the membrane room")
        _ = try await store.writeBoard { writer in
            for set in sets {
                try writer.writePreference(Prefs.Families.conceptSet.prefix + set.id, ConceptSets.storedValue(set))
            }
        }
    }

    static let deckID = "deck-harness"

    /// A deck of five slides, two of them under the first. One stands lower on a page with a margin
    /// and a heading, as a slide taken out of a site does: the heading must not show.
    private static func makeDeck(in store: MobileSpaceStore) async throws {
        let titles = ["How mitochondria make ATP", "The chain pumps protons out", "Protons turn the rotor", "Where the heat goes", "What a cell spends it on"]
        var entries: [LibraryDeck.Entry] = []
        for (index, title) in titles.enumerated() {
            let page = index == 1 ? """
            <!DOCTYPE html><html><body style="margin:0;padding:24px"><h1>Not part of the slide</h1>
            <figure id="slide" data-canvas="\(title)" style="margin:0;aspect-ratio:16/9">\(Samples.conceptPicture)</figure></body></html>
            """ : """
            <!DOCTYPE html><html><head><meta name="viewport" content="width=device-width, initial-scale=1"></head><body style="margin:0">
            <section id="slide" data-canvas="\(title)" style="box-sizing:border-box;width:100%;aspect-ratio:16/9;padding:72px;background:#1E3A8A;color:#fff;font:600 64px -apple-system">\(title)</section></body></html>
            """
            let slide = try await store.saveConceptCard(
                title: title, markdown: title + ".",
                siteFiles: [SiteFile(path: SiteFilePath.entryFile, data: Data(page.utf8))], sourceIDs: []
            )
            entries.append(LibraryDeck.Entry(slide.id, level: index == 1 || index == 2 ? 1 : 0))
        }
        let made = entries
        let now = Date()
        _ = try await store.writeSpaceItems { write in
            for entry in made {
                var slide = RecordPatch(.artifact, id: entry.slideID)
                slide.changes["kind"] = .value(.string("slide"))
                try write.write(slide, in: PrivateSyncZones.libraryKey)
            }
            let deck = LibraryDeck(id: deckID, name: "Power in the cell", createdAt: now, updatedAt: now, entries: made)
            try write.writePageRow(LibraryDecks.key(deckID: deck.id), LibraryDecks.rowValue(deck))
            try write.writePageRow(LibraryDecks.key(deckID: SlideTalks.rowID(deck.id)), "https://www.youtube.com/watch?v=abcdefghijk")
            for entry in made.prefix(2) {
                try write.writePageRow(LibraryDecks.key(deckID: SlideNotes.rowID(entry.slideID)), "Start with the question.\n\nThen point at the picture, and wait.")
            }
        }
    }

    /// A linked page another device made: a site or a Google Doc, with no text copy.
    private static func linkedPage(_ id: String, kind: String, title: String, url: String) -> RecordPatch {
        var patch = RecordPatch(.artifact, id: id)
        patch.changes["kind"] = .value(.string(kind))
        patch.changes["title"] = .value(.string(title))
        patch.changes["linkedURL"] = .value(.string(url))
        patch.changes["status"] = .value(.string("active"))
        patch.changes["isDraft"] = .value(.bool(false))
        return patch
    }

    /// A zone's root as `SpaceService` and the seed make one (§2.4): its salt and its kind.
    private static func rootRecord(_ fields: [String: SyncJSON], salt: Data, in zone: CloudZoneID) throws -> CloudRecord {
        var all = fields
        let milliseconds = SyncTime.milliseconds(Date())
        all["salt"] = .string(salt.base64EncodedString())
        all["saltID"] = .string(RecordNaming.saltID(salt))
        all["createdAt"] = SyncJSON(milliseconds)
        all["editedAt"] = SyncJSON(milliseconds)
        all["minClientRevision"] = SyncJSON(1)
        var envelope = SyncEnvelope.new(.zoneRoot, id: SyncSchema.rootRecordName, saltID: RecordNaming.saltID(salt))
        var patch = RecordPatch(.zoneRoot, id: SyncSchema.rootRecordName)
        for (field, value) in all { patch.changes[field] = .value(value) }
        var counter = 0
        try envelope.apply(patch) { _, policy, _ in
            counter += 1
            return SyncStamp(policy: policy, milliseconds: milliseconds, counter: counter, deviceID: deviceID)
        }
        return CloudRecord(id: CloudRecordID(SyncSchema.rootRecordName, in: zone), recordType: SyncRecordType.zoneRoot.rawValue,
                           encryptedFields: [CloudRecord.payloadKey: .bytes(try envelope.storedPayload())])
    }

    private enum Samples {
        static let conceptPicture = """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1600 900" font-family="system-ui, -apple-system, sans-serif">
        <rect width="1600" height="900" fill="#FBF8F2"/>
        <rect x="200" y="380" width="1200" height="140" rx="20" fill="#A8A29E"/>
        <g id="protons" data-recall="Which way do the protons flow?"><circle cx="500" cy="250" r="26" fill="#F59E0B"/>
        <circle cx="580" cy="210" r="26" fill="#F59E0B"/><path d="M800 230 L800 640" stroke="#F59E0B" stroke-width="14"/>
        <text x="460" y="160" font-size="36" fill="#1F2937">protons</text></g>
        <g id="rotor" data-recall="What turns as they pass?"><circle cx="800" cy="720" r="110" fill="#0F9D8A"/>
        <text x="950" y="730" font-size="36" fill="#1F2937">rotor</text></g>
        </svg>
        """
        static let krebs = """
        The citric acid cycle turns acetyl-CoA into CO₂ and hands its electrons to NADH and FADH₂.

        ## The steps

        1. Citrate synthase joins acetyl-CoA to oxaloacetate.
        2. Aconitase turns citrate into isocitrate.
        3. Two decarboxylations give off CO₂ and make NADH.

        ## Where it goes next

        The electrons go to the [membranes](foreverlm://doc/harness-membranes), where the chain pumps protons.
        """

        static let membranes = """
        The inner membrane holds the electron transport chain. Its folds, the cristae, give it room.

        - Complex I and IV pump protons across it.
        - ATP synthase lets them back and makes ATP.
        """

        static let channels = """
        Ion channels let ions cross a membrane down their gradient, opened by voltage, a ligand or a stretch.
        """

        static let uncoupling = """
        UCP1 lets protons back in without making ATP: the gradient becomes heat.
        """

        static let reading = """
        - Mitchell, 1961: chemiosmotic coupling
        - Boyer: the binding change mechanism
        - Walker: the structure of F1
        """

        static let daily = """
        Read the Mitchell paper again. Questions:

        - Why does the gradient not leak?
        - What sets the P/O ratio?
        """
    }
}

/// The writer's clock, set back while the sample pages are made.
private final class MobileSpaceHarnessClock: @unchecked Sendable {
    private let lock = AppLock()
    private var value = Date()

    var now: Date {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}

/// The server, stood in for: every save is acknowledged and kept, so a satellite uploaded here is
/// there when it is looked up again; nothing is fetched by a change feed.
private final class MobileSpaceHarnessTransport: CloudTransport, @unchecked Sendable {
    private let lock = AppLock()
    private var records: [String: CloudRecord] = [:]

    let containerIdentifier = "iCloud.com.foreverlm.harness"

    func accountStatus() async throws -> CKAccountStatus { .available }

    func userRecordName() async throws -> String { "_harness" }

    func allZones(in database: CloudDatabaseScope) async throws -> [CloudZoneID] { [] }

    func modifyZones(saving: [CloudZoneID], deleting: [CloudZoneID], in database: CloudDatabaseScope) async throws -> CloudZoneModifyResults {
        CloudZoneModifyResults(saved: Dictionary(uniqueKeysWithValues: saving.map { ($0, .success(())) }),
                               deleted: Dictionary(uniqueKeysWithValues: deleting.map { ($0, .success(())) }))
    }

    func databaseChanges(in database: CloudDatabaseScope, since token: CloudChangeToken?, resultsLimit: Int?) async throws -> CloudDatabaseChanges {
        throw CloudError(.notAuthenticated, message: "The harness has no server.")
    }

    func zoneChanges(_ requests: [CloudZoneChangesRequest], in database: CloudDatabaseScope) async throws -> [CloudZoneID: Result<CloudZoneChanges, CloudError>] {
        [:]
    }

    func records(_ ids: [CloudRecordID], in database: CloudDatabaseScope, desiredKeys: [String]?) async throws -> [CloudRecordID: Result<CloudRecord, CloudError>] {
        lock.withLock {
            Dictionary(uniqueKeysWithValues: ids.map { id in
                (id, records[id.recordName].map { .success($0) } ?? .failure(CloudError(.unknownItem)))
            })
        }
    }

    func modifyRecords(saving: [CloudRecord], deleting: [CloudRecordID], in database: CloudDatabaseScope,
                       savePolicy: CloudSavePolicy, atomically: Bool) async throws -> CloudModifyResults {
        lock.withLock {
            var saved: [CloudRecordID: Result<CloudRecord, CloudError>] = [:]
            for record in saving {
                var held = record
                held.creationDate = held.creationDate ?? Date()
                records[record.id.recordName] = held
                saved[record.id] = .success(held)
            }
            var deleted: [CloudRecordID: Result<Void, CloudError>] = [:]
            for id in deleting {
                records[id.recordName] = nil
                deleted[id] = .success(())
            }
            return CloudModifyResults(saved: saved, deleted: deleted)
        }
    }
}
#endif
