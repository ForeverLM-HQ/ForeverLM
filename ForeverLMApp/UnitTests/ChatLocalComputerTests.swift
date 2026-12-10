import Foundation
import Testing
@testable import ForeverLM

/// The chat's reads of the learner's Mac outside the library: where the tools
/// are offered, which paths stay withheld, and which git and gh commands pass
/// as reads. Nothing here touches the disk or starts a process.
@Suite("Chat local computer tools")
struct ChatLocalComputerTests {
    private final class StubRunner: ChatLocalComputerRunner, @unchecked Sendable {
        func run(_ request: ChatLocalComputer.Request) async -> ChatLocalComputer.Outcome {
            ChatLocalComputer.Outcome(text: "", isError: false)
        }
    }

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
}
