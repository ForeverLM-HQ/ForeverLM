// Part of ReviewSessionManager: code, browser and web search tools.

import Foundation

extension ReviewSessionManager {
    /// Run the chat's `run_code` tool: the script on the Mac, then every
    /// picture it saved stored in the image store, so the answer can show it
    /// with the same Markdown line a drawn picture uses.
    func runCodeTool(arguments: [String: Any]) async -> AppToolResult {
        guard let codeRunner else {
            return AppToolResult(text: "Error: Code cannot be run in this chat.", isError: true)
        }
        let request: ChatCode.Request
        do {
            request = try ChatCode.parse(arguments)
        } catch {
            return AppToolResult(text: "Error: \(error.localizedDescription)", isError: true)
        }
        let outcome = await codeRunner.run(request, sessionKey: sessionID ?? codeFallbackKey)
        let (lines, unstored) = await storeCodePictures(outcome.files, summary: request.summary)
        let formatted = ChatCode.modelText(for: outcome, request: request, pictureLines: lines, unstored: unstored)
        return AppToolResult(text: formatted.text, isError: formatted.isError)
    }

    /// Run one of the chat's local computer tools (`ChatLocalComputer`): a
    /// folder, a file, a search, git or the GitHub CLI on the learner's Mac.
    func runLocalComputerTool(name: String, arguments: [String: Any]) async -> AppToolResult {
        guard let localComputer else {
            return AppToolResult(text: "Error: This chat cannot read the learner's computer.", isError: true)
        }
        if name == ChatLocalComputer.sourcePDFTool {
            return await findSourcePDF(arguments: arguments)
        }
        let request: ChatLocalComputer.Request
        do {
            request = try ChatLocalComputer.parse(toolName: name, arguments: arguments)
        } catch {
            return AppToolResult(text: "Error: \(error.localizedDescription)", isError: true)
        }
        if let kind = request.approvalKind {
            // Checked whether or not the learner is asked: this also refuses a
            // credential file and an edit that cannot apply.
            let approval: ChatLocalComputer.Approval?
            do {
                approval = try ChatLocalComputer.approval(for: request)
            } catch {
                return AppToolResult(text: "Error: \(error.localizedDescription)", isError: true)
            }
            let key = sessionID ?? codeFallbackKey
            if let approval, !ChatLocalComputer.skipsApprovals, localApprovalGrants[key]?.contains(kind) != true {
                switch await awaitLocalApproval(approval) {
                case .deny:
                    return AppToolResult(
                        text: nextFollowUpCanJoinTurn
                            ? ChatLocalComputer.supersededMessage(kind)
                            : ChatLocalComputer.declinedMessage(kind),
                        isError: true
                    )
                case .allowForChat:
                    localApprovalGrants[key, default: []].insert(kind)
                case .allowOnce:
                    break
                }
            }
            if Task.isCancelled {
                return AppToolResult(text: "Error: The chat was stopped before this ran.", isError: true)
            }
        }
        let outcome = await localComputer.run(request)
        return AppToolResult(text: outcome.text, isError: outcome.isError)
    }

    /// `find_source_pdf`: where a library source's PDF is on this Mac.
    private func findSourcePDF(arguments: [String: Any]) async -> AppToolResult {
        let requestedID = ((arguments["source_id"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requestedID.isEmpty else {
            return AppToolResult(text: "Error: find_source_pdf needs a source_id, from the attached catalog or a search result.", isError: true)
        }
        guard let article = await librarySourceArticle(forRequestedID: requestedID) else {
            return AppToolResult(text: Self.sourceNotInLibraryMessage(requestedID), isError: true)
        }
        // Off the main actor: resolving the path looks at the disk.
        guard let path = await Task.detached(operation: { article.resolvedPDFPath }).value else {
            return AppToolResult(text: "Error: \"\(article.title)\" has no PDF on this Mac. Its text is still there to read with the source tools.", isError: true)
        }
        return AppToolResult(text: path, isError: false)
    }

    /// Shows the card and waits for the learner's answer. Stopping the reply
    /// answers Deny, so a stopped chat never leaves a change waiting.
    private func awaitLocalApproval(_ approval: ChatLocalComputer.Approval) async -> ChatLocalComputer.ApprovalAnswer {
        // A message the learner has sent is read first (`enqueueFollowUp`).
        if Task.isCancelled || nextFollowUpCanJoinTurn { return .deny }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ChatLocalComputer.ApprovalAnswer, Never>) in
                localApprovalContinuation?.resume(returning: .deny)
                localApprovalContinuation = continuation
                pendingLocalApproval = approval
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.answerLocalApproval(.deny) }
        }
    }

