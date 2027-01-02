#if os(macOS)
import AppKit
import os
import SwiftUI
import UniformTypeIdentifiers

// MARK: - A deck's page in the Space
//
// "slides should also be in spaces as a standalone thing" (product owner,
// 2026-12-30). A deck opens as a presentation does: its slides small in a list
// at the left, each stepped in under the one it goes deeper into, and the one
// shown large beside them, live. Nothing is written under a slide. The arrow
// keys go through the whole deck; the list opens to show where that is.

struct LibraryDeckPage: View {
    @Environment(StudioViewModel.self) private var vm
    @Environment(StudioWindowState.self) private var windowState: StudioWindowState?
    @Environment(\.studioPaneTabIsShown) private var paneTabIsShown
    @Environment(\.studioSpacePane) private var spacePane
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.undoManager) private var undoManager
    let deck: LibraryDeck
    /// Back to the Slides place.
    let showDecks: () -> Void
    /// False for a page kept behind another place (`KeptPlaces`): what is
    /// asked of the deck is for the one in front.
    var paneTabIsInFront = true

    @State private var shownID: String?
    /// Chosen with ⌘ or ⇧, the slide shown among them: see `chosen`.
    @State private var selected: Set<String> = []
    @State private var fullScreen = SlideFullScreen()
    /// The slide a quiz in a chat opened, whose notes would give it away.
    @State private var quizzedID: String?
    @State private var opened: Set<String> = []
    /// The sections of which only the header is listed, by their first slides.
    @State private var folded: Set<String> = []
    @State private var card: LibraryDeckCard?
    /// The address of the slide whose own page is drawn on the stage.
    @State private var liveAddress: String?
    /// When the slide shown was asked for, until its page is drawn.
    @State private var askedAt: ContinuousClock.Instant?
    @State private var dropAt: LibraryDeckDrop?
    @State private var renaming: LibraryDeck?
    @State private var review: ConceptReview?
    @State private var linkingTalk: SlideTalkAsk?
    /// The papers its slides print, once its pages were read.
    @State private var papers: [DeckPaper] = []
    @State private var showsPapers = false
    @FocusState private var keysFocused: Bool
    /// The words of the slide shown, while they are typed in.
    @State private var typing = SlideWordsTyping()
    /// The speaker notes under the slide, shown or not in this window.
    @WindowStorage(Prefs.Readers.slideNotesShown) private var showsNotes
    @FocusState private var notesFocused: Bool
    /// The notes' share of the page, as the learner dragged the line over them;
    /// 0 is the usual size. Dragged as the room over them, as a talk's is.
    @WindowStorage(Prefs.Readers.slideNotesFraction) private var notesFraction
    @State private var draggedRoom: CGFloat?
    @State private var dragStart: CGFloat?

    private static let listWidth: CGFloat = 242
    /// Under this the slide needs the whole pane.
    private static let widthForList: CGFloat = 640
    /// The column of the chevron and the slide's number, left of the thumbnail.
    private static let foldWidth: CGFloat = 30
    /// Room for the open slide's ring, so a row scrolled to the edge shows it whole.
    private static let rowPadding: CGFloat = 5
    /// Deep in a book the picture still has most of the list's width.
    private static func indent(level: Int) -> CGFloat { CGFloat(min(level, 6)) * 12 }
    /// A row's height, which a drop reads its place from.
    private static func rowHeight(level: Int) -> CGFloat {
        (listWidth - StudioDesign.Spacing.small - foldWidth - indent(level: level)) * 9 / 16 + 2 * rowPadding
    }
    /// The slide each deck was left at, while the app runs.
    private static var leftAt: [String: String] = [:]
    /// And the sections folded in it.
    private static var foldedIn: [String: Set<String>] = [:]
    /// A deck longer than this opens as the list of its sections.
    private static let slidesListedOpen = 60

    var body: some View {
        let rows = LibraryDeckRow.rows(vm.slides(ofDeck: deck))
        let index = rows.firstIndex { $0.id == shownID } ?? 0
        VStack(spacing: 0) {
            header(rows, index: index)
            if deck.isTrashed { trashBanner }
            if rows.isEmpty {
                emptyDeck
            } else {
                GeometryReader { space in
                    HStack(spacing: 0) {
                        if space.size.width >= Self.widthForList, !deck.isOneSlide {
                            list(rows, shown: rows[index].id)
                                .frame(width: Self.listWidth)
                            Divider()
                        }
                        VStack(spacing: 0) {
                            stage(rows, index: index)
                            if showsNotes, quizzedID != rows[index].id {
                                notesResizeHandle(in: space.size.height)
                                SlideNotesEditor(
                                    slideID: rows[index].id, isEditable: !deck.isTrashed && !vm.isActiveLibraryReadOnly,
                                    focus: $notesFocused, done: { keysFocused = true }
                                )
                                .id(rows[index].id)
                                .frame(height: notesHeight(in: space.size.height))
                            }
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor), ignoresSafeAreaEdges: [])
        .contentShape(Rectangle())
        .focusable()
        .focusEffectDisabled()
        .focused($keysFocused)
        .onKeyPress(keys: [.leftArrow, .upArrow, .pageUp]) { _ in key(-1, in: rows) }
        .onKeyPress(keys: [.rightArrow, .downArrow, .pageDown, .space]) { _ in key(1, in: rows) }
        .onKeyPress(.home) { key(-rows.count, in: rows) }
        .onKeyPress(.end) { key(rows.count, in: rows) }
        // Never for a deck kept behind another tab.
        .onDeleteCommand(perform: deleteCommand(rows))
        .modifier(editKeys(rows))
        .onDisappear { fullScreen.close() }
        .onAppear {
            let asked = takeAskedSlide()
            shownID = asked?.slideID ?? Self.leftAt[deck.id] ?? resumedSlide(in: rows) ?? rows.first?.id
            // A book's first slide holds its chapters: those are listed.
            if rows.filter({ $0.level == 0 }).count == 1, let first = rows.first { opened.insert(first.id) }
            folded = Self.foldedIn[deck.id] ?? (rows.count > Self.slidesListedOpen ? Set(LibraryDeckOutline(rows, of: deck).sections.map(\.id)) : [])
            openAncestors(of: shownID, in: rows)
            if !deck.isOneSlide { SpaceRecents.shared.note(.deck, id: deck.id) }
            // The learner of a quiz is typing in the chat.
            if paneTabIsShown, asked?.isQuiz != true, asked?.takesKeys != false { keysFocused = true }
        }
        .onChange(of: windowState?.deckSlideAsk) { _, _ in
            guard let asked = takeAskedSlide() else { return }
            openAncestors(of: asked.slideID, in: rows)
            // “The full text of this card” on a slide that was a card: its notes hold that text.
            if !asked.isQuiz, asked.slideID == shownID, vm.slideNotes.text(of: asked.slideID) != nil { showsNotes = true }
            if asked.isQuiz || !asked.takesKeys { shownID = asked.slideID } else { show(asked.slideID) }
        }
        .onChange(of: windowState?.resumeRevision) { _, _ in
            if let slideID = resumedSlide(in: rows) { shownID = slideID }
        }
        .onChange(of: folded) { _, folded in Self.foldedIn[deck.id] = folded }
        .onChange(of: paneTabIsShown) { _, isShown in keysFocused = isShown }
        .onChange(of: shownID) { _, shown in
            Self.leftAt[deck.id] = shown
            windowState?.noteViewMark(restartMark, shown)
            windowState?.deckSlideShown = shown.map { .init(deckID: deck.id, slideID: $0) }
            guard let slide = rows.first(where: { $0.id == shown })?.slide else { return }
            LibraryDeckPictures.logger.info("SLIDE_CHOSEN picture=\(LibraryDeckPictures.known(slide), privacy: .public)")
        }
        .task(id: rows.map { LibraryDeckCard.Key($0.slide) }) {
            // The slide shown goes first.
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let read = await Self.papers(of: rows.map(\.slide))
            if !Task.isCancelled { papers = read }
        }
        .libraryDeckRenameAlert($renaming)
        .sheet(item: $review) { ConceptReviewSheet(review: $0) }
        .sheet(item: $linkingTalk) { SlideTalkSheet(ask: $0) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("space.deck.\(deck.id)")
    }

    // MARK: The notes' size

    private func notesHeight(in length: CGFloat) -> CGFloat {
        if let draggedRoom { return length - draggedRoom }
        guard notesFraction > 0 else { return min(max(length * 0.24, 96), 220) }
        return length - Self.roomOverNotes(length * (1 - CGFloat(notesFraction)), in: length)
    }

    /// Never so much that no line of the notes is left, nor so little that the
    /// slide is gone.
    static func roomOverNotes(_ room: CGFloat, in length: CGFloat) -> CGFloat {
        max(min(max(room, 160), length - 48), 0)
    }

    private func notesResizeHandle(in length: CGFloat) -> some View {
        VideoStackedResizeHandle(
            paneLength: length,
            dragged: $draggedRoom,
            dragStart: $dragStart,
            current: { length - notesHeight(in: length) },
            clamp: { Self.roomOverNotes($0, in: length) },
            onReset: { notesFraction = 0 },
            onCommit: { notesFraction = 1 - $0 }
        )
        .help("Drag to give the slide or its notes more room. Double-click for the usual size.")
    }

    // MARK: Head

    private func header(_ rows: [LibraryDeckRow], index: Int) -> some View {
        HStack(spacing: StudioDesign.Spacing.small) {
            StudioChromeIconButton(systemImage: "chevron.left", label: "All Slides", action: showDecks)
                .accessibilityIdentifier("space.deck.back")
            if deck.isOneSlide {
                Text(deck.name)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.tail)
            } else {
                Menu {
                    LibraryDeckMenuItems(deck: deck, onRename: { renaming = deck })
                    if !deck.isTrashed {
                        Divider()
                        SlideTalkMenuItems(id: deck.id, open: openTalk) { linkingTalk = SlideTalkAsk(id: deck.id, name: deck.name) }
                    }
                } label: {
                    Text(deck.name)
                        .font(.headline)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .menuStyle(.button)
                .buttonStyle(.hoverWash)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("space.deck.menu")
            }
            Spacer(minLength: StudioDesign.Spacing.medium)
            if let talk = rows.indices.contains(index) ? vm.slideTalks.url(ofSlide: rows[index].id, inDeck: deck.id) : vm.slideTalks.url(of: deck.id) {
                StudioChromeIconButton(systemImage: "play.rectangle", label: "Open Talk") { openTalk(talk) }
                    .help(vm.slideTalkTitle(talk) ?? talk.absoluteString)
                    .accessibilityIdentifier("space.deck.talk")
            }
            if !papers.isEmpty, !deck.isOneSlide {
                StudioChromeIconButton(systemImage: "doc.text", label: "Papers in This Deck") { showsPapers = true }
                    .popover(isPresented: $showsPapers, arrowEdge: .bottom) { papersList(rows) }
                    .accessibilityIdentifier("space.deck.papers")
            }
            if !rows.isEmpty {
                let hidesNotes = rows.indices.contains(index) && quizzedID == rows[index].id
                StudioChromeIconButton(systemImage: "note.text", label: "Speaker Notes", isActive: showsNotes && !hidesNotes) {
                    showsNotes = hidesNotes || !showsNotes
                    quizzedID = nil
                }
                    .accessibilityIdentifier("space.deck.notes")
            }
            if rows.indices.contains(index), !rows[index].slide.isCard, !deck.isOneSlide, !deck.isTrashed { explainMenu(rows[index]) }
            if rows.contains(where: \.slide.isCard) { reviewMenu(rows) }
            if !rows.isEmpty {
                StudioChromeIconButton(systemImage: "rectangle.inset.filled", label: "Full Screen") { present(rows, from: index) }
                    .accessibilityIdentifier("space.deck.fullScreen")
            }
            if !rows.isEmpty, !deck.isOneSlide {
                StudioChromeIconButton(systemImage: "chevron.up", label: "Previous Slide") { step(-1, in: rows) }
                    .disabled(index == 0)
                Text("\(index + 1) of \(rows.count)")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .frame(minWidth: 64)
                StudioChromeIconButton(systemImage: "chevron.down", label: "Next Slide") { step(1, in: rows) }
                    .disabled(index >= rows.count - 1)
            }
        }
        .padding(.horizontal, StudioDesign.Spacing.medium)
        .padding(.vertical, StudioDesign.Spacing.small)
    }

    /// Every paper the deck's slides print, in the order they come up.
    private func papersList(_ rows: [LibraryDeckRow]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: StudioDesign.Spacing.xSmall) {
                Text(papers.count == 1 ? "1 paper" : "\(papers.count) papers")
                    .font(.headline)
                    .padding(.bottom, StudioDesign.Spacing.xSmall)
                    .accessibilityAddTraits(.isHeader)
                ForEach(papers) { paper in
                    HStack(alignment: .firstTextBaseline, spacing: StudioDesign.Spacing.medium) {
                        Button {
                            showsPapers = false
                            SlideLinkOpening.open(paper.url, title: paper.title, beside: .artifacts, vm: vm, in: windowState ?? vm.activeWindowState)
                        } label: {
                            Text(paper.title)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .buttonStyle(.hoverWash)
                        Button("Slide \(paper.number)") {
                            showsPapers = false
                            openAncestors(of: paper.slideID, in: rows)
                            show(paper.slideID)
                        }
                        .buttonStyle(.hoverWash)
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    }
                }
            }
            .padding(StudioDesign.Spacing.large)
        }
        .frame(width: 440)
        .frame(maxHeight: 480)
    }

    private static func papers(of slides: [Slide]) async -> [DeckPaper] {
        let ids = slides.map(\.id)
        return await Task.detached(priority: .utility) {
            let root = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true).appendingPathComponent("Artifacts", isDirectory: true)
            return DeckPaper.papers(on: ids.map { id in
                let page = root.appendingPathComponent(id, isDirectory: true)
                    .appendingPathComponent(KnowledgeStore.localSiteFolderName, isDirectory: true)
                    .appendingPathComponent(SiteFilePath.entryFile)
                let html = FileManager.default.contents(atPath: page.path).flatMap { String(data: $0, encoding: .utf8) } ?? ""
                return (slideID: id.lowercased(), html: html)
            })
        }.value
    }

    private func explainMenu(_ row: LibraryDeckRow) -> some View {
        SlideExplainMenu { explain($0 ? .story : .slide, at: row.id) } items: {
            if row.holdsSlides { Button("The Slides Under This One") { explain(.under, at: row.id) } }
        } inChat: {
            let number = vm.slides(ofDeck: deck).firstIndex { $0.slide.id.lowercased() == row.id.lowercased() }.map { $0 + 1 } ?? 1
            vm.inWindow(windowState) { vm.requestSlideQuiz(.init(title: deck.name, ask: .init(deckID: deck.id, number: number))) }
        }
        .accessibilityIdentifier("space.deck.explain")
    }

    private func explain(_ asked: StudioViewModel.DeckExplaining, at slideID: String) {
        let rows = LibraryDeckRow.rows(vm.slides(ofDeck: deck))
        vm.task(in: windowState) {
            await vm.explainDeck(deck, asked, at: slideID) { left in
                openAncestors(of: left, in: rows)
                show(left)
            }
        }
    }

    /// The two ways to be tested on the cards of a deck, in its order.
    private func reviewMenu(_ rows: [LibraryDeckRow]) -> some View {
        let cards = rows.filter(\.slide.isCard).map {
            ConceptReview.Card(id: $0.slide.id, title: $0.slide.title.isEmpty ? Slide.kindName : $0.slide.title)
        }
        return Menu("Review") {
            Button("Picture It First") { review = ConceptReview(cards: cards, mode: .recall, heading: deck.name) }
            Button("Quiz") { review = ConceptReview(cards: cards, mode: .quiz, heading: deck.name) }
        }
        .menuStyle(.button)
        .buttonStyle(.hoverWash)
        .fixedSize()
        .accessibilityIdentifier("space.deck.review")
    }

    private var trashBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "trash")
                .foregroundStyle(.secondary)
            Text("This deck is in Trash")
                .zoomedSystemFont(size: 12.5, weight: .medium)
            Button("Restore") { vm.restoreLibraryDecks([deck.id]) }
                .controlSize(.small)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
        .padding(.horizontal, StudioDesign.Spacing.medium)
        .padding(.bottom, StudioDesign.Spacing.small)
        .accessibilityIdentifier("space.deck.trashBanner")
    }

    // MARK: The list

    /// A deck just made: where its slides come from.
    private var emptyDeck: some View {
        VStack(spacing: StudioDesign.Spacing.small) {
            Text("No slides in this deck yet.")
            if canRemoveSlides {
                Text("Drag slides here from another deck, paste ones you copied, or right-click a slide and choose Add to Deck.")
                    .font(.callout)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
            }
        }
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .background(endTarget)
        .overlay {
            if dropAt != nil {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .padding(StudioDesign.Spacing.medium)
                    .allowsHitTesting(false)
            }
        }
        .contextMenu {
            if canRemoveSlides {
                Button("Paste", systemImage: "doc.on.clipboard") { paste() }
                    .disabled(!LibraryDeckCopied.canPaste)
            }
        }
    }

    private var endTarget: some View {
        LibraryDeckDropTarget(deckID: deck.id, rowID: nil, isAllowed: canRemoveSlides && paneTabIsInFront, drop: $dropAt, move: take)
    }

    private func list(_ rows: [LibraryDeckRow], shown: String) -> some View {
        let picked = chosen(in: rows)
        let outline = LibraryDeckOutline(rows, of: deck)
        let items = outline.items(opened: opened, folded: folded)
        let visible = items.compactMap(\.row)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(items) { item in
                        switch item {
                        case .section(let section, let indent):
                            sectionHeader(section, indent: indent, in: outline)
                        case .end:
                            Divider()
                                .padding(.leading, Self.foldWidth)
                                .padding(.vertical, StudioDesign.Spacing.small)
                        case .slide(let row, let indent, let folds):
                            listRow(row, indent: indent, folds: folds, chosen: picked, visible: visible)
                                .background(LibraryDeckDropTarget(
                                    deckID: deck.id, rowID: row.id, height: Self.rowHeight(level: indent),
                                    isAllowed: canRemoveSlides && paneTabIsInFront, drop: $dropAt, move: take
                                ))
                        }
                    }
                }
                .overlay { LibraryDeckDropMark(place: dropAt.flatMap { $0.rowID == nil ? $0.place : nil }) }
                .padding(.vertical, StudioDesign.Spacing.small)
                .padding(.trailing, StudioDesign.Spacing.small)
                .background(LibraryDeckDragScroll())
            }
            .background(endTarget)
            .onAppear { proxy.scrollTo(shown, anchor: .center) }
            .onChange(of: shown) { _, shown in
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { proxy.scrollTo(shown) }
            }
        }
        .accessibilityIdentifier("space.deck.list")
    }

    /// A section's name and how many slides it has. A click folds them away
    /// under it, or lists them again; slides let go on it go in it.
    private func sectionHeader(_ section: LibraryDeckSection, indent: Int, in outline: LibraryDeckOutline) -> some View {
        let isFolded = folded.contains(section.id)
        let name = outline.name(of: section)
        return Button {
            if folded.remove(section.id) == nil { folded.insert(section.id) }
            keysFocused = true
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isFolded ? 0 : 90))
                    .frame(width: Self.foldWidth)
                Text(name)
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("\(section.range.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, StudioDesign.Spacing.small)
            }
            .padding(.vertical, 5)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .overlay { LibraryDeckDropMark(place: dropAt?.rowID == LibraryDeckDrop.section(section.id) ? .under : nil) }
        .padding(.leading, Self.indent(level: indent))
        .padding(.vertical, 3)
        .background(LibraryDeckDropTarget(
            deckID: deck.id, rowID: LibraryDeckDrop.section(section.id),
            isAllowed: canRemoveSlides && paneTabIsInFront, drop: $dropAt, move: take
        ))
        .contextMenu { sectionMenu(section, in: outline) }
        .accessibilityLabel("\(name), \(section.range.count == 1 ? "1 slide" : "\(section.range.count) slides")")
        .accessibilityValue(isFolded ? "Collapsed" : "Expanded")
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("space.deck.section.\(section.id)")
    }

    @ViewBuilder
    private func sectionMenu(_ section: LibraryDeckSection, in outline: LibraryDeckOutline) -> some View {
        if canRemoveSlides {
            Button("Rename Section\u{2026}", systemImage: "pencil") {
                let name = outline.name(of: section)
                LibraryDeckNamePrompt.ask("Rename Section", name: name, usual: name, button: "Rename") { nameSection(at: section.id, $0) }
            }
            if section.name != nil {
                // Its slides stay where they are.
                Button("Remove Section", systemImage: "minus.circle") {
                    vm.editDeck(deck.id, "Remove Section", undo: undoManager, in: windowState) { $0.names[section.id] = nil }
                }
            }
            Divider()
            Button("Move Section Up", systemImage: "arrow.up") { move(section, past: outline.beside(section, by: -1)) }
                .disabled(outline.beside(section, by: -1) == nil)
            Button("Move Section Down", systemImage: "arrow.down") { move(section, past: outline.beside(section, by: 1)) }
                .disabled(outline.beside(section, by: 1) == nil)
            Divider()
        }
        Button("Collapse All") { folded = Set(outline.sections.map(\.id)) }
        Button("Expand All") { folded = [] }
    }

    /// Names a section, or begins one at a slide. The sections that went by their
    /// first slides' titles get those as their names, so they stay as they are.
    private func nameSection(at slideID: String, _ name: String) {
        let outline = LibraryDeckOutline(currentRows, of: deck)
        vm.editDeck(deck.id, outline.sections.contains { $0.id == slideID } ? "Rename Section" : "Add Section", undo: undoManager, in: windowState) { deck in
            for section in outline.sections where section.name == nil { deck.names[section.id] = outline.name(of: section) }
            deck.names[slideID] = name
        }
        folded.remove(slideID)
    }

    /// A section with its slides, to the other side of the one beside it.
    private func move(_ section: LibraryDeckSection, past other: LibraryDeckSection?) {
        guard let other, let stored = vm.libraryDecks.deck(deck.id) else { return }
        let rows = LibraryDeckRow.rows(vm.slides(ofDeck: deck))
        func members(_ section: LibraryDeckSection) -> [String] { rows[section.range].filter { $0.level == section.level }.map(\.id) }
        let moving = Set(members(section))
        guard let last = members(other).last else { return }
        let place: LibraryDeck.Place = other.range.lowerBound < section.range.lowerBound ? .before(other.id) : .after(last)
        vm.editDeck(deck.id, "Move Section", undo: undoManager, in: windowState) { $0.insert(stored.block(ofAll: moving), at: place) }
    }

    private func listRow(_ row: LibraryDeckRow, indent: Int, folds: Bool, chosen: Set<String>, visible: [LibraryDeckRow]) -> some View {
        let isChosen = chosen.contains(row.id)
        return HStack(spacing: 0) {
            Button {
                if !opened.insert(row.id).inserted { opened.remove(row.id) }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(opened.contains(row.id) ? 90 : 0))
                    .frame(width: Self.foldWidth, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(folds ? 1 : 0)
            .disabled(!folds)
            .accessibilityLabel(opened.contains(row.id) ? "Hide the slides under this one" : "Show the slides under this one")
            .accessibilityHidden(!folds)
            // A tap, not a Button: a Button can keep the press the drag needs.
            LibraryDeckThumb(slide: row.slide)
                .slideThumbMark(isCurrent: isChosen)
                .contentShape(Rectangle())
                .onTapGesture { click(row.id, in: visible) }
                .accessibilityElement()
                .accessibilityLabel("Slide \(row.number), \(row.slide.title)")
                .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { show(row.id) }
            .contextMenu { slideMenu(row.id, of: chosen) }
        }
        // At the top of the thumbnail, over the chevron's column.
        .overlay(alignment: .topLeading) {
            Text("\(row.number)")
                .font(.system(size: 10, weight: isChosen ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(isChosen ? .primary : .secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // Clear of the open slide's ring, which stands 5 points out.
                .padding(.trailing, 8)
                .frame(width: Self.foldWidth, alignment: .trailing)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .padding(.leading, Self.indent(level: indent))
        .padding(.vertical, Self.rowPadding)
        .overlay { LibraryDeckDropMark(place: dropAt?.rowID == row.id ? dropAt?.place : nil) }
        .onDrag { LibraryDeckDrag.provider(row.id, ofDeck: deck.id, with: deck.block(ofAll: isChosen ? chosen : [row.id])) }
    }

    // MARK: The slide

    @ViewBuilder
    private func stage(_ rows: [LibraryDeckRow], index: Int) -> some View {
        let row = rows[index]
        if row.slide.isCard, let card = vm.conceptCards.first(where: { $0.id == row.slide.id }) {
            conceptCard(card, row: row, in: rows)
        } else {
            slideStage(rows, index: index)
        }
    }

    /// A concept card is shown as it always was: its page with its words, its
    /// links and its sources, and the controls that come up at its foot.
    private func conceptCard(_ card: ArtifactRecord, row: LibraryDeckRow, in rows: [LibraryDeckRow]) -> some View {
        ConceptViewer(
            card: card,
            listed: rows.map(\.slide.id),
            showsPlace: false,
            show: { id in
                if rows.contains(where: { $0.id == id.lowercased() }) {
                    openAncestors(of: id.lowercased(), in: rows)
                    shownID = id.lowercased()
                } else {
                    vm.revealArtifact(id, in: windowState)
                }
            },
            showAll: showDecks,
            trash: vm.isActiveLibraryReadOnly ? nil : {
                step(row.id == rows.last?.id ? -1 : 1, in: rows)
                Task { await vm.moveArtifactToTrash(card.id) }
            },
            cardMenu: { slideMenu(row.id) },
            listMenu: { EmptyView() }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("space.deck.card")
    }

    private func slideStage(_ rows: [LibraryDeckRow], index: Int) -> some View {
        let row = rows[index]
        return ZStack {
            LibraryDeckStage(
                address: card?.figure?.liveAddress,
                title: row.slide.title,
                onKey: { key in
                    switch key {
                    case "ArrowLeft", "ArrowUp", "PageUp": step(-1, in: rows)
                    case "Home": step(-rows.count, in: rows)
                    case "End": step(rows.count, in: rows)
                    case "Backspace", "Delete": if canRemoveSlides { removeByKey(rows) }
                    case "Meta+c": editKeys(rows).copy?()
                    case "Meta+x": editKeys(rows).cut?()
                    case "Meta+v": editKeys(rows).paste?()
                    case "Meta+d": editKeys(rows).duplicate?()
                    default: step(1, in: rows)
                    }
                },
                onLink: { url in
                    SlideLinkOpening.open(url, beside: .artifacts, vm: vm, in: windowState ?? vm.activeWindowState)
                },
                onShown: { address in
                    liveAddress = address
                    guard address != nil, address == card?.figure?.liveAddress, let asked = askedAt else { return }
                    askedAt = nil
                    LibraryDeckPictures.logger.info("SLIDE_PAGE_DRAWN after=\(String(describing: ContinuousClock.now - asked), privacy: .public)")
                },
                menu: { stageMenu(row.id) },
                dragged: {
                    LibraryDeckDrag.begin(deck.block(of: row.id), ofDeck: deck.id)
                    return (.slide(row.id, deckID: deck.id), LibraryDeckPictures.now(row.slide))
                },
                words: { vm.wordsEditing(of: row.slide, inDeck: deck, undo: undoManager, in: windowState) },
                typing: typing
            )
            // Its picture at once, until its own page is drawn over there; never over words being typed in.
            if !isLive(row), !typing.isOn {
                LibraryDeckStagePicture(slide: row.slide)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            if let card, card.slideID == row.id, card.figure == nil {
                Text("This slide is not on this Mac yet.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(StudioDesign.Spacing.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: LibraryDeckCard.Key(row.slide)) {
            askedAt = .now
            // Keys held down go past slides whose pages nobody waits for.
            if LibraryDeckPictures.now(row.slide) != nil {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
            }
            let figure = await LibraryDeckCard.figure(of: row.slide)
            guard !Task.isCancelled else { return }
            card = LibraryDeckCard(slideID: row.id, figure: figure)
            // The slides beside it are ready before they are asked for.
            for near in [index + 1, index - 1, index + 2] where rows.indices.contains(near) {
                guard !Task.isCancelled else { return }
                await LibraryDeckPictures.prepare(rows[near].slide)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.slide.title)
        .accessibilityIdentifier("space.deck.slide")
    }

    /// Whether the slide's own page is what the stage shows.
    private func isLive(_ row: LibraryDeckRow) -> Bool {
        guard let card, card.slideID == row.id, let address = card.figure?.liveAddress else { return false }
        return address == liveAddress
    }

    private func stageMenu(_ slideID: String) -> NSMenu? {
        guard #available(macOS 14.4, *) else { return nil }
        return NSHostingMenu(rootView: slideMenu(slideID).environment(vm).environment(windowState))
    }

    /// The menu of a slide, or of all that are chosen when it is one of them.
    private func slideMenu(_ slideID: String, of chosen: Set<String> = []) -> some View {
        let ids = chosen.contains(slideID) ? chosen : [slideID]
        return LibraryDeckSlideMenu(
            deck: deck, slideID: slideID, chosen: ids,
            copy: { copy(ids) }, cut: { cut(ids) }, paste: { paste(after: slideID) }, duplicate: { duplicate(ids) },
            move: { move(slideID, $0) }, addSection: sectionStart(at: slideID), remove: { remove(ids) }, openTalk: openTalk,
            linkTalk: { linkingTalk = SlideTalkAsk(id: slideID, name: vm.slidesByID[slideID]?.title ?? vm.conceptSlidesByID[slideID]?.title ?? Slide.kindName) }
        )
    }

    /// **Add Section** for a slide on the level of the deck's sections that begins none yet.
    private func sectionStart(at slideID: String) -> (() -> Void)? {
        guard canRemoveSlides, let index = deck.index(of: slideID),
              deck.entries[index].level == LibraryDeck.sectionLevel(of: deck.entries),
              !LibraryDeck.sections(deck.entries, names: deck.names).contains(where: { $0.id == slideID.lowercased() }) else { return nil }
        return { LibraryDeckNamePrompt.ask("New Section", usual: "Untitled Section", button: "Add") { nameSection(at: slideID.lowercased(), $0) } }
    }

    // MARK: Acts

    /// The talk beside the slides, at the moment its link names.
    private func openTalk(_ url: URL) {
        SlideLinkOpening.open(url, beside: .artifacts, vm: vm, in: windowState ?? vm.activeWindowState)
    }

    /// The slide this window was asked to show in this deck (`showConceptCard`).
    private func takeAskedSlide() -> StudioWindowState.DeckSlideAsk? {
        guard paneTabIsInFront, let windowState, let ask = windowState.deckSlideAsk, ask.deckID == deck.id,
              windowState.spaceTakesAsks(in: spacePane) else { return nil }
        windowState.deckSlideAsk = nil
        quizzedID = ask.isQuiz ? ask.slideID : nil
        return ask
    }

    /// Another pane may show the same deck at another slide.
    private var restartMark: String {
        let side = spacePane.flatMap { windowState?.sideSpaces[$0] }
        return side.map { "deck:\(deck.id)|\($0.visitID.uuidString)" } ?? "deck:\(deck.id)"
    }

    /// The slide this deck stood on before a restart.
    private func resumedSlide(in rows: [LibraryDeckRow]) -> String? {
        windowState?.takeResumedMark(restartMark) { id in rows.contains { $0.id == id } }
    }

    private func show(_ slideID: String) {
        shownID = slideID
        selected = []
        keysFocused = true
    }

    /// A key pressed on the page; one typed in the notes or in the slide's words is theirs.
    private func key(_ by: Int, in rows: [LibraryDeckRow]) -> KeyPress.Result {
        if typing.isOn { return typing.keyAnswer }
        return notesFocused ? .ignored : step(by, in: rows)
    }

    @discardableResult
    private func step(_ by: Int, in rows: [LibraryDeckRow]) -> KeyPress.Result {
        guard !rows.isEmpty else { return .ignored }
        let index = rows.firstIndex { $0.id == shownID } ?? 0
        let next = rows[min(max(index + by, 0), rows.count - 1)].id
        openAncestors(of: next, in: rows)
        shownID = next
        selected = []
        return .handled
    }

    private func openAncestors(of slideID: String?, in rows: [LibraryDeckRow]) {
        guard let index = rows.firstIndex(where: { $0.id == slideID }) else { return }
        var level = rows[index].level
        for row in rows[..<index].reversed() where row.level < level {
            opened.insert(row.id)
            level = row.level
        }
        for section in LibraryDeckOutline(rows, of: deck).sections where section.range.contains(index) { folded.remove(section.id) }
    }

    // MARK: Several slides

    /// The slides an act is for: those picked with ⌘ and ⇧ while the one shown
    /// is among them, else that one.
    private func chosen(in rows: [LibraryDeckRow]) -> Set<String> {
        guard let shown = rows.first(where: { $0.id == shownID })?.id ?? rows.first?.id else { return [] }
        return selected.contains(shown) ? selected.intersection(rows.map(\.id)) : [shown]
    }

    /// A click shows a slide; with ⌘ it joins the chosen ones or leaves them,
    /// with ⇧ all from the one shown to it are chosen, as in any list.
    private func click(_ slideID: String, in visible: [LibraryDeckRow]) {
        typing.end()
        let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
        let shown = shownID ?? visible.first?.id
        if flags.contains(.shift), let from = visible.firstIndex(where: { $0.id == shown }),
           let to = visible.firstIndex(where: { $0.id == slideID }) {
            selected = Set(visible[min(from, to)...max(from, to)].map(\.id))
            keysFocused = true
        } else if flags.contains(.command), let shown {
            var next = selected.contains(shown) ? selected : [shown]
            if next.remove(slideID) == nil {
                next.insert(slideID)
            } else if slideID == shown {
                // The one shown left: another of them is shown.
                guard let other = visible.first(where: { next.contains($0.id) })?.id else { return }
                shownID = other
            }
            selected = next
            keysFocused = true
        } else {
            show(slideID)
        }
    }

    /// Copy works wherever the deck can be read, the rest where it can be changed.
    private func editKeys(_ rows: [LibraryDeckRow]) -> LibraryDeckEditKeys {
        var keys = LibraryDeckEditKeys()
        guard !typing.isOn else { return keys }
        if paneTabIsShown, !rows.isEmpty { keys.copy = { copy(chosen(in: rows)) } }
        guard canEdit else { return keys }
        keys.paste = { paste() }
        guard !rows.isEmpty else { return keys }
        keys.cut = { cut(chosen(in: rows)) }
        keys.selectAll = { selected = Set(rows.map(\.id)) }
        if !notesFocused { keys.duplicate = { duplicate(chosen(in: rows)) } }
        return keys
    }

    private func copy(_ ids: Set<String>) { vm.copySlides(deck.block(ofAll: ids)) }

    /// With what is under them, as they are pasted.
    private func cut(_ ids: Set<String>) {
        copy(ids)
        let all = Set(deck.block(ofAll: ids).map(\.slideID))
        let shown = shownID
        leave(all)
        vm.editDeck(deck.id, all.count == 1 ? "Cut Slide" : "Cut Slides", showing: shown, undo: undoManager, in: windowState) {
            $0.remove(all, withUnder: true)
        }
    }

    /// Right below `slideID`, else the last of the chosen slides: first under
    /// it when its slides are listed there, as a drop at its foot is.
    private func paste(after slideID: String? = nil) {
        let copied = vm.copiedDeckEntries()
        guard !copied.isEmpty else { return }
        let rows = LibraryDeckRow.rows(vm.slides(ofDeck: deck)), ids = chosen(in: rows)
        guard let last = slideID ?? rows.last(where: { ids.contains($0.id) })?.id else { return put(copied, at: .end, named: "Paste") }
        let isOpen = isListedOpen(last, in: rows) && rows.contains { $0.id == last && $0.holdsSlides }
        put(copied, at: isOpen ? deck.top(under: last) : .after(last), named: "Paste")
    }

    /// Whether the slides under a slide are listed below it.
    private func isListedOpen(_ slideID: String, in rows: [LibraryDeckRow]) -> Bool {
        opened.contains(slideID) || LibraryDeckOutline(rows, of: deck).staysOpen.contains(slideID)
    }

    private func duplicate(_ ids: Set<String>) {
        let block = deck.block(ofAll: ids)
        guard let last = block.last(where: { $0.level == 0 }) else { return }
        put(block, at: .after(last.slideID), named: "Duplicate")
    }

    private func put(_ slides: [LibraryDeck.Entry], at place: LibraryDeck.Place, named name: String) {
        typing.end()
        vm.task(in: windowState) {
            guard let first = await vm.pasteSlides(slides, intoDeck: deck.id, at: place, named: name, undo: undoManager, in: windowState) else { return }
            openAncestors(of: first, in: currentRows)
            show(first)
        }
    }

    /// The rows as the deck is stored now, after a change this view has not been drawn for yet.
    private var currentRows: [LibraryDeckRow] { LibraryDeckRow.rows(vm.slides(ofDeck: vm.libraryDecks.deck(deck.id) ?? deck)) }

    /// On the whole display, from the slide shown.
    private func present(_ rows: [LibraryDeckRow], from index: Int) {
        guard !typing.isOn else {
            // With the words as they read now.
            typing.end()
            vm.task(in: windowState) {
                await SlideWordsQueue.settle()
                let rows = currentRows
                if let index = rows.firstIndex(where: { $0.id == shownID }) { present(rows, from: index) }
            }
            return
        }
        let slides = rows.map(\.slide), ids = rows.map(\.id)
        fullScreen.show(count: slides.count, index: index, onStep: { at in
            openAncestors(of: ids[at], in: rows)
            shownID = ids[at]
            selected = []
        }, content: { _ in
            LibraryDeckPresentation(show: fullScreen, slides: slides) { url in
                fullScreen.close()
                SlideLinkOpening.open(url, beside: .artifacts, vm: vm, in: windowState ?? vm.activeWindowState)
            }
        })
    }

    private var canRemoveSlides: Bool { !deck.isTrashed && !deck.isOneSlide }
    /// By a key: never for a deck kept behind another tab.
    private var canEdit: Bool { canRemoveSlides && paneTabIsShown }

    private func deleteCommand(_ rows: [LibraryDeckRow]) -> (() -> Void)? {
        guard canEdit else { return nil }
        return { removeByKey(rows) }
    }

    /// Delete takes the chosen slides out (product owner, 2026-12-31: "let me hit
    /// backspace on a slide to delete it"), one for each press: held down it
    /// would empty the deck.
    private func removeByKey(_ rows: [LibraryDeckRow]) {
        if let event = NSApp.currentEvent, event.type == .keyDown, event.isARepeat { return }
        guard !notesFocused, !typing.isOn, !rows.isEmpty else { return }
        remove(chosen(in: rows))
    }

    /// Out of the deck, with ⌘Z to put them back. What was under one stays, a
    /// level up, and so do the slides themselves, in the library and on canvases.
    private func remove(_ ids: Set<String>) {
        let shown = shownID
        leave(ids)
        if ids.count == 1, let only = ids.first {
            vm.removeSlide(only, fromDeck: deck.id, undo: undoManager, in: windowState)
        } else {
            vm.editDeck(deck.id, "Remove Slides", showing: shown, undo: undoManager, in: windowState) { $0.remove(ids) }
        }
    }

    /// Shows the slide after those about to go, when the one shown is among them.
    private func leave(_ ids: Set<String>) {
        selected = []
        let rows = LibraryDeckRow.rows(vm.slides(ofDeck: deck))
        guard let at = rows.firstIndex(where: { $0.id == shownID }), ids.contains(rows[at].id) else { return }
        shownID = (rows[at...].first { !ids.contains($0.id) } ?? rows[..<at].last { !ids.contains($0.id) })?.id
        openAncestors(of: shownID, in: rows)
    }

    private func move(_ slideID: String, _ step: LibraryDeck.Step) {
        vm.editDeck(deck.id, "Move Slide", showing: slideID, undo: undoManager, in: windowState) { if let moved = $0.moved(slideID, step) { $0 = moved } }
        openAncestors(of: slideID, in: currentRows)
    }

    /// Slides let go in the list: moved there when they are this deck's, else
    /// added, each with everything under it.
    private func take(_ slides: LibraryDeckDrag.Slides, at drop: LibraryDeckDrop) {
        dropAt = nil
        let isOwn = slides.deckID == deck.id
        let moving = Set(slides.entries.map(\.slideID))
        let place: LibraryDeck.Place
        switch (drop.rowID, drop.place) {
        case (nil, _): place = .end
        // On a section's header: its last.
        case (let id?, _) where id.hasPrefix(LibraryDeckDrop.sectionPrefix):
            let rows = currentRows, sectionID = String(id.dropFirst(LibraryDeckDrop.sectionPrefix.count))
            guard let section = LibraryDeckOutline(rows, of: deck).sections.first(where: { $0.id == sectionID }) else { return }
            if section.name == nil {
                place = .under(section.id)
            } else {
                guard let last = rows[section.range].last(where: { $0.level == section.level && !moving.contains($0.id) }) else { return }
                place = .after(last.id)
            }
        case (let id?, .before): place = .before(id)
        case (let id?, .under): place = .under(id)
        // At the foot of a slide whose own are listed below it: the first of those.
        case (let id?, .after):
            let isOpen = isListedOpen(id, in: currentRows) && (deck.index(of: id).map { deck.span(at: $0).count > 1 } ?? false)
            place = isOpen ? deck.top(under: id, besides: moving) : .after(id)
        }
        let name = isOwn ? (slides.entries.filter { $0.level == 0 }.count == 1 ? "Move Slide" : "Move Slides") : "Add Slides"
        guard let first = slides.entries.first?.slideID,
              vm.editDeck(deck.id, name, showing: isOwn ? first : nil, undo: undoManager, in: windowState, { $0.insert(slides.entries, at: place) }) else { return }
        openAncestors(of: first, in: currentRows)
        if !isOwn { show(first) }
    }
}

extension StudioViewModel {
    /// Takes a slide out of a deck; `undo` puts it back, and shows it in `window`.
    func removeSlide(_ slideID: String, fromDeck deckID: String, undo: UndoManager?, in window: StudioWindowState?) {
        refreshLibraryDecksFromRows()
        guard let before = libraryDecks.deck(deckID), before.index(of: slideID) != nil else { return }
        updateLibraryDeck(deckID) { $0.remove([slideID]) }
        undo?.registerUndo(withTarget: self) { [weak undo, weak window] vm in
            MainActor.assumeIsolated {
                vm.updateLibraryDeck(deckID) { $0.putBack(slideID, from: before) }
                if let window { vm.showSlide(slideID, inDeck: deckID, in: window) }
                // ⇧⌘Z takes it out again.
                undo?.registerUndo(withTarget: vm) { [weak undo, weak window] vm in
                    MainActor.assumeIsolated { vm.removeSlide(slideID, fromDeck: deckID, undo: undo, in: window) }
                }
            }
        }
        undo?.setActionName("Remove Slide")
    }
}

/// The Edit menu's commands and ⌘D for the slides of a deck; one left nil is off.
private struct LibraryDeckEditKeys: ViewModifier {
    var copy: (() -> Void)?
    var cut: (() -> Void)?
    var paste: (() -> Void)?
    var selectAll: (() -> Void)?
    var duplicate: (() -> Void)?

    func body(content: Content) -> some View {
        content
            .onCommand(#selector(NSText.copy(_:)), perform: copy)
            .onCommand(#selector(NSText.cut(_:)), perform: cut)
            .onCommand(#selector(NSText.paste(_:)), perform: paste)
            .onCommand(#selector(NSText.selectAll(_:)), perform: selectAll)
            .onKeyPress(keys: ["d"]) { press in
                guard press.modifiers == .command, let duplicate else { return .ignored }
                duplicate()
                return .handled
            }
    }
}

/// A slide's menu in its deck. A view of its own, so a row scrolled into sight
/// does not work out what its menu would say.
private struct LibraryDeckSlideMenu: View {
    @Environment(StudioViewModel.self) private var vm
    let deck: LibraryDeck
    let slideID: String
    /// It alone, or all that are chosen.
    let chosen: Set<String>
    let copy: () -> Void
    let cut: () -> Void
    let paste: () -> Void
    let duplicate: () -> Void
    let move: (LibraryDeck.Step) -> Void
    let addSection: (() -> Void)?
    let remove: () -> Void
    let openTalk: (URL) -> Void
    let linkTalk: () -> Void

    var body: some View {
        let changes = !deck.isTrashed && !deck.isOneSlide
        if changes { Button("Cut", systemImage: "scissors", action: cut) }
        Button("Copy", systemImage: "doc.on.doc", action: copy)
        if changes {
            Button("Paste", systemImage: "doc.on.clipboard", action: paste)
                .disabled(!LibraryDeckCopied.canPaste)
            Button("Duplicate", systemImage: "plus.square.on.square", action: duplicate)
        }
        Divider()
        // With the slides under each; on a canvas, only the slides themselves.
        AddToDeckMenu(entries: deck.block(ofAll: chosen), deckID: deck.id)
        KnowledgeMapAddToCanvasMenu(refs: deck.slideIDs.filter(chosen.contains).compactMap { (vm.slidesByID[$0] ?? vm.conceptSlidesByID[$0])?.ref })
        if chosen.count == 1, !deck.isTrashed {
            Divider()
            SlideTalkMenuItems(id: slideID, open: openTalk, link: linkTalk)
            Divider()
            // With the slides under it, as on a canvas.
            SlideExportMenu { vm.exportLibraryDeck(deck, from: slideID, as: $0) }
        }
        if changes {
            if chosen.count == 1 {
                Divider()
                Button("Move Up", systemImage: "arrow.up") { move(.up) }
                    .disabled(!deck.canMove(slideID, .up))
                Button("Move Down", systemImage: "arrow.down") { move(.down) }
                    .disabled(!deck.canMove(slideID, .down))
                Button("Put Under the Slide Above", systemImage: "increase.indent") { move(.deeper) }
                    .disabled(!deck.canMove(slideID, .deeper))
                Button("Move Out a Level", systemImage: "decrease.indent") { move(.out) }
                    .disabled(!deck.canMove(slideID, .out))
                if let addSection {
                    Divider()
                    Button("Add Section\u{2026}", systemImage: "text.line.first.and.arrowtriangle.forward", action: addSection)
                }
            }
            Divider()
            // The slides stay in the library, and on the canvases they are on.
            Button(chosen.count == 1 ? "Remove from Deck" : "Remove \(chosen.count) Slides from Deck", systemImage: "minus.circle", action: remove)
        }
    }
}

// MARK: - Speaker notes

/// What is said with a slide (`SlideNotes`), written under it on the deck's page,
/// at the foot of a canvas for the slide selected there, and never on it. Kept a moment after the last letter, and at once when the
/// field is left, another slide comes up or the pane goes.
struct SlideNotesEditor: View {
    @Environment(StudioViewModel.self) private var vm
    let slideID: String
    let isEditable: Bool
    let focus: FocusState<Bool>.Binding
    /// Escape gives the keys back to the slides.
    let done: () -> Void

    @State private var text = ""
    @State private var hasRead = false

    private var stored: String { vm.slideNotes.text(of: slideID) ?? "" }

    var body: some View {
        Group {
            if isEditable {
                TextEditor(text: $text)
                    .scrollContentBackground(.hidden)
                    .focused(focus)
                    .onKeyPress(.escape) {
                        done()
                        return .handled
                    }
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Add speaker notes")
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 5)
                                .allowsHitTesting(false)
                                .accessibilityHidden(true)
                        }
                    }
            } else {
                ScrollView {
                    Text(stored.isEmpty ? "No speaker notes" : stored)
                        .foregroundStyle(stored.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .font(.body)
        .padding(.horizontal, StudioDesign.Spacing.large)
        .padding(.vertical, StudioDesign.Spacing.medium)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            text = stored
            hasRead = true
        }
        .onChange(of: focus.wrappedValue) { _, isFocused in
            if !isFocused { keep() }
        }
        // Written elsewhere, by an assistant or on another Mac: shown here,
        // unless they are being typed over.
        .onChange(of: stored) { _, notes in
            if !focus.wrappedValue { text = notes }
        }
        .task(id: text) {
            try? await Task.sleep(for: .milliseconds(800))
            if !Task.isCancelled { keep() }
        }
        .onDisappear(perform: keep)
        .modifier(StudioRunsWhenHidden { keep() })
        .accessibilityLabel("Speaker notes")
        .accessibilityIdentifier("space.deck.notes.text")
    }

    private func keep() {
        guard hasRead, isEditable, (SlideNotes.cleaned(text) ?? "") != stored else { return }
        vm.setSlideNotes(text, of: slideID)
    }
}

// MARK: - Rows

/// A slide in a deck's list.
struct LibraryDeckRow: Identifiable, Equatable {
    /// The slide's id as the deck writes it.
    let id: String
    let slide: Slide
    let level: Int
    let holdsSlides: Bool
    /// Its place in the whole deck, from 1, the slides of folded sections counted.
    let number: Int

    static func rows(_ slides: [(slide: Slide, level: Int)]) -> [LibraryDeckRow] {
        slides.enumerated().map { offset, entry in
            LibraryDeckRow(
                id: entry.slide.id.lowercased(), slide: entry.slide, level: entry.level,
                holdsSlides: offset + 1 < slides.count && slides[offset + 1].level > entry.level,
                number: offset + 1
            )
        }
    }

}

/// A deck's list with its sections (product owner, 2027-01-01: sections that "look
/// more like sections in powerpoint", with "headers etc that can be collapsed"):
/// what is listed while some are folded, and how far in each slide stands.
struct LibraryDeckOutline {
    enum Item: Identifiable {
        case section(LibraryDeckSection, indent: Int)
        /// `folds` when the slides under it can be hidden by themselves.
        case slide(LibraryDeckRow, indent: Int, folds: Bool)
        /// Under the last slide of a section, when the next is in none.
        case end(beforeSlide: String)

        var id: String {
            switch self {
            case .section(let section, _): LibraryDeckDrop.section(section.id)
            case .slide(let row, _, _): row.id
            case .end(let id): "end:" + id
            }
        }

        var row: LibraryDeckRow? {
            if case .slide(let row, _, _) = self { row } else { nil }
        }
    }

    let rows: [LibraryDeckRow]
    let sections: [LibraryDeckSection]
    /// Slides whose header, or whose place over all sections, already says what is
    /// under them: those are always listed.
    let staysOpen: Set<String>
    private let level: Int

    init(_ rows: [LibraryDeckRow], of deck: LibraryDeck) {
        self.rows = rows
        let entries = rows.map { LibraryDeck.Entry($0.id, level: $0.level) }
        sections = LibraryDeck.sections(entries, names: deck.names)
        level = LibraryDeck.sectionLevel(of: entries)
        var open = Set(sections.filter { $0.name == nil }.map(\.id))
        if level == 1, !sections.isEmpty, let first = rows.first { open.insert(first.id) }
        staysOpen = open
    }

    func name(of section: LibraryDeckSection) -> String {
        if let name = section.name { return name }
        let title = rows.indices.contains(section.range.lowerBound) ? rows[section.range.lowerBound].slide.title : ""
        return title.isEmpty ? Slide.kindName : title
    }

    /// The section before or after one, on its level and under the same slide.
    func beside(_ section: LibraryDeckSection, by step: Int) -> LibraryDeckSection? {
        let all = sections.filter { $0.level == section.level }
        guard let at = all.firstIndex(where: { $0.id == section.id }), all.indices.contains(at + step) else { return nil }
        let other = all[at + step]
        let between = min(other.range.lowerBound, section.range.lowerBound)..<max(other.range.lowerBound, section.range.lowerBound)
        return rows[between].contains { $0.level < section.level } ? nil : other
    }

    func items(opened: Set<String>, folded: Set<String>) -> [Item] {
        let begins = Dictionary(sections.map { ($0.range.lowerBound, $0) }, uniquingKeysWith: { first, _ in first })
        var items: [Item] = []
        // The slides of a section stand under its header, not further in than its first.
        var flushUntil = 0
        var index = 0
        while index < rows.count {
            let row = rows[index]
            func indent(_ level: Int) -> Int { max(level - self.level - (index < flushUntil ? 1 : 0), 0) }
            if let section = begins[index] {
                items.append(.section(section, indent: indent(row.level)))
                if section.name == nil { flushUntil = section.range.upperBound }
                if folded.contains(section.id) {
                    index = section.range.upperBound
                    continue
                }
            } else if index > 0, index == flushUntil {
                items.append(.end(beforeSlide: row.id))
            }
            let stays = staysOpen.contains(row.id)
            items.append(.slide(row, indent: indent(row.level), folds: row.holdsSlides && !stays))
            index += 1
            if row.holdsSlides, !stays, !opened.contains(row.id) {
                while index < rows.count, rows[index].level > row.level { index += 1 }
            }
        }
        return items
    }
}

/// The page of the slide shown, once it was read.
struct LibraryDeckCard: Equatable {
    let slideID: String
    /// Nil when its files are not on this Mac.
    let figure: KnowledgeMapFigureCard?

    /// A slide as it was last written.
    struct Key: Hashable {
        let id: String
        let updatedAt: Date

        init(_ slide: Slide) {
            id = slide.id
            updatedAt = slide.updatedAt
        }
    }

    /// A slide's card, read from its files off the main actor.
    static func figure(of slide: Slide) async -> KnowledgeMapFigureCard? {
        await Task.detached(priority: .userInitiated) {
            let folder = URL(fileURLWithPath: StorageService.libraryRootPath, isDirectory: true)
                .appendingPathComponent("Artifacts", isDirectory: true)
                .appendingPathComponent(slide.id, isDirectory: true)
                .appendingPathComponent(KnowledgeStore.localSiteFolderName, isDirectory: true)
            guard let html = FileManager.default.contents(atPath: folder.appendingPathComponent(SiteFilePath.entryFile).path)
                .flatMap({ String(data: $0, encoding: .utf8) }) else { return nil }
            var card: KnowledgeMapFigureCard
            if slide.isCard {
                card = KnowledgeMapFigureCard(
                    artifactID: slide.id, siteID: slide.id.lowercased(), siteTitle: Slide.kindName,
                    revision: Int(slide.updatedAt.timeIntervalSince1970), page: SiteFilePath.entryFile,
                    figureID: KnowledgeMap.wholePageFigureID, question: slide.title, recalls: false
                )
            } else {
                guard let mark = try? SlidePage.slide(inHTML: html) else { return nil }
                card = KnowledgeMapFigureCard(slide, mark: mark)
            }
            card.contentStamp = SiteRecallFigures.contentStamps(inSite: folder, pages: [SiteFilePath.entryFile])[SiteFilePath.entryFile]
            return card
        }.value
    }
}

/// The pictures of the slides read lately: the small ones of the lists, and a
/// few large, the slide on a deck's stage and those beside it.
@MainActor
enum LibraryDeckPictures {
    /// How long a slide takes to show: `SLIDE_CHOSEN` says whether a picture
    /// was there at once, `SLIDE_PAGE_DRAWN` when its own page took over.
    static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? ForeverLMRuntimeIdentity.keychainService, category: "Slides")

    private static let small = cache(of: 300), large = cache(of: 8)

    private static func cache(of count: Int) -> NSCache<NSString, NSImage> {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = count
        return cache
    }

    private static func key(_ slide: Slide) -> NSString { "\(slide.id)|\(slide.updatedAt.timeIntervalSince1970)" as NSString }

    static func small(_ slide: Slide) -> NSImage? { small.object(forKey: key(slide)) }
    static func keepSmall(_ image: NSImage, of slide: Slide) { small.setObject(image, forKey: key(slide)) }

    /// The best picture there is without waiting.
    static func now(_ slide: Slide) -> NSImage? { large.object(forKey: key(slide)) ?? small(slide) }

    static func known(_ slide: Slide) -> String {
        large.object(forKey: key(slide)) != nil ? "large" : small(slide) != nil ? "small" : "none"
    }

    /// The slide's photograph whole; nil when there is none yet and `makes` is
    /// false, or it cannot be made.
    @discardableResult
    static func prepare(_ slide: Slide, makes: Bool = true) async -> NSImage? {
        if let ready = large.object(forKey: key(slide)) { return ready }
        guard let figure = await LibraryDeckCard.figure(of: slide), !Task.isCancelled else { return nil }
        let pictures = KnowledgeMapFigurePictures.shared, width = KnowledgeMapFigureFiles.wholeWidth
        let image = makes ? await pictures.smallPicture(for: figure, width: width) : await pictures.keptPicture(for: figure, width: width)
        if let image { large.setObject(image, forKey: key(slide)) }
        return image
    }

    /// The same photograph as a JPEG file's bytes, for a page or a model.
    static func jpeg(of slide: Slide) async -> Data? {
        guard let figure = await LibraryDeckCard.figure(of: slide) else { return nil }
        return await jpeg(of: figure)
    }

    /// The card and the photograph of each of `slides`, in their order, a few
    /// at once; `progress` is told how many are done.
    static func drawn(_ slides: [Slide], progress: (Int) -> Void) async -> [(figure: KnowledgeMapFigureCard?, picture: Data?)] {
        var drawn = [(figure: KnowledgeMapFigureCard?, picture: Data?)](repeating: (nil, nil), count: slides.count)
        await withTaskGroup(of: (Int, KnowledgeMapFigureCard?, Data?).self) { group in
            var next = 0, done = 0
            func start() {
                guard next < slides.count else { return }
                let index = next, slide = slides[next]
                next += 1
                group.addTask { @MainActor in
                    guard let figure = await LibraryDeckCard.figure(of: slide) else { return (index, nil, nil) }
                    return (index, figure, await jpeg(of: figure))
                }
            }
            for _ in 0..<3 { start() }
            while let (index, figure, picture) = await group.next() {
                drawn[index] = (figure, picture)
                done += 1
                progress(done)
                start()
            }
        }
        return drawn
    }

    private static func jpeg(of figure: KnowledgeMapFigureCard) async -> Data? {
        let pictures = KnowledgeMapFigurePictures.shared, width = KnowledgeMapFigureFiles.wholeWidth
        if let kept = await pictures.readyPictures(for: [figure], width: width)[figure.ref] { return kept.jpeg }
        guard let image = await pictures.smallPicture(for: figure, width: width) else { return nil }
        if let kept = await pictures.readyPictures(for: [figure], width: width)[figure.ref] { return kept.jpeg }
        // Not kept: the disk is full.
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil).flatMap {
            KnowledgeMapFigureFiles.jpeg(of: $0, quality: 0.9, size: image.size)
        }
    }
}

/// A slide's picture where its page will be drawn (deck-stage.html): as large
/// as fits, in the middle, with the same corners.
struct LibraryDeckStagePicture: View {
    let slide: Slide
    var behind = Color(nsColor: .textBackgroundColor)
    /// The large picture, once read, and the slide it is of.
    @State private var read: (key: LibraryDeckCard.Key, image: NSImage)?

    var body: some View {
        let key = LibraryDeckCard.Key(slide)
        GeometryReader { space in
            if let image = read.flatMap({ $0.key == key ? $0.image : nil }) ?? LibraryDeckPictures.now(slide),
               image.size.width > 0, image.size.height > 0 {
                let scale = min(space.size.width / image.size.width, space.size.height / image.size.height)
                let width = image.size.width * scale
                // Over the slide before, which is still up.
                behind
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: width, height: image.size.height * scale)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10 * width / 1104))
                    .position(x: space.size.width / 2, y: space.size.height / 2)
            }
        }
        .task(id: key) {
            // The page itself is on its way: only a picture made before helps.
            guard let image = await LibraryDeckPictures.prepare(slide, makes: false), !Task.isCancelled else { return }
            read = (key, image)
        }
    }
}

/// A slide's picture, small. The one before it stays up until a changed slide's
/// is made.
struct LibraryDeckThumb: View {
    let slide: Slide
    @State private var image: NSImage?

    var body: some View {
        Rectangle()
            .fill(Color.secondary.opacity(0.08))
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay {
                if let image = image ?? LibraryDeckPictures.small(slide) {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .task(id: LibraryDeckCard.Key(slide)) {
                if let ready = LibraryDeckPictures.small(slide) {
                    image = ready
                    return
                }
                guard let figure = await LibraryDeckCard.figure(of: slide), !Task.isCancelled else { return }
                let pictures = KnowledgeMapFigurePictures.shared
                // The one from before its sources were written on it, until the new one is made.
                if image == nil, await pictures.keptPicture(for: figure, width: 480) == nil,
                   let earlier = await pictures.keptPicture(for: figure, width: 480, earlier: true), !Task.isCancelled { image = earlier }
                guard let made = await pictures.smallPicture(for: figure) else { return }
                LibraryDeckPictures.keepSmall(made, of: slide)
                if !Task.isCancelled { image = made }
            }
    }
}

/// A deck's picture in the Space: its book's cover, or its first slide.
struct LibraryDeckCover: View {
    @Environment(StudioViewModel.self) private var vm
    let deck: LibraryDeck

    var body: some View {
        if let path = deck.bookID(titles: vm.bookTitles).flatMap({ vm.bookCoverPaths[$0] }) {
            LibraryDeckBookCover(path: path) { slide }
                .id(path)
        } else {
            slide
        }
    }

    @ViewBuilder
    private var slide: some View {
        if let first = vm.firstSlide(ofDeck: deck) {
            LibraryDeckThumb(slide: first)
        } else {
            Image(systemName: Slide.symbolName)
                .font(.title2)
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// A book's cover, whole and upright in the middle of a deck's wide picture;
/// `other` when its file is not on this Mac.
private struct LibraryDeckBookCover<Other: View>: View {
    let path: String
    @ViewBuilder let other: Other
    @State private var cover: NSImage?
    @State private var isMissing = false

    /// The largest it is drawn, whatever the tile's size.
    private static var size: CGSize { CGSize(width: 200, height: 260) }

    var body: some View {
        Group {
            if let cover = cover ?? BookCoverThumbnail.cachedImage(of: path, size: Self.size) {
                GeometryReader { space in
                    Image(nsImage: cover)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                        }
                        .padding(.vertical, space.size.height * 0.07)
                        .frame(width: space.size.width, height: space.size.height)
                }
                .background(Color.secondary.opacity(0.08))
            } else if isMissing {
                other
            } else {
                Color.secondary.opacity(0.08)
            }
        }
        .task { await read() }
        // The cover came from iCloud at the path it already had.
        .onReceive(NotificationCenter.default.publisher(for: .syncedArtworkDidInstall)) { _ in
            guard cover == nil else { return }
            Task { await read() }
        }
    }

    private func read() async {
        cover = await BookCoverThumbnail.image(of: path, size: Self.size)
        isMissing = cover == nil
    }
}

// MARK: - Dragging a slide in the list

struct LibraryDeckDrop: Equatable {
    enum Place { case before, under, after }
    /// Nil for the end of the deck; a slide, or a section's header (`section`).
    let rowID: String?
    let place: Place

    static let sectionPrefix = "section:"
    static func section(_ id: String) -> String { sectionPrefix + id }
}

@MainActor
enum LibraryDeckDrag {
    /// Slides on their way, each with what is under it, and the deck they are from.
    struct Slides: Equatable {
        let entries: [LibraryDeck.Entry]
        let deckID: String
    }

    /// The ones picked up last, which a row reads before the drop is made.
    private static var picked: Slides?

    /// Slides are picked up, in a deck's list or off its stage.
    static func begin(_ entries: [LibraryDeck.Entry], ofDeck deckID: String) {
        picked = Slides(entries: entries, deckID: deckID)
        LibraryDeckDragScroll.follow()
    }

    /// The slides a drag carries; nil for any other drag.
    static func slides(on pasteboard: NSPasteboard) -> Slides? {
        if let picked, pasteboard.availableType(from: [.init(UTType.deckSlide.identifier)]) != nil { return picked }
        guard case .slide(let id, let deckID)? = StudioItemDragPayload.destination(on: pasteboard, takesContent: false) else { return nil }
        let slideID = id.lowercased()
        if let picked, picked.deckID == deckID, picked.entries.contains(where: { $0.slideID == slideID }) { return picked }
        return Slides(entries: [.init(slideID)], deckID: deckID)
    }

    /// The drag of `slideID`, picked up in the list with the rest of `entries`.
    static func provider(_ slideID: String, ofDeck deckID: String, with entries: [LibraryDeck.Entry] = []) -> NSItemProvider {
        begin(entries.isEmpty ? [.init(slideID)] : entries, ofDeck: deckID)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.deckSlide.identifier, visibility: .ownProcess) { completion in
            completion(Data(slideID.utf8), nil)
            return nil
        }
        // Dropped on another pane or another window, it opens there.
        return StudioItemDragPayload.carry(.slide(slideID, deckID: deckID), on: provider)
    }
}

/// Where the dragged slide would go: a line before or after a slide, a ring
/// around the one it goes under.
private struct LibraryDeckDropMark: View {
    let place: LibraryDeckDrop.Place?

    var body: some View {
        switch place {
        case nil: EmptyView()
        case .under:
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Color.accentColor, lineWidth: 2)
                .allowsHitTesting(false)
        case .before, .after:
            Capsule()
                .fill(Color.accentColor)
                .frame(height: 3)
                .padding(.leading, 20)
                .frame(maxHeight: .infinity, alignment: place == .before ? .top : .bottom)
                .allowsHitTesting(false)
        }
    }
}

/// Where slides can be let go in a deck's list: behind a row, or behind the
/// whole list, for its end.
private struct LibraryDeckDropTarget: NSViewRepresentable {
    let deckID: String
    /// Nil for the end of the deck.
    let rowID: String?
    /// The height of the row.
    var height: CGFloat = 0
    let isAllowed: Bool
    @Binding var drop: LibraryDeckDrop?
    let move: (LibraryDeckDrag.Slides, LibraryDeckDrop) -> Void

    func makeNSView(context: Context) -> StudioPaneInnerDropView {
        let view = StudioPaneInnerDropView()
        update(view, context: context)
        return view
    }

    func updateNSView(_ view: StudioPaneInnerDropView, context: Context) { update(view, context: context) }

    private func update(_ view: StudioPaneInnerDropView, context: Context) {
        StudioKeptPaneTabs.apply(isShown: context.environment.studioPaneTabIsShown, to: view)
        view.isActive = isAllowed
        view.hover = { [weak view] sender, y in
            guard let slides = LibraryDeckDrag.slides(on: sender.draggingPasteboard) else { return nil }
            let isOwn = slides.deckID == deckID
            guard let place = spot(at: y, in: view?.bounds.height ?? 0),
                  !(isOwn && rowID.map { id in slides.entries.contains { $0.slideID == id } } == true) else {
                if drop != nil { drop = nil }
                return []
            }
            if drop != place { drop = place }
            // Out of another deck it is added: it stays there too.
            let mask = sender.draggingSourceOperationMask
            let wanted: [NSDragOperation] = isOwn ? [.move, .copy] : [.copy, .move]
            return wanted.first { mask.contains($0) } ?? .generic
        }
        view.leave = { if drop?.rowID == rowID { drop = nil } }
        view.drop = { [weak view] sender, y in
            guard let slides = LibraryDeckDrag.slides(on: sender.draggingPasteboard),
                  let place = spot(at: y, in: view?.bounds.height ?? 0) else { return false }
            StudioDragVisibility.shared.endSoon()
            move(slides, place)
            return true
        }
    }

    private func spot(at y: CGFloat, in whole: CGFloat) -> LibraryDeckDrop? {
        guard let rowID else { return LibraryDeckDrop(rowID: nil, place: .after) }
        if rowID.hasPrefix(LibraryDeckDrop.sectionPrefix) { return LibraryDeckDrop(rowID: rowID, place: .under) }
        let at = (y - (whole - height)) / max(height, 1)
        // Mostly between slides, as a drag in a list is for; its middle puts it under this one.
        return LibraryDeckDrop(rowID: rowID, place: at < 0.36 ? .before : at > 0.64 ? .after : .under)
    }
}

/// In the list's scrolled content: while a slide is dragged near the top or the
/// foot of the list, the list goes on that way, so a slide reaches any place in
/// a long deck.
private struct LibraryDeckDragScroll: NSViewRepresentable {
    func makeNSView(context: Context) -> Anchor {
        let view = Anchor()
        Self.anchors.add(view)
        return view
    }

    func updateNSView(_ nsView: Anchor, context: Context) {}

    final class Anchor: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    private static let anchors = NSHashTable<Anchor>.weakObjects()
    private static var timer: Timer?
    /// How near the edge, and how far a step goes at the edge itself.
    private static let edge: CGFloat = 48, step: CGFloat = 14

    /// From the moment a slide is picked up until the mouse button is let go.
    static func follow() {
        timer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { timer in
            MainActor.assumeIsolated {
                guard NSEvent.pressedMouseButtons & 1 != 0 else {
                    timer.invalidate()
                    return
                }
                for anchor in anchors.allObjects { scroll(anchor) }
            }
        }
        self.timer = timer
        // Also in the mode a drag runs the run loop in.
        RunLoop.main.add(timer, forMode: .common)
    }

    private static func scroll(_ anchor: Anchor) {
        guard let window = anchor.window, !anchor.isHiddenOrHasHiddenAncestor,
              let scroller = anchor.enclosingScrollView, let content = scroller.documentView else { return }
        let point = scroller.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        guard scroller.bounds.contains(point) else { return }
        let fromTop = scroller.isFlipped ? point.y : scroller.bounds.height - point.y
        let fromFoot = scroller.bounds.height - fromTop
        let near = min(fromTop, fromFoot)
        guard near < edge else { return }
        let down = (fromFoot < fromTop ? 1 : -1) * step * (1 - near / edge)
        let clip = scroller.contentView
        var bounds = clip.bounds
        bounds.origin.y += content.isFlipped ? down : -down
        let to = clip.constrainBoundsRect(bounds).origin
        guard to != clip.bounds.origin else { return }
        clip.scroll(to: to)
        scroller.reflectScrolledClipView(clip)
    }
}

// MARK: - A deck's menu

/// A deck's menu, on its row in the sidebar, its card and its own page.
struct LibraryDeckMenuItems: View {
    @Environment(StudioViewModel.self) private var vm
    let deck: LibraryDeck
    /// Shows it; nil where it is already showing (its own page).
    var onOpen: (() -> Void)?
    let onRename: () -> Void

    var body: some View {
        if deck.isTrashed {
            Button("Restore", systemImage: "arrow.uturn.backward") { vm.restoreLibraryDecks([deck.id]) }
        } else {
            if let onOpen {
                Button("Open", action: onOpen)
            }
            OtherWindowMenuItem(.deck(deck.id))
            Divider()
            Button("Rename…", systemImage: "pencil", action: onRename)
            let pinned = vm.isPagePinned(deck.id)
            Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin") {
                vm.setPagePinned(deck.id, pinned: !pinned)
            }
            PageSpaceMenu(itemIDs: [deck.id])
            Divider()
            SlideExportMenu { vm.exportLibraryDeck(deck, as: $0) }
            Divider()
            Button("Move to Trash", systemImage: "trash", role: .destructive) {
                vm.moveLibraryDecksToTrash([deck.id])
            }
        }
    }
}

/// **Rename Deck**: the name field over whatever asked, filled with the
/// deck's name.
private struct LibraryDeckRenameAlert: ViewModifier {
    @Environment(StudioViewModel.self) private var vm
    @Binding var deck: LibraryDeck?
    @State private var draft = ""

    func body(content: Content) -> some View {
        content
            .alert(
                "Rename Deck",
                isPresented: Binding(get: { deck != nil }, set: { if !$0 { deck = nil } }),
                presenting: deck
            ) { deck in
                TextField("Name", text: $draft)
                Button("Cancel", role: .cancel) {}
                Button("Rename") { vm.renameLibraryDeck(deck.id, to: draft) }
                    .disabled(LibraryDecks.cleanedName(draft) == nil)
            }
            .onChange(of: deck?.id, initial: true) { _, _ in
                if let deck { draft = deck.name }
            }
    }
}

extension View {
    func libraryDeckRenameAlert(_ deck: Binding<LibraryDeck?>) -> some View {
        modifier(LibraryDeckRenameAlert(deck: deck))
    }
}

// MARK: - The talk slides are from

/// A deck's or a slide's own link to its talk, in its menu.
private struct SlideTalkMenuItems: View {
    @Environment(StudioViewModel.self) private var vm
    let id: String
    let open: (URL) -> Void
    let link: () -> Void

    var body: some View {
        if let talk = vm.slideTalks.url(of: id) {
            Button("Open Talk", systemImage: "play.rectangle") { open(talk) }
            Button("Change Talk…", systemImage: "link", action: link)
            Button("Remove Link to Talk", systemImage: "minus.circle") { vm.setSlideTalk(nil, of: id) }
        } else {
            Button("Link to Talk…", systemImage: "link", action: link)
        }
    }
}

/// The deck or slide a talk is being chosen for.
struct SlideTalkAsk: Identifiable {
    let id: String
    let name: String
}

/// **Link to Talk…**: a talk of the library by its title, or any address on the
/// web, pasted into the same field.
private struct SlideTalkSheet: View {
    @Environment(StudioViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    let ask: SlideTalkAsk
    @State private var text = ""
    @State private var rows: [ArtifactSourcePickerRow] = []
    @FocusState private var isTyping: Bool

    /// What a talk can be in the library.
    private static let kinds: [ArtifactSourcePickerFilter] = [.video, .podcast, .meeting, .course]

    private var webAddress: String? { SlideTalks.webAddress(text.trimmingCharacters(in: .whitespacesAndNewlines)) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: StudioDesign.Spacing.small) {
                Text("Link to Talk")
                    .font(.headline)
                Text(ask.name)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                TextField("Search your talks, or paste a link", text: $text)
                    .textFieldStyle(.roundedBorder)
                    .focused($isTyping)
                    .onSubmit { if let webAddress { choose(webAddress) } }
                    .accessibilityIdentifier("slideTalk.search")
            }
            .padding(StudioDesign.Spacing.large)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if let webAddress {
                        row(title: vm.slideTalkAddress(webAddress).flatMap { URL(string: $0) }.flatMap { vm.slideTalkTitle($0) } ?? webAddress, subtitle: "Link to this address") {
                            Image(systemName: "link")
                                .foregroundStyle(.secondary)
                                .frame(width: 34, height: 34)
                        } action: { choose(webAddress) }
                    } else {
                        ForEach(rows) { source in
                            row(title: source.title, subtitle: source.subtitle) {
                                if let article = vm.articlesById[source.sourceID] {
                                    SourceThumbnail(source: article, size: 34, bookCoverPath: nil)
                                }
                            } action: { choose(source.sourceID) }
                        }
                    }
                }
                .padding(StudioDesign.Spacing.small)
            }
            .overlay {
                if webAddress == nil, rows.isEmpty, !text.isEmpty {
                    Text("No talk in your library has that title.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(StudioDesign.Spacing.medium)
        }
        .frame(width: 460, height: 480)
        .onAppear { isTyping = true }
        .task(id: text) {
            let query = text
            let index = await vm.artifactSourcePickerIndex()
            let found = await Task.detached(priority: .userInitiated) {
                index.rows(matching: query).filter { row in
                    row.bookID == nil && Self.kinds.contains { $0.includes(sourceType: row.sourceType) }
                }
            }.value
            if !Task.isCancelled { rows = found }
        }
    }

    private func row(
        title: String, subtitle: String, @ViewBuilder picture: () -> some View, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: StudioDesign.Spacing.small) {
                picture()
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, StudioDesign.Spacing.small)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .buttonStyle(.hoverWash(inset: 0))
    }

    private func choose(_ talk: String) {
        guard let address = vm.slideTalkAddress(talk) else { return }
        vm.setSlideTalk(address, of: ask.id)
        dismiss()
    }
}

/// A talk's slides in the Reader's ⋯: the decks and slides linked to it, opened
/// beside it. Nothing for a talk that has none.
struct TalkSlidesMenuItems: View {
    @Environment(StudioViewModel.self) private var vm
    let article: StudioArticle
    let windowState: StudioWindowState?

    var body: some View {
        let slides = vm.slidesOfTalk(article.id)
        if let only = slides.first, slides.count == 1 {
            Button("Open Slides of This Talk", systemImage: Slide.symbolName) { open(only.id) }
        } else if !slides.isEmpty {
            Menu("Slides of This Talk", systemImage: Slide.symbolName) {
                ForEach(slides, id: \.id) { item in
                    Button(item.name) { open(item.id) }
                }
            }
        }
    }

    private func open(_ id: String) {
        vm.showSlideOrDeck(id, in: windowState, beside: .reader)
    }
}
#endif
