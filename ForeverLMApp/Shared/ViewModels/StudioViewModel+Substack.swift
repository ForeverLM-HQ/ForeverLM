import Foundation

/// Keeps the Substack list whole: which publications on their own domain are
/// Substack's, and who wrote the posts saved from Substack's reader.
extension StudioViewModel {
    /// Takes the known publications from the synced setting, and sorts every
    /// list again when they changed.
    func applySubstackPublications(_ domains: [String]) {
        guard SubstackPublications.setKnownDomains(domains) else { return }
        articlesStore.sync(from: articles)
        invalidateSidebarCachesInEveryWindow()
        pinIntegrationTabsInUse()
    }

    /// Looks at newly arrived sources a few seconds after the last look was
    /// asked for, so an import of forty articles is looked at once.
    func scheduleSubstackLearning() {
        guard learnsSubstackPublications, substackLearningTask == nil else { return }
        substackLearningTask = Task(priority: .utility) { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            // A look still under way took its list before this source came.
            while let self, self.isLearningSubstackPublications { try? await Task.sleep(for: .seconds(5)) }
            guard let self else { return }
            self.substackLearningTask = nil
            await self.learnSubstackPublications()
        }
    }

    /// Asks each site that could be a Substack publication on its own domain
    /// whether it is one, once, by reading one saved article's page. A site
    /// that did not answer is asked again later.
    func learnSubstackPublications() async {
        guard !isLearningSubstackPublications else { return }
        isLearningSubstackPublications = true
        defer { isLearningSubstackPublications = false }

        let addresses = articles.compactMap { article -> String? in
            switch article.sourceType {
            case .article, .manual, .unclassified: return article.url
            default: return nil
            }
        }
        let decided = Set(Preferences.value(Prefs.Discovery.substackOtherDomains) ?? [])
            .union(substackDomainsWithoutAnswer)
        let undecided = await Task.detached(priority: .utility) {
            addresses.reduce(into: [String: String]()) { sites, address in
                guard let domain = SubstackPublications.undecidedDomain(of: address),
                      !decided.contains(domain), sites[domain] == nil else { return }
                sites[domain] = address
            }
        }.value
        for (domain, address) in undecided.sorted(by: { $0.key < $1.key }) {
            guard let url = URL(string: address), let html = await substackPageHTML(url) else {
                substackDomainsWithoutAnswer.insert(domain)
                continue
            }
            let isSubstack = await Task.detached(priority: .utility) {
                SubstackPublications.isServedBySubstack(html: html)
            }.value
            if isSubstack {
                let known = Set(Preferences.value(Prefs.Discovery.substackDomains) ?? []).union([domain]).sorted()
                Preferences.set(known, for: Prefs.Discovery.substackDomains)
                applySubstackPublications(known)
                logger.info("\(domain, privacy: .public) is a Substack publication")
            } else {
                let others = Set(Preferences.value(Prefs.Discovery.substackOtherDomains) ?? []).union([domain]).sorted()
                Preferences.set(others, for: Prefs.Discovery.substackOtherDomains)
            }
        }
        await correctSubstackBylines()
        await rereadSubstackNotesSavedWithTheirFeed()
    }

    /// A short post saved before those were read from the page's own record
    /// holds Substack's feed around it. Each is read again once a launch.
    private func rereadSubstackNotesSavedWithTheirFeed() async {
        let notes = articles.filter {
            SubstackPublications.isNote($0.url) && Self.canRefreshArticleFromWebsite($0)
                && !substackFeedCheckedIDs.contains($0.id)
        }.map(\.id)
        for id in notes {
            substackFeedCheckedIDs.insert(id)
            guard let text = await storage.loadSourceContent(id), Self.holdsSubstackFeed(text),
                  await hasNoMarks(id) else { continue }
            _ = await refreshArticleFromWebsiteOutcome(id)
        }
    }

    /// Whether saved text is Substack's feed page: two of its own headings.
    nonisolated static func holdsSubstackFeed(_ text: String) -> Bool {
        text.contains("Start your Substack") && text.contains("Great discussions")
    }

    /// A post saved from Substack's reader has "Substack" for its author, and a
    /// short post saved before they were read as posts has its whole opening,
    /// twice over, for a title. Each is read from its own page once a launch.
    private func correctSubstackBylines() async {
        let candidates = articles.filter { article in
            guard !substackBylineAttemptedIDs.contains(article.id),
                  SubstackPublications.lists(sourceType: article.sourceType.rawValue, url: article.url) else { return false }
            return article.author?.caseInsensitiveCompare("Substack") == .orderedSame
                || Self.hasSubstackPageTitle(article)
        }
        for candidate in candidates {
            substackBylineAttemptedIDs.insert(candidate.id)
            guard let url = URL(string: candidate.url) else { continue }
            let page = await SubstackAppLink.readingAddress(for: url)
            guard let html = await substackPageHTML(page) else { continue }
            let address = candidate.url
            let (note, author) = await Task.detached(priority: .utility) { () -> (SubstackNote?, String?) in
                let note = SubstackPublications.isNote(address) ? SubstackNote.parse(html: html, url: address) : nil
                return (note, note?.authorName ?? PaperService.extractWebArticleMetadata(from: html)?.author)
            }.value
            guard let author, !author.isEmpty else { continue }
            let corrected = batchArticles { rows -> StudioArticle? in
                guard let index = rows.firstIndex(where: { $0.id == candidate.id }) else { return nil }
                rows[index].author = author
                if let note, Self.hasSubstackPageTitle(rows[index]) { rows[index].title = note.sourceTitle }
                return rows[index]
            }
            guard let corrected else { continue }
            await persistSource(corrected, context: "Name the author of a Substack post", showErrorToast: false)
            // Its saved text is the feed's page; read it again as the post.
            if note != nil { _ = await refreshArticleFromWebsiteOutcome(candidate.id) }
        }
    }