    /// The learner's answer on the card (or Deny, when the reply is stopped).
    func answerLocalApproval(_ answer: ChatLocalComputer.ApprovalAnswer) {
        guard let continuation = localApprovalContinuation else {
            pendingLocalApproval = nil
            return
        }
        localApprovalContinuation = nil
        pendingLocalApproval = nil
        continuation.resume(returning: answer)
    }

    /// Keeps the pictures a script saved, off the main actor. A script that
    /// rewrites one file on every call stores a new image each time: the
    /// answer shows the one from this run.
    private func storeCodePictures(_ files: [ChatCode.OutputFile], summary: String?) async -> (lines: [String], unstored: [String]) {
        let pictures = files.filter(\.isPicture)
        guard !pictures.isEmpty else { return ([], []) }
        let notebookID = madeThingNotebookID
        let prompt = summary.map { "Made by a Python script: \($0)" } ?? "Made by a Python script run in a chat"
        return await Task.detached(priority: .userInitiated) {
            var lines: [String] = []
            var unstored: [String] = []
            for file in pictures.prefix(ChatCode.maxImagesPerRun) {
                guard file.byteCount <= ChatCode.maxImageBytes else {
                    unstored.append("\(file.name) is \(ChatCode.byteDescription(file.byteCount)), over the \(ChatCode.byteDescription(ChatCode.maxImageBytes)) a picture may be")
                    continue
                }
                guard let data = try? Data(contentsOf: URL(fileURLWithPath: file.path)),
                      let mediaType = GeneratedImageStore.mediaType(of: data) else {
                    unstored.append("\(file.name) is not an image this Mac can read")
                    continue
                }
                let base = ((file.name as NSString).lastPathComponent as NSString).deletingPathExtension
                    .replacingOccurrences(of: "_", with: " ")
                    .replacingOccurrences(of: "-", with: " ")
                do {
                    let stored = try GeneratedImageStore.store(
                        GeneratedImage(data: data, mediaType: mediaType),
                        origin: .saved,
                        text: prompt,
                        title: GeneratedImageStore.cleanTitle(base),
                        model: "Python",
                        revising: nil,
                        notebookID: notebookID
                    )
                    guard let reference = stored.reference else {
                        unstored.append("\(file.name) could not be recorded")
                        continue
                    }
                    lines.append(reference.markdown(alt: base.isEmpty ? "Chart" : base))
                } catch {
                    unstored.append("\(file.name): \(error.localizedDescription)")
                }
            }
            if pictures.count > ChatCode.maxImagesPerRun {
                unstored.append("\(pictures.count - ChatCode.maxImagesPerRun) more pictures past the limit of \(ChatCode.maxImagesPerRun) a run")
            }
            return (lines, unstored)
        }.value
    }

