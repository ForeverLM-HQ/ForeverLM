import Foundation
import Testing
@testable import ForeverLM

/// The chat's reads of the learner's Mac outside the library: where the tools
/// are offered, which paths stay withheld, and which git and gh commands pass
/// as reads. Nothing here touches the disk or starts a process.
@Suite("Chat local computer tools")
struct ChatLocalComputerTests {
    private final class StubRunner: ChatLocalComputerRunner, @unchecked Sendable {
        private let lock = NSLock()
        private var _ran: [ChatLocalComputer.Request] = []
        var ran: [ChatLocalComputer.Request] { lock.lock(); defer { lock.unlock() }; return _ran }
        func run(_ request: ChatLocalComputer.Request) async -> ChatLocalComputer.Outcome {
            lock.lock(); _ran.append(request); lock.unlock()
            return ChatLocalComputer.Outcome(text: "ran", isError: false)
        }
    }

    @MainActor
    private func manager(_ runner: StubRunner) -> ReviewSessionManager {
        ReviewSessionManager(
            storage: StorageService(storeRoot: FileManager.default.temporaryDirectory
                .appendingPathComponent("ChatLocalComputerTests-\(UUID().uuidString)", isDirectory: true)),
            localComputer: runner
        )
    }

    /// Waits (briefly) until the chat shows a card.
    @MainActor
    private func waitForCard(_ manager: ReviewSessionManager) async -> ChatLocalComputer.Approval? {
        for _ in 0..<200 {
            if let card = manager.pendingLocalApproval { return card }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
        return nil
    }

    private let shellArguments: [String: Any] = ["command": "echo hi", "description": "say hi"]

    private let home = "/Users/learner"

    private func refuses(_ tool: String, _ arguments: [String: Any]) -> Bool {
        (try? ChatLocalComputer.parse(toolName: tool, arguments: arguments, home: home)) == nil
    }

    @Test("The tools ride the chat and Deep Research, only with a runner, never a review")
    @MainActor
    func toolsAreOfferedWhereTheMacReads() {
        let chat = ReviewSessionManager.nativeToolSpecsForTesting(
            hasAttachedSource: false, appTools: [], hasSynthesisContext: false,
            mode: .assistant, localComputer: StubRunner()
        ).map(\.name)
        #expect(ChatLocalComputer.toolNames.isSubset(of: Set(chat)))

        let research = ReviewSessionManager.nativeToolSpecsForTesting(
            hasAttachedSource: false, appTools: [], hasSynthesisContext: false,
            mode: .deepResearch, localComputer: StubRunner()
        ).map(\.name)
        #expect(ChatLocalComputer.toolNames.isSubset(of: Set(research)))

        let review = ReviewSessionManager.nativeToolSpecsForTesting(
            hasAttachedSource: true, appTools: [], hasSynthesisContext: false,
            mode: .review, localComputer: StubRunner()
        ).map(\.name)
        #expect(ChatLocalComputer.toolNames.isDisjoint(with: Set(review)))

        let withoutRunner = ReviewSessionManager.nativeToolSpecsForTesting(
            hasAttachedSource: false, appTools: [], hasSynthesisContext: false, mode: .assistant
        ).map(\.name)
        #expect(ChatLocalComputer.toolNames.isDisjoint(with: Set(withoutRunner)))
    }

    @Test("Paths resolve from ~ and relative to home")
    func pathsResolve() throws {
        let read = try ChatLocalComputer.parse(toolName: ChatLocalComputer.readFileTool, arguments: ["path": "~/a/../notes.md"], home: home)
        #expect(read == .readFile(path: "/Users/learner/notes.md", offset: 1, limit: ChatLocalComputer.defaultReadLines))
        let list = try ChatLocalComputer.parse(toolName: ChatLocalComputer.listFolderTool, arguments: [:], home: home)
        #expect(list == .listFolder(path: home, depth: 1, includeHidden: false))
        #expect(refuses(ChatLocalComputer.readFileTool, ["path": "~other/secret"]))
    }

    @Test("Credential stores and secret files are withheld; ordinary files are not")
    func withheldPaths() {
        for path in [
            "/Users/learner/.ssh/id_ed25519", "/Users/learner/.SSH/config", "/Users/learner/.aws/credentials",
            "/Users/learner/.config/gh/hosts.yml", "/Users/learner/Library/Keychains/login.keychain-db",
            "/Users/learner/Library/Application Support/BraveSoftware/Brave-Browser/Default/Cookies",
            "/Users/learner/code/app/.env", "/Users/learner/code/app/.env.local", "/Users/learner/code/server.pem",
            "/Users/learner/.netrc", "/Users/learner/code/id_rsa",
        ] {
            #expect(ChatLocalComputer.isWithheld(path, home: home), "\(path)")
        }
        for path in [
            "/Users/learner/code/app/README.md", "/Users/learner/code/app/.env.example",
            "/Users/learner/.ssh-notes/readme.txt", "/Users/learner/.ssh/../code/id_ed25519.pub",
        ] {
            #expect(!ChatLocalComputer.isWithheld((path as NSString).standardizingPath, home: home), "\(path)")
        }
    }

    @Test("git runs its read commands and refuses anything that writes")
    func gitReadsOnly() {
        let repo = "~/code/app"
        for words in [["log", "--oneline", "-20"], ["show", "HEAD:README.md"], ["diff", "main...feature", "--stat"],
                      ["branch", "-a", "--contains", "abc123"], ["tag", "-l", "v1*"], ["remote", "-v"],
                      ["stash", "list"], ["log", "-C", "--follow", "--", "src"]] {
            #expect(!refuses(ChatLocalComputer.gitTool, ["repository": repo, "arguments": words]), "\(words)")
        }
        for words in [["commit", "-m", "x"], ["checkout", "main"], ["push"], ["fetch"], ["branch", "new-branch"],
                      ["branch", "-D", "old"], ["tag", "v9"], ["remote", "add", "x", "y"], ["stash", "drop"],
                      ["diff", "--no-index", "/dev/null", "/Users/learner/.ssh/id_rsa"], ["log", "--output=/tmp/x"],
                      ["grep", "-O", "x"], ["blame", "--contents", "/etc/hosts", "README.md"], ["worktree", "add", "x"]] {
            #expect(refuses(ChatLocalComputer.gitTool, ["repository": repo, "arguments": words]), "\(words)")
        }
    }

    @Test("gh reads with GET and refuses anything that changes GitHub or shows the token")
    func githubCLIReadsOnly() {
        for words in [["repo", "list", "--limit", "100"], ["api", "repos/o/r/contents/README.md"],
                      ["api", "-X", "GET", "user/repos"], ["pr", "view", "12", "-R", "o/r"], ["search", "code", "term"],
                      ["auth", "status"], ["status"]] {
            #expect(!refuses(ChatLocalComputer.githubCLITool, ["arguments": words]), "\(words)")
        }
        for words in [["pr", "create"], ["pr", "merge", "1"], ["issue", "comment", "1"], ["repo", "clone", "o/r"],
                      ["api", "-X", "DELETE", "repos/o/r"], ["api", "--method=POST", "repos/o/r/issues"],
                      ["api", "repos/o/r/issues", "-f", "title=x"], ["api", "-ftitle=x", "repos/o/r/issues"],
                      ["api", "graphql"], ["auth", "token"], ["auth", "status", "--show-token"], ["repo", "view", "--web"]] {
            #expect(refuses(ChatLocalComputer.githubCLITool, ["arguments": words]), "\(words)")
        }
    }

    @Test("Each tool's schema is an object, and the rows say what was read")
    func specsAndRows() {
        let specs = ChatLocalComputer.toolSpecs()
        #expect(Set(specs.map(\.name)) == ChatLocalComputer.toolNames)
        for spec in specs { #expect(spec.inputSchema["type"] as? String == "object") }
        #expect(ChatLocalComputer.activityTitle(toolName: ChatLocalComputer.gitTool) == "Ran git")
        #expect(ChatLocalComputer.activityDetail(toolName: ChatLocalComputer.gitTool, arguments: ["arguments": ["log", "-5"]]) == "git log -5")
    }

    @Test("A command waits for Allow, then runs; reads never ask")
    @MainActor
    func commandWaitsForAllow() async {
        let runner = StubRunner()
        let chat = manager(runner)
        let read = await chat.runLocalComputerTool(name: ChatLocalComputer.listFolderTool, arguments: [:])
        #expect(!read.isError)
        #expect(chat.pendingLocalApproval == nil)

        let task = Task { await chat.runLocalComputerTool(name: ChatLocalComputer.shellTool, arguments: shellArguments) }
        let card = await waitForCard(chat)
        #expect(card?.kind == .shell)
        #expect(card?.subject == "echo hi")
        #expect(runner.ran.count == 1)
        chat.answerLocalApproval(.allowOnce)
        let result = await task.value
        #expect(!result.isError)
        #expect(runner.ran.count == 2)
        #expect(chat.pendingLocalApproval == nil)
    }

    @Test("Deny runs nothing and tells the chat the learner declined")
    @MainActor
    func denyRunsNothing() async {
        let runner = StubRunner()
        let chat = manager(runner)
        let task = Task { await chat.runLocalComputerTool(name: ChatLocalComputer.shellTool, arguments: shellArguments) }
        _ = await waitForCard(chat)
        chat.answerLocalApproval(.deny)
        let result = await task.value
        #expect(result.isError)
        #expect(result.text.contains("declined"))
        #expect(runner.ran.isEmpty)
    }

    @Test("A message sent while a card waits answers it: nothing runs, and the chat is told to read the message")
    @MainActor
    func sentMessageAnswersTheCard() async {
        let runner = StubRunner()
        let chat = manager(runner)
        chat.configureNavigationStateForTesting(sessionID: "chat", generationInFlight: false)
        chat.chatMessages = [.init(role: .user, content: "find the paper")]
        let task = Task { await chat.runLocalComputerTool(name: ChatLocalComputer.shellTool, arguments: shellArguments) }
        _ = await waitForCard(chat)
        chat.enqueueFollowUp("i want to touch on those")
        let result = await task.value
        #expect(result.isError)
        #expect(result.text.contains("sent a message"))
        #expect(!result.text.contains("declined"))
        #expect(runner.ran.isEmpty)
        #expect(chat.pendingLocalApproval == nil)
        #expect(chat.queuedFollowUps.map(\.text) == ["i want to touch on those"])
    }

    @Test("Allow for this chat stops asking for that kind only")
    @MainActor
    func allowForChatCoversOneKind() async throws {
        let runner = StubRunner()
        let chat = manager(runner)
        let first = Task { await chat.runLocalComputerTool(name: ChatLocalComputer.shellTool, arguments: shellArguments) }
        _ = await waitForCard(chat)
        chat.answerLocalApproval(.allowForChat)
        _ = await first.value

        let second = await chat.runLocalComputerTool(name: ChatLocalComputer.shellTool, arguments: shellArguments)
        #expect(!second.isError)
        #expect(runner.ran.count == 2)

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ChatLocalComputerTests-\(UUID().uuidString)").path
        let write = Task {
            await chat.runLocalComputerTool(name: ChatLocalComputer.writeFileTool, arguments: ["path": folder + "/a.txt", "content": "x"])
        }
        let card = await waitForCard(chat)
        #expect(card?.kind == .fileChange)
        #expect(card?.title == "Create a file")
        chat.answerLocalApproval(.deny)
        _ = await write.value
        #expect(runner.ran.count == 2)
    }

    @Test("Work without asking runs commands and changes with no card, and still refuses a credential file")
    @MainActor
    func worksWithoutAsking() async throws {
        let suite = "ChatLocalComputerTests-\(UUID().uuidString)"
        let storage = try #require(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        await Preferences.$binding.withValue(PreferenceStorageBinding(backing: storage)) {
            #expect(!ChatLocalComputer.skipsApprovals)
            Preferences.set(true, for: Prefs.Studio.chatSkipsApprovals)
            let runner = StubRunner()
            let chat = manager(runner)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(suite).path

            let command = await chat.runLocalComputerTool(name: ChatLocalComputer.shellTool, arguments: shellArguments)
            #expect(!command.isError)
            let write = await chat.runLocalComputerTool(name: ChatLocalComputer.writeFileTool, arguments: ["path": folder + "/a.txt", "content": "x"])
            #expect(!write.isError)
            #expect(chat.pendingLocalApproval == nil)
            #expect(runner.ran.count == 2)

            let secret = await chat.runLocalComputerTool(name: ChatLocalComputer.writeFileTool, arguments: ["path": folder + "/.env", "content": "K=1"])
            #expect(secret.isError)
            #expect(runner.ran.count == 2)
        }
    }

    @Test("The model is told whether the learner is asked")
    func toolsSayWhetherTheLearnerIsAsked() {
        func text(_ skips: Bool) -> String {
            ChatLocalComputer.toolSpecs(skipsApprovals: skips).map(\.description).joined(separator: "\n")
        }
        #expect(text(false).contains("must allow it before it runs"))
        #expect(!text(true).contains("must allow"))
        #expect(text(true).contains("without asking the learner"))
    }

    @Test("A chat can turn Work without asking off, never on")
    @MainActor
    func chatCannotAllowItself() async throws {
        let suite = "ChatLocalComputerTests-\(UUID().uuidString)"
        let storage = try #require(UserDefaults(suiteName: suite))
        defer { storage.removePersistentDomain(forName: suite) }
        try await Preferences.$binding.withValue(PreferenceStorageBinding(backing: storage)) {
            let entry = try #require(MCPDataStore.appSettingsCatalog().first { $0.id == "chat.works_without_asking" })
            await #expect(throws: MCPError.self) { try await entry.write(true) }
            #expect(!ChatLocalComputer.skipsApprovals)
            Preferences.set(true, for: Prefs.Studio.chatSkipsApprovals)
            try await entry.write(false)
            #expect(!ChatLocalComputer.skipsApprovals)
        }
    }

    @Test("A library source's PDF is found by its id, with no card and no command")
    @MainActor
    func findsSourcePDF() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ChatLocalComputerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pdf = folder.appendingPathComponent("paper.pdf")
        try Data("%PDF-1.4".utf8).write(to: pdf)
        var paper = StudioArticle(url: "https://example.org/paper", title: "Paper", sourceType: .paper, discoveryOrigin: .manual, id: "src-paper")
        paper.localFilePath = pdf.path
        let bare = StudioArticle(url: "https://example.org/bare", title: "Bare", sourceType: .paper, discoveryOrigin: .manual, id: "src-bare")

        let runner = StubRunner()
        let chat = manager(runner)
        chat.activeSourceIDs = [paper.id, bare.id]
        chat.activeArticles = [paper, bare]

        let found = await chat.runLocalComputerTool(name: ChatLocalComputer.sourcePDFTool, arguments: ["source_id": paper.id])
        #expect(!found.isError)
        #expect(found.text.hasSuffix("/paper.pdf"))
        let missing = await chat.runLocalComputerTool(name: ChatLocalComputer.sourcePDFTool, arguments: ["source_id": bare.id])
        #expect(missing.isError)
        #expect(chat.pendingLocalApproval == nil)
        #expect(runner.ran.isEmpty)
    }