    /// Whether a short post still has the title of Substack's page,
    /// `Zara Holt (@zaraholt): "…"`. A title the learner gave it has not.
    nonisolated static func hasSubstackPageTitle(_ article: StudioArticle) -> Bool {
        guard SubstackPublications.isNote(article.url),
              let handle = URLComponents(string: article.url)?.path.split(separator: "/").first else { return false }
        return article.title.range(of: "(\(handle)):", options: .caseInsensitive) != nil
    }

    // MARK: - Likes

    /// The profile whose likes come in, or nil when none do.
    var substackLikesProfile: String? {
        Preferences.value(Prefs.Discovery.substackLikesProfile).flatMap(SubstackLikes.handle)
    }

    /// Names the profile whose likes come in and reads them now; nil stops it.
    /// What already came in stays.
    func setSubstackLikesProfile(_ typed: String?) async {
        let handle = typed.flatMap(SubstackLikes.handle)
        if typed != nil, handle == nil {
            showToast("That is not a Substack profile. Use its name, such as @zaraholt.")
            return
        }
        if handle != substackLikesProfile { Preferences.set(nil, for: Prefs.Discovery.substackLikesReadThrough) }
        Preferences.set(handle, for: Prefs.Discovery.substackLikesProfile)
        substackLikesFailure = nil
        guard handle != nil else { return }
        await syncSubstackLikes(showResult: true)
    }

    /// A profile an assistant or another Mac named is read at once. The tab's
    /// own hourly look may have been counted just before, with no profile.
    func readLikesOfNewlyNamedSubstackProfile() {
        guard learnsSubstackPublications, let profile = substackLikesProfile,
              profile != substackLikesProfileRead else { return }
        Task { await syncSubstackLikes() }
    }

    /// Adds what the profile has liked since the last look. A source removed
    /// from the library stays removed (`insertSourceIfNew`).
    func syncSubstackLikes(showResult: Bool = false) async {
        guard let handle = substackLikesProfile, !isSyncingSubstackLikes else { return }
        isSyncingSubstackLikes = true
        substackLikesProfileRead = handle
        defer { isSyncingSubstackLikes = false }
        let since = Preferences.value(Prefs.Discovery.substackLikesReadThrough).map(Date.init(timeIntervalSince1970:))
            ?? Date().addingTimeInterval(-SubstackLikes.firstImportWindow)
        do {
            let likes = try await SubstackLikes.fetch(handle: handle, since: since)
            guard substackLikesProfile == handle else { return }
            // Whatever has an article on Substack is a publication of Substack's.
            let known = Set(Preferences.value(Prefs.Discovery.substackDomains) ?? [])
            let hosts = Set(likes.compactMap { SubstackPublications.undecidedDomain(of: $0.address) })
            if !hosts.subtracting(known).isEmpty {
                let domains = known.union(hosts).sorted()
                Preferences.set(domains, for: Prefs.Discovery.substackDomains)
                applySubstackPublications(domains)
            }
            var added = 0
            // A post shared from Substack's app is saved with the sharer's
            // code behind its address (`?r=…`), which a like does not carry.
            let held = Set(articles.lazy.map(\.url).filter(SubstackPublications.isSubstackAddress).map(SubstackPublications.pageAddress))
            // Oldest first, so the newest like ends on top.
            for like in likes.sorted(by: { $0.likedAt < $1.likedAt }) {
                var article = StudioArticle(url: like.address, title: like.title, sourceType: .article, discoveryOrigin: .manual)
                if !held.contains(SubstackPublications.pageAddress(like.address)), try await storage.insertSourceIfNew(&article) {
                    articles.insert(article, at: 0)
                    added += 1
                }
                Preferences.set(like.likedAt.timeIntervalSince1970, for: Prefs.Discovery.substackLikesReadThrough)
            }
            substackLikesFailure = nil
            logger.info("Substack likes: \(likes.count) new, \(added) added")
            if added > 0 {
                autoFetchUnfetchedSources()
                syncCloudKitInBackground()
            }
            if showResult {
                showToast(added == 0 ? "Your Substack likes are up to date" : "Added \(added) from your Substack likes")
            }
        } catch {
            substackLikesFailure = error.localizedDescription
            logger.error("Substack likes could not be read: \(error.localizedDescription, privacy: .public)")
            if showResult { showToast("Couldn't read your Substack likes. \(error.localizedDescription)") }
        }
    }
}