    /// Puts the script above its output on the row, so the learner can open
    /// the step and read what ran, as in ChatGPT's code tool.
    func showCodeOnActivity(_ id: UUID, arguments: [String: Any], result: AppToolResult) {
        guard let index = chatMessages.firstIndex(where: { $0.id == id }),
              var activity = chatMessages[index].toolActivity,
              let code = (arguments["code"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !code.isEmpty else { return }
        let shownCode = code.count > 1_500 ? String(code.prefix(1_500)) + "\n…" : code
        let output = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        activity.resultPreview = "\(shownCode)\n\n— Output —\n\(output.prefix(1_500))"
        chatMessages[index].toolActivity = activity
    }

    /// Put a picture of the Browser tab on a running or finished browser row.
    func updateToolActivityPreview(_ id: UUID, image: Data) {
        guard let index = chatMessages.firstIndex(where: { $0.id == id }),
              var activity = chatMessages[index].toolActivity else { return }
        activity.previewImage = image
        chatMessages[index].toolActivity = activity
    }

    /// Run one `browser_*` tool through the app's Browser. The page is
    /// pictured for the learner's row as soon as it settles; a screenshot goes
    /// to the model only when the selected model reads images, and is named
    /// in the text otherwise so the model knows what the learner was shown.
    func runBrowserTool(
        name: String,
        arguments: [String: Any],
        activityID: UUID,
        config: AITaskConfig
    ) async -> ChatBrowserToolOutcome {
        guard let browserAgent else {
            return ChatBrowserToolOutcome(text: "Error: The Browser is not available in this chat.", isError: true)
        }
        var outcome = await browserAgent.run(tool: name, arguments: arguments) { [weak self] preview in
            self?.updateToolActivityPreview(activityID, image: preview)
        }
        if outcome.screenshot != nil,
           KeychainService.modelSupportsVision(provider: config.provider, model: config.model) == false {
            outcome.screenshot = nil
            outcome.text += "\n\nThe selected model reads text only, so the screenshot is shown to the learner but not to you; describe the page from browser_read_page instead of guessing at the picture."
        }
        return outcome
    }

    /// Run the chat's `fetch_web_page` tool: the page's text for the model and,
    /// on success, a citation for the reply's Web sources list.
    func fetchWebPage(arguments: [String: Any]) async -> (result: AppToolResult, citation: AIWebCitation?) {
        let rawURL = (arguments["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !rawURL.isEmpty else {
            return (AppToolResult(text: "Error: fetch_web_page requires a url.", isError: true), nil)
        }
        let offset: Int
        if let number = arguments["offset"] as? NSNumber {
            offset = max(0, number.intValue)
        } else if let text = arguments["offset"] as? String, let parsed = Int(text) {
            offset = max(0, parsed)
        } else {
            offset = 0
        }
        do {
            let page = try await WebPageReader.read(rawURL)
            return (
                AppToolResult(text: WebPageReader.toolResult(for: page, offset: offset), isError: false),
                AIWebCitation(url: page.url, title: page.title)
            )
        } catch {
            let reason = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return (
                AppToolResult(
                    text: "Error: Could not read \(rawURL). \(reason) Do not describe this page's content; find the information on another page or say it could not be read.",
                    isError: true
                ),
                nil
            )
        }
    }

    /// Record one round's web-search results: fold the citations into the
    /// turn's list and, when the provider searched, add a "Searched the web"
    /// row so the search is as visible in the transcript as a library lookup.
    /// The provider's search runs server-side, so the queries themselves are
    /// not available; the pages it returned are what the row can show.
    func recordWebSearchResults(
        _ found: [AIWebCitation],
        into turnCitations: inout [AIWebCitation],
        before anchorMessageID: UUID
    ) {
        let before = turnCitations.count
        turnCitations = Self.mergingWebCitations(turnCitations, adding: found)
        guard !found.isEmpty else { return }
        // Pages, not URLs: a round that returned the same paper under a second
        // publisher's link added nothing the learner can keep.
        let added = turnCitations.count - before
        let preview = found.prefix(12).map { citation -> String in
            let title = citation.title.isEmpty ? (URL(string: citation.url)?.host ?? citation.url) : citation.title
            return "• \(title) — \(citation.url)"
        }.joined(separator: "\n")
        let count = added == 0 ? found.count : added
        appendSystemActivity(
            .tool,
            slug: "web_search",
            title: "Searched the web",
            detail: "\(count) page\(count == 1 ? "" : "s")\(added == 0 ? ", all seen before" : "")",
            resultPreview: preview,
            before: anchorMessageID
        )
    }

    /// Fold a round's citations into the turn's list, one row per page. The
    /// existing list is folded too, so a turn that started before this rule
    /// still ends with one row per page.
    static func mergingWebCitations(
        _ existing: [AIWebCitation],
        adding new: [AIWebCitation]
    ) -> [AIWebCitation] {
        AIWebCitation.deduplicated(existing + new)
    }

    /// Rounds of one Deep Research turn that may carry the provider's web tool.
    /// Each round is already bounded by `AIWebSearchDepth.deepResearch`; this
    /// bounds the turn. Forty rounds is what a thorough run over a broad
    /// question takes — a plan, a few dozen search-and-read rounds, the
    /// notes, the report — without letting a loop that never converges buy
    /// search bundles indefinitely. Page reads are app tools and not counted.
    static let deepResearchWebSearchRoundBudget = 40

    /// The heading that introduces the cited-pages list under a web-searched
    /// reply. `splitWebSourcesFooter` finds the list by it, so the two stay in
    /// step.
    static let webSourcesFooterHeading = "**Web sources**"

    /// Most cited pages listed under one reply. The Mac renders the list as
    /// native rows with an Add action, so it is compact even at this size; the
    /// cap is a final guard against citation-heavy answers, not a design target.
    static let webSourcesFooterMaximum = 20

    /// Appends a "Web sources" list of citation links to a reply, in plain
    /// markdown so it persists through the ordinary transcript path and syncs
    /// like any other text. Every cited page is listed, including ones the
    /// reply links inline: the list is the place a learner keeps a page from,
    /// so a page must not disappear from it because the model also linked it
    /// mid-sentence. The stream parser feeds this only output annotations,
    /// never the provider's raw search pool.
    static func appendingWebSourcesFooter(to text: String, citations: [AIWebCitation]) -> String {
        let listed = AIWebCitation.deduplicated(citations).prefix(webSourcesFooterMaximum)
        guard !listed.isEmpty else { return text }
        let lines = listed.enumerated().map { index, citation -> String in
            let fallbackTitle = URL(string: citation.url)?.host ?? citation.url
            let title = citation.title.isEmpty ? fallbackTitle : citation.title
            // Square brackets inside a link label would end it early.
            let safeTitle = title
                .replacingOccurrences(of: "[", with: "(")
                .replacingOccurrences(of: "]", with: ")")
            return "\(index + 1). [\(safeTitle)](\(citation.url))"
        }
        return text + "\n\n\(webSourcesFooterHeading)\n" + lines.joined(separator: "\n")
    }

    /// A markdown link to a web page: its label and its http(s) target. Image
    /// references are not links, and a link whose target holds whitespace or
    /// parentheses is left for the renderer as it is.
    private nonisolated static func webLinkPattern() -> NSRegularExpression {
        try! NSRegularExpression(pattern: #"(?<!!)\[([^\]\n]*)\]\((https?://[^\s()<>]+)\)"#)
    }

    /// The distinct http(s) targets of the markdown links in `text`, in order.
    nonisolated static func webLinkTargets(in text: String) -> [String] {
        var seen = Set<String>()
        var targets: [String] = []
        let range = NSRange(text.startIndex..., in: text)
        for match in webLinkPattern().matches(in: text, range: range) {
            guard let targetRange = Range(match.range(at: 2), in: text) else { continue }
            let target = String(text[targetRange])
            if seen.insert(target).inserted { targets.append(target) }
        }
        return targets
    }

    /// Web links to pages the learner already keeps become library citations:
    /// `[label](https://…)` turns into `[label](foreverlm://source/ID)` when
    /// `sourceID` knows the page, so the chat draws the numbered citation and
    /// source card it draws for any library source, not a bare link out to the
    /// web. A web-searched reply reaches for the page on the web even when the
    /// same page sits in the library; this puts the citation where the learner's
    /// copy is. Links the lookup does not know are left as they are, and so is
    /// the Web sources footer, which stays the place a page is kept from —
    /// apply this to the body before the footer goes on.
    nonisolated static func linkingLibrarySources(in text: String, sourceID: (String) -> String?) -> String {
        let range = NSRange(text.startIndex..., in: text)
        let matches = webLinkPattern().matches(in: text, range: range)
        guard !matches.isEmpty else { return text }
        var result = text
        for match in matches.reversed() {
            guard let targetRange = Range(match.range(at: 2), in: result),
                  let id = sourceID(String(result[targetRange])),
                  !id.isEmpty else { continue }
            result.replaceSubrange(targetRange, with: "foreverlm://source/\(id)")
        }
        return result
    }

    /// `linkingLibrarySources(in:sourceID:)` against the library: a page counts
    /// when an active source has its normalized URL, or, for a paper, when the
    /// library holds that paper under another address — its DOI, arXiv id or
    /// journal article id (`librarySourceIDs(forReferenceURLs:)`). A reply
    /// cites a paper's journal page while the library keeps it under doi.org
    /// or PMC; matched only by address, the same paper read as two citations,
    /// the library's chip and the web page's (product owner, 2026-11-26: "both
    /// 10 and 2 ... point to the same paper; why?").
    func linkingLibrarySources(in text: String) async -> String {
        let targets = Self.webLinkTargets(in: text)
        guard !targets.isEmpty else { return text }
        var ids: [String: String] = [:]
        for target in targets {
            if let record = await storage.sourceRecordByNormalizedURL(URLNormalizer.normalize(target)),
               record.status == .active {
                ids[target] = record.id
            }
        }
        let unmatched = targets.filter { ids[$0] == nil }
        if !unmatched.isEmpty {
            ids.merge(await storage.librarySourceIDs(forReferenceURLs: unmatched)) { held, _ in held }
        }
        guard !ids.isEmpty else { return text }
        return Self.linkingLibrarySources(in: text) { ids[$0] }
    }

    /// The app's own lookup of a web address in the library (the Mac's
    /// `StudioViewModel.librarySourceID(forURL:)`: address, then DOI), set once
    /// by the app's view model. A reply saved before its web links were
    /// matched to the library — or matched only by address — still shows a
    /// paper the learner keeps as that paper's citation, not as a second chip
    /// for its web page. Nil leaves replies as they were saved.
    static var librarySourceIDForWebAddress: (@MainActor (String) -> String?)?

    /// The app's own lookup of a printed id (`StudioViewModel.recordName(forID:)`),
    /// set once by the app's view model. Nil knows no id.
    static var recordNameForID: (@MainActor (String) -> ChatRecordName?)?

    /// A reply about to be shown, with each UUID it printed as the title of
    /// what it names, linked, or gone (`ChatRecordIDLinks`).
    static func linkingRecordIDsForDisplay(_ text: String) -> String {
        ChatRecordIDLinks.linking(text) { recordNameForID?($0) }
    }

    /// `linkingLibrarySources(in:sourceID:)` for a reply about to be shown,
    /// against `librarySourceIDForWebAddress`. The Web sources footer is left
    /// alone: it stays the list a page is kept from, and its parser reads only
    /// web addresses. Cheap when a reply links no web page, which is most.
    static func linkingLibraryHeldWebPagesForDisplay(_ text: String) -> String {
        guard let lookup = librarySourceIDForWebAddress else { return text }
        return linkingLibraryHeldWebPages(in: text, lookup: lookup)
    }

    /// The display pass against any lookup: the reply's body linked, the Web
    /// sources footer as it was.
    static func linkingLibraryHeldWebPages(in text: String, lookup: (String) -> String?) -> String {
        guard text.contains("](http") else { return text }
        let footer = text.range(of: "\n\n\(webSourcesFooterHeading)\n", options: .backwards)
        let body = footer.map { String(text[..<$0.lowerBound]) } ?? text
        var ids: [String: String] = [:]
        for target in webLinkTargets(in: body) {
            if let id = lookup(target) { ids[target] = id }
        }
        guard !ids.isEmpty else { return text }
        let linked = linkingLibrarySources(in: body) { ids[$0] }
        guard linked != body else { return text }
        return linked + (footer.map { String(text[$0.lowerBound...]) } ?? "")
    }

    /// The inverse of `appendingWebSourcesFooter`: the reply body without the
    /// footer, and the cited pages the footer listed. Replies without a footer
    /// come back whole with no citations, so a caller can always render the
    /// body and decide separately whether there is a list to show.
    ///
    /// The footer is recognised only at the end of the reply — a heading and
    /// then nothing but numbered markdown links — so a reply that merely
    /// mentions "Web sources" in prose is left alone.
    static func splitWebSourcesFooter(_ content: String) -> (body: String, citations: [AIWebCitation]) {
        guard let headingRange = content.range(of: "\n\n\(webSourcesFooterHeading)\n", options: .backwards) else {
            return (content, [])
        }
        let tail = content[headingRange.upperBound...]
        var citations: [AIWebCitation] = []
        for rawLine in tail.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            guard let dot = line.firstIndex(of: "."),
                  Int(line[..<dot]) != nil,
                  let open = line[dot...].firstIndex(of: "["),
                  let close = line[open...].range(of: "]("),
                  line.hasSuffix(")") else {
                return (content, [])
            }
            let title = String(line[line.index(after: open)..<close.lowerBound])
            let url = String(line[close.upperBound..<line.index(before: line.endIndex)])
            guard let parsed = URL(string: url),
                  let scheme = parsed.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" else {
                return (content, [])
            }
            citations.append(AIWebCitation(url: url, title: title))
        }
        guard !citations.isEmpty else { return (content, []) }
        // Replies written before citations were deduplicated by page carry the
        // duplicates in their saved markdown, so the list is folded on the way
        // out as well as on the way in.
        return (String(content[..<headingRange.lowerBound]), AIWebCitation.deduplicated(citations))
    }
}