    @Test("Stopping the reply answers a waiting card with Deny")
    @MainActor
    func cancellationDenies() async {
        let runner = StubRunner()
        let chat = manager(runner)
        let task = Task { await chat.runLocalComputerTool(name: ChatLocalComputer.shellTool, arguments: shellArguments) }
        _ = await waitForCard(chat)
        task.cancel()
        let result = await task.value
        #expect(result.isError)
        #expect(runner.ran.isEmpty)
        #expect(chat.pendingLocalApproval == nil)
    }

    @Test("A change that cannot apply is refused before the learner is asked")
    func changesAreCheckedFirst() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ChatLocalComputerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("a.txt").path
        try "two\ntwo\n".write(toFile: file, atomically: true, encoding: .utf8)
        let ambiguous = try ChatLocalComputer.parse(toolName: ChatLocalComputer.editFileTool, arguments: ["path": file, "old_text": "two", "new_text": "2"])
        #expect(throws: ChatLocalComputer.RequestError.self) { try ChatLocalComputer.approval(for: ambiguous) }
        let missing = try ChatLocalComputer.parse(toolName: ChatLocalComputer.editFileTool, arguments: ["path": file, "old_text": "three", "new_text": "3"])
        #expect(throws: ChatLocalComputer.RequestError.self) { try ChatLocalComputer.approval(for: missing) }
        let secret = try ChatLocalComputer.parse(toolName: ChatLocalComputer.writeFileTool, arguments: ["path": folder.appendingPathComponent(".env").path, "content": "K=1"])
        #expect(throws: ChatLocalComputer.RequestError.self) { try ChatLocalComputer.approval(for: secret) }
        let all = try ChatLocalComputer.parse(toolName: ChatLocalComputer.editFileTool, arguments: ["path": file, "old_text": "two", "new_text": "2", "replace_all": true])
        let card = try #require(try ChatLocalComputer.approval(for: all))
        #expect(card.note?.contains("2 places") == true)
        #expect(card.preview.map(\.mark) == [.removed, .added])
    }
}
