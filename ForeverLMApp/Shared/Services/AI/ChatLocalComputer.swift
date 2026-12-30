import Foundation

/// The chat's reach into the learner's Mac outside the library: folders and
/// files on disk, the history of a git repository, and GitHub as the learner's
/// own GitHub CLI sees it.
///
/// A chat that could only read the library told the product owner it could
/// not look at a repository sitting in `~/Developer`, and that GitHub was out
/// of reach until the ForeverLM GitHub App was installed on one more account
/// (2026-12-09: "it should have just as much access as e.g. claude code app or
/// chatgpt"). These tools give the in-app chat the reads a coding assistant
/// has: list a folder, read a file, search a tree, run git's read commands,
/// and run the GitHub CLI's read commands as the account signed in on this
/// Mac, which sees every repository that account can.
///
/// They are chat-native, like `run_code`, and never MCP tools: a connector
/// reaches ForeverLM from other machines through the gateway, and a whole disk
/// is not something to publish there. The reads run at once. Writing a file,
/// editing one, and running a shell command (product owner, 2026-12-10: "Yes,
/// add them") each wait for the learner to allow them on a card above the
/// composer (`Approval`), once or for the rest of the chat, unless the learner
/// turned the cards off for this Mac (`skipsApprovals`); git and gh stay
/// read-only, and a change on GitHub goes through `run_shell`. Credential stores stay
/// withheld even from a read (SSH and GPG keys, keychains, cloud and GitHub
/// tokens, `.env` files, browser profiles), because a page the chat read can
/// steer it, and the chat can reach the web.
///
/// This file is the platform-free part: tool definitions, argument parsing,
/// and the rules for paths and commands. The Mac fulfils requests in
/// `StudioChatLocalComputer`.
enum ChatLocalComputer {
    static let listFolderTool = "list_local_folder"
    static let readFileTool = "read_local_file"
    static let searchFilesTool = "search_local_files"
    static let gitTool = "run_git"
    static let githubCLITool = "run_github_cli"
    static let writeFileTool = "write_local_file"
    static let editFileTool = "edit_local_file"
    static let shellTool = "run_shell"
    /// Where a library source's PDF is on this Mac. A chat that wanted a
    /// paper's PDF for a command had no way to its path and searched the disk
    /// with a shell command, which the learner had to allow (2026-12-30). It
    /// reads the library, so the chat answers it, not the runner.
    static let sourcePDFTool = "find_source_pdf"

    static let toolNames: Set<String> = [
        listFolderTool, readFileTool, searchFilesTool, gitTool, githubCLITool,
        writeFileTool, editFileTool, shellTool, sourcePDFTool,
    ]

    static func isTool(_ name: String) -> Bool { toolNames.contains(name) }

    // MARK: Limits

    static let defaultListDepth = 1
    static let maxListDepth = 4
    static let maxListEntries = 600
    static let defaultReadLines = 1_000
    static let maxReadLines = 4_000
    static let maxLineCharacters = 2_000
    static let maxReadBytes = 25 * 1_048_576
    static let defaultSearchResults = 100
    static let maxSearchResults = 500
    /// Characters of one command's output a result carries. A longer output
    /// keeps its start and says how to narrow the command.
    static let outputCharacterLimit = 60_000
    static let commandTimeoutSeconds: TimeInterval = 60
    static let defaultShellTimeoutSeconds = 120
    static let maxShellTimeoutSeconds = 600
    /// The most a written file may hold.
    static let maxWriteBytes = 10 * 1_048_576

    /// Folders a listing or search shows but never walks into: generated,
    /// vendored or version-control trees that drown what the learner wrote.
    static let unwalkedFolderNames: Set<String> = [
        ".git", "node_modules", ".build", "DerivedData", "__pycache__", ".venv", "venv",
        "Pods", ".gradle", ".next", ".turbo", ".cache", ".wrangler", ".swiftpm",
    ]

    // MARK: Requests

    enum Request: Equatable, Sendable {
        case listFolder(path: String, depth: Int, includeHidden: Bool)
        case readFile(path: String, offset: Int, limit: Int)
        case search(path: String, pattern: String, glob: String?, ignoreCase: Bool, limit: Int)
        case git(repository: String, arguments: [String])
        case githubCLI(arguments: [String], directory: String?)
        case writeFile(path: String, content: String)
        case editFile(path: String, oldText: String, newText: String, replaceAll: Bool)
        case shell(command: String, directory: String?, timeoutSeconds: Int, summary: String?)

        /// What the learner is asked before this runs, or nil for a read.
        var approvalKind: ApprovalKind? {
            switch self {
            case .writeFile, .editFile: return .fileChange
            case .shell: return .shell
            default: return nil
            }
        }
    }

    struct Outcome: Equatable, Sendable {
        var text: String
        var isError: Bool
    }

    struct RequestError: Error, LocalizedError, Equatable {
        let message: String
        init(_ message: String) { self.message = message }
        var errorDescription: String? { message }
    }

    static func parse(toolName: String, arguments: [String: Any], home: String = NSHomeDirectory()) throws -> Request {
        switch toolName {
        case listFolderTool:
            let path = try resolvedPath(arguments["path"] as? String, home: home, defaultingToHome: true)
            let depth = min(max(intArgument(arguments["depth"]) ?? defaultListDepth, 1), maxListDepth)
            let hidden = (arguments["include_hidden"] as? Bool) ?? false
            return .listFolder(path: path, depth: depth, includeHidden: hidden)
        case readFileTool:
            let path = try resolvedPath(arguments["path"] as? String, home: home, defaultingToHome: false)
            let offset = max(intArgument(arguments["offset"]) ?? 1, 1)
            let limit = min(max(intArgument(arguments["limit"]) ?? defaultReadLines, 1), maxReadLines)
            return .readFile(path: path, offset: offset, limit: limit)
        case searchFilesTool:
            let path = try resolvedPath(arguments["path"] as? String, home: home, defaultingToHome: false)
            guard let pattern = trimmed(arguments["pattern"] as? String) else {
                throw RequestError("search_local_files needs pattern: the text or extended regular expression to find.")
            }
            let glob = trimmed(arguments["glob"] as? String)
            if let glob, glob.contains("/") {
                throw RequestError("glob matches file names only, such as *.swift or *.md; put the folder in path.")
            }
            let ignoreCase = (arguments["ignore_case"] as? Bool) ?? false
            let limit = min(max(intArgument(arguments["limit"]) ?? defaultSearchResults, 1), maxSearchResults)
            return .search(path: path, pattern: pattern, glob: glob, ignoreCase: ignoreCase, limit: limit)
        case gitTool:
            let repository = try resolvedPath(arguments["repository"] as? String, home: home, defaultingToHome: false)
            let gitArguments = try stringArray(arguments["arguments"], tool: gitTool)
            try validateGitArguments(gitArguments)
            return .git(repository: repository, arguments: gitArguments)
        case writeFileTool:
            let path = try resolvedPath(arguments["path"] as? String, home: home, defaultingToHome: false)
            guard let content = arguments["content"] as? String else {
                throw RequestError("write_local_file needs content: the file's whole text.")
            }
            guard content.utf8.count <= maxWriteBytes else {
                throw RequestError("write_local_file writes at most \(maxWriteBytes / 1_048_576) MB.")
            }
            return .writeFile(path: path, content: content)
        case editFileTool:
            let path = try resolvedPath(arguments["path"] as? String, home: home, defaultingToHome: false)
            guard let oldText = arguments["old_text"] as? String, !oldText.isEmpty else {
                throw RequestError("edit_local_file needs old_text: the exact text to replace, copied from read_local_file without its line numbers.")
            }
            guard let newText = arguments["new_text"] as? String else {
                throw RequestError("edit_local_file needs new_text: the text to put in its place (empty to delete it).")
            }
            guard oldText != newText else {
                throw RequestError("old_text and new_text are the same; there is nothing to change.")
            }
            return .editFile(path: path, oldText: oldText, newText: newText, replaceAll: (arguments["replace_all"] as? Bool) ?? false)
        case shellTool:
            guard let command = trimmed(arguments["command"] as? String) else {
                throw RequestError("run_shell needs command: the shell command line to run.")
            }
            let directory = try trimmed(arguments["directory"] as? String).map {
                try resolvedPath($0, home: home, defaultingToHome: false)
            }
            let timeout = min(max(intArgument(arguments["timeout_seconds"]) ?? defaultShellTimeoutSeconds, 1), maxShellTimeoutSeconds)
            return .shell(command: command, directory: directory, timeoutSeconds: timeout, summary: trimmed(arguments["description"] as? String))
        case githubCLITool:
            let ghArguments = try stringArray(arguments["arguments"], tool: githubCLITool)
            try validateGitHubCLIArguments(ghArguments)
            let directory = try trimmed(arguments["directory"] as? String).map {
                try resolvedPath($0, home: home, defaultingToHome: false)
            }
            return .githubCLI(arguments: ghArguments, directory: directory)
        default:
            throw RequestError("\(toolName) is not a local computer tool.")
        }
    }

    // MARK: Paths

    /// An absolute path from what the model wrote: `~` and `~/…` are the
    /// learner's home, and a relative path is taken from home too.
    static func resolvedPath(_ raw: String?, home: String, defaultingToHome: Bool) throws -> String {
        guard let text = trimmed(raw) else {
            if defaultingToHome { return home }
            throw RequestError("A path is required: an absolute path such as /Users/name/Developer/project, or one starting with ~/.")
        }
        let expanded: String
        if text == "~" {
            expanded = home
        } else if text.hasPrefix("~/") {
            expanded = home + "/" + text.dropFirst(2)
        } else if text.hasPrefix("/") {
            expanded = text
        } else if text.hasPrefix("~") {
            throw RequestError("Only the learner's own home (~ or ~/…) can be named with a tilde.")
        } else {
            expanded = home + "/" + text
        }
        return (expanded as NSString).standardizingPath
    }

    /// Folders under home that hold credentials or other apps' private data.
    /// Matched as whole path components, case-insensitively, after every
    /// symlink is resolved.
    static let withheldHomeFolders: [String] = [
        ".ssh", ".gnupg", ".aws", ".azure", ".kube", ".docker", ".password-store", ".1password",
        ".config/gh", ".config/gcloud", ".config/op", ".config/hub",
        "Library/Keychains", "Library/Cookies", "Library/Mail", "Library/Messages", "Library/Safari",
        "Library/Containers", "Library/Group Containers", "Library/Accounts", "Library/Passes",
        "Library/Application Support/com.apple.TCC",
        "Library/Application Support/Google/Chrome",
        "Library/Application Support/BraveSoftware",
        "Library/Application Support/Firefox",
        "Library/Application Support/Arc",
        "Library/Application Support/Microsoft Edge",
        "Library/Application Support/1Password",
    ]

    static let withheldSystemFolders: [String] = ["/Library/Keychains", "/private/var/db", "/private/etc/master.passwd"]

    /// File names that hold secrets wherever they are.
    static let withheldFileNames: Set<String> = [
        ".netrc", ".git-credentials", ".npmrc", ".pypirc", ".pgpass", ".my.cnf", ".htpasswd",
        "id_rsa", "id_dsa", "id_ecdsa", "id_ed25519", "credentials", "credentials.json",
        "service-account.json", ".dev.vars",
    ]

    static let withheldFileExtensions: Set<String> = ["pem", "key", "p12", "pfx", "keychain", "keychain-db", "jks", "keystore", "mobileprovision", "p8"]

    /// `.env` files that are templates and hold no secrets.
    static let envTemplateSuffixes: [String] = ["example", "sample", "template", "dist", "defaults"]

    /// True when a path (already resolved) is one these tools never read.
    static func isWithheld(_ path: String, home: String = NSHomeDirectory()) -> Bool {
        let lowered = path.lowercased()
        let homeLowered = (home as NSString).standardizingPath.lowercased()
        for folder in withheldHomeFolders {
            let full = homeLowered + "/" + folder.lowercased()
            if lowered == full || lowered.hasPrefix(full + "/") { return true }
        }
        for folder in withheldSystemFolders {
            let full = folder.lowercased()
            if lowered == full || lowered.hasPrefix(full + "/") { return true }
        }
        return isWithheldFileName((path as NSString).lastPathComponent)
    }

    static func isWithheldFileName(_ name: String) -> Bool {
        let lowered = name.lowercased()
        if withheldFileNames.contains(lowered) { return true }
        if lowered.hasPrefix("id_rsa") || lowered.hasPrefix("id_ed25519") || lowered.hasPrefix("id_ecdsa") || lowered.hasPrefix("id_dsa") {
            return !lowered.hasSuffix(".pub")
        }
        if lowered == ".env" { return true }
        if lowered.hasPrefix(".env.") {
            let suffix = String(lowered.dropFirst(5))
            return !envTemplateSuffixes.contains(suffix)
        }
        let ext = (lowered as NSString).pathExtension
        return !ext.isEmpty && withheldFileExtensions.contains(ext)
    }

    static func withheldMessage(_ path: String) -> String {
        "\(path) is withheld: it holds credentials or another app's private data (SSH and GPG keys, keychains, tokens, .env files, browser profiles), which ForeverLM's chat never reads. Say so to the learner instead of looking for another way in."
    }

    // MARK: git

    /// git commands that only read, as long as their arguments pass
    /// `validateGitArguments`.
    static let readOnlyGitCommands: Set<String> = [
        "status", "log", "show", "diff", "blame", "ls-files", "ls-tree", "grep", "rev-parse",
        "shortlog", "describe", "rev-list", "merge-base", "whatchanged", "count-objects",
        "for-each-ref", "show-ref", "name-rev", "cherry", "range-diff", "annotate",
        "branch", "tag", "remote", "stash", "reflog", "worktree", "version",
    ]

    /// Arguments that make a read command write a file, run a program, read
    /// outside the repository, or change which repository or config is used.
    static let forbiddenGitArgumentPrefixes: [String] = [
        "--output", "--no-index", "--contents", "--open-files-in-pager", "--ext-diff", "--exec",
        "--upload-pack", "--receive-pack", "--config", "--git-dir", "--work-tree", "--namespace",
        "--super-prefix", "--paginate", "--textconv", "--filters", "--batch",
    ]

    static func validateGitArguments(_ arguments: [String]) throws {
        guard let command = arguments.first else {
            throw RequestError("run_git needs arguments, starting with a git command such as [\"log\", \"--oneline\", \"-20\"].")
        }
        guard readOnlyGitCommands.contains(command) else {
            throw RequestError("run_git runs git's read commands only (\(readOnlyGitCommands.sorted().joined(separator: ", "))). \(command) is not one: ForeverLM's chat does not change a repository.")
        }
        let rest = Array(arguments.dropFirst())
        for argument in rest {
            if argument.hasPrefix("-O") || argument.hasPrefix("--orderfile") {
                throw RequestError("run_git does not take \(argument).")
            }
            if forbiddenGitArgumentPrefixes.contains(where: { argument.hasPrefix($0) }) {
                throw RequestError("run_git does not take \(argument): it would write a file, run another program, or read outside the repository.")
            }
        }
        switch command {
        case "branch":
            try validateListingArguments(rest, command: command, singleDash: ["-a", "-r", "-v", "-vv", "-l", "-i"],
                                         doubleDash: ["--all", "--remotes", "--verbose", "--list", "--show-current", "--ignore-case", "--no-column", "--column", "--omit-empty"],
                                         valued: ["--contains", "--no-contains", "--merged", "--no-merged", "--points-at", "--sort", "--format"])
        case "tag":
            try validateListingArguments(rest, command: command, singleDash: ["-l", "-i"],
                                         doubleDash: ["--list", "--ignore-case", "--no-column", "--column", "--omit-empty"],
                                         valued: ["--contains", "--no-contains", "--merged", "--no-merged", "--points-at", "--sort", "--format"],
                                         allowsPrefix: ["-n"])
        case "remote":
            if rest.isEmpty || rest == ["-v"] || rest == ["--verbose"] { break }
            guard let sub = rest.first, ["show", "get-url"].contains(sub) else {
                throw RequestError("run_git reads remotes with remote, remote -v, remote show <name> or remote get-url <name> only.")
            }
        case "stash":
            guard let sub = rest.first, ["list", "show"].contains(sub) else {
                throw RequestError("run_git reads stashes with stash list or stash show only.")
            }
        case "reflog":
            if let sub = rest.first, !sub.hasPrefix("-"), !["show", "exists"].contains(sub) {
                throw RequestError("run_git reads the reflog with reflog, reflog show or reflog exists only.")
            }
        case "worktree":
            guard rest.first == "list" else {
                throw RequestError("run_git reads worktrees with worktree list only.")
            }
        default:
            break
        }
    }

    /// `git branch` and `git tag` list with these flags and create, move or
    /// delete with almost any other: a name on its own makes a branch. A bare
    /// word is allowed only as the value of a listing flag or as a pattern
    /// after --list.
    private static func validateListingArguments(
        _ arguments: [String],
        command: String,
        singleDash: Set<String>,
        doubleDash: Set<String>,
        valued: Set<String>,
        allowsPrefix: [String] = []
    ) throws {
        let listing = arguments.contains("-l") || arguments.contains("--list")
        var expectingValue = false
        for argument in arguments {
            if expectingValue {
                expectingValue = false
                continue
            }
            if argument.hasPrefix("--") {
                let name = argument.split(separator: "=", maxSplits: 1).first.map(String.init) ?? argument
                if valued.contains(name) {
                    if !argument.contains("=") { expectingValue = true }
                    continue
                }
                if doubleDash.contains(name) { continue }
            } else if argument.hasPrefix("-") {
                if singleDash.contains(argument) { continue }
                if allowsPrefix.contains(where: { argument.hasPrefix($0) }) { continue }
            } else if listing {
                continue
            }
            throw RequestError("run_git lists with \(command) and does not take \(argument): ForeverLM's chat does not create, rename or delete a \(command).")
        }
    }

    // MARK: GitHub CLI

    /// `gh` commands that only read, by group and subcommand. `api` and
    /// `status` are checked on their own.
    static let readOnlyGitHubCommands: [String: Set<String>] = [
        "repo": ["view", "list"],
        "pr": ["list", "view", "diff", "checks", "status"],
        "issue": ["list", "view", "status"],
        "search": ["repos", "code", "issues", "prs", "commits"],
        "run": ["list", "view"],
        "release": ["list", "view"],
        "workflow": ["list", "view"],
        "gist": ["list", "view"],
        "label": ["list"],
        "auth": ["status"],
        "org": ["list"],
    ]

    static func validateGitHubCLIArguments(_ arguments: [String]) throws {
        guard let group = arguments.first else {
            throw RequestError("run_github_cli needs arguments, such as [\"repo\", \"list\", \"--limit\", \"100\"] or [\"api\", \"repos/owner/name/contents/README.md\"].")
        }
        for argument in arguments {
            if argument == "--web" || argument == "-w" {
                throw RequestError("run_github_cli does not open a browser; read the result as text instead.")
            }
            if argument == "--show-token" || argument == "-t" && group == "auth" {
                throw RequestError("run_github_cli never shows the GitHub token.")
            }
        }
        if group == "status" { return }
        if group == "api" {
            try validateGitHubAPIArguments(Array(arguments.dropFirst()))
            return
        }
        guard let subcommands = readOnlyGitHubCommands[group] else {
            throw RequestError("run_github_cli runs GitHub's read commands only: api (GET), status, \(readOnlyGitHubCommands.keys.sorted().joined(separator: ", ")). ForeverLM's chat does not change anything on GitHub.")
        }
        guard arguments.count > 1, subcommands.contains(arguments[1]) else {
            throw RequestError("gh \(group) is read here with \(subcommands.sorted().joined(separator: ", ")) only: ForeverLM's chat does not change anything on GitHub.")
        }
    }

    /// `gh api` reads with GET. A field (`-f`, `-F`, `--input`) switches it to
    /// POST, and GraphQL can carry a mutation, so neither is taken.
    private static func validateGitHubAPIArguments(_ arguments: [String]) throws {
        guard let endpoint = arguments.first(where: { !$0.hasPrefix("-") }) else {
            throw RequestError("gh api needs an endpoint, such as repos/owner/name or user/repos?per_page=100.")
        }
        if endpoint == "graphql" || endpoint.hasSuffix("/graphql") {
            throw RequestError("run_github_cli reads GitHub's REST API only (GraphQL can change things). Use a REST endpoint such as repos/owner/name/commits.")
        }
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            let name = argument.split(separator: "=", maxSplits: 1).first.map(String.init) ?? argument
            if ["-f", "-F", "--field", "--raw-field", "--input"].contains(name)
                || (argument.hasPrefix("-f") && argument.count > 2 && !argument.hasPrefix("--"))
                || (argument.hasPrefix("-F") && argument.count > 2) {
                throw RequestError("gh api reads with GET only here; put parameters in the endpoint's query string instead, such as search/code?q=term+repo:owner/name.")
            }
            var method: String?
            if name == "-X" || name == "--method" {
                if argument.contains("=") {
                    method = argument.split(separator: "=", maxSplits: 1).last.map(String.init)
                } else if index + 1 < arguments.count {
                    method = arguments[index + 1]
                    index += 1
                } else {
                    method = ""
                }
            } else if argument.hasPrefix("-X") && argument.count > 2 {
                method = String(argument.dropFirst(2))
            }
            if let method, method.uppercased() != "GET" {
                throw RequestError("gh api reads with GET only: ForeverLM's chat does not change anything on GitHub.")
            }
            index += 1
        }
    }

    // MARK: Asking the learner

    /// The two things the learner allows, each once or for the rest of a chat.
    enum ApprovalKind: String, Equatable, Hashable, Sendable {
        case fileChange
        case shell

        var allowForChatLabel: String {
            switch self {
            case .fileChange: return "Allow file changes in this chat"
            case .shell: return "Allow commands in this chat"
            }
        }
    }

    /// Settings › Learning › Work without asking: changes and commands run at
    /// once, with no card. Only the learner turns it on, in Settings
    /// (`chat.works_without_asking`); a chat may only turn it off, or a page it
    /// read could talk it past the cards.
    static var skipsApprovals: Bool {
        Preferences.value(Prefs.Studio.chatSkipsApprovals)
    }

    enum ApprovalAnswer: Equatable, Sendable {
        case allowOnce
        case allowForChat
        case deny
    }

    /// One line of what the learner is shown: unchanged, removed or added.
    struct PreviewLine: Equatable, Sendable, Identifiable {
        enum Mark: Equatable, Sendable { case context, removed, added }
        let id: Int
        let mark: Mark
        let text: String
    }

    /// What the chat asks to do, as the card above the composer shows it.
    struct Approval: Equatable, Sendable, Identifiable {
        let id = UUID()
        let kind: ApprovalKind
        /// "Run a command", "Edit a file", "Create a file", "Replace a file".
        let title: String
        /// The command, or the file's path as the learner would write it.
        let subject: String
        /// One line under the subject: the folder a command runs in, or what a write does.
        let note: String?
        let preview: [PreviewLine]
        /// Lines left out of `preview`.
        let previewOmitted: Int
    }

    /// Lines a card shows before it says how many more there are.
    static let maxPreviewLines = 60

    /// Checks a change before the learner is asked, so an approved change
    /// does not then fail on a path that was always going to refuse it, and
    /// says what the card shows. Nil for a read.
    static func approval(for request: Request, home: String = NSHomeDirectory()) throws -> Approval? {
        switch request {
        case let .writeFile(path, content):
            let real = realPath(path)
            if isWithheld(real, home: home) || isWithheld(path, home: home) { throw RequestError(withheldMessage(path)) }
            var directory: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: real, isDirectory: &directory)
            if exists, directory.boolValue { throw RequestError("\(path) is a folder; write_local_file writes a file.") }
            let lines = content.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let shown = Array(lines.prefix(maxPreviewLines)).enumerated().map { PreviewLine(id: $0.offset, mark: .added, text: $0.element) }
            let note = exists
                ? "Replaces the whole file with \(lines.count) line\(lines.count == 1 ? "" : "s")."
                : "A new file of \(lines.count) line\(lines.count == 1 ? "" : "s")."
            return Approval(kind: .fileChange, title: exists ? "Replace a file" : "Create a file", subject: displayPath(path, home: home),
                            note: note, preview: shown, previewOmitted: max(0, lines.count - shown.count))
        case let .editFile(path, oldText, newText, replaceAll):
            let real = realPath(path)
            if isWithheld(real, home: home) || isWithheld(path, home: home) { throw RequestError(withheldMessage(path)) }
            guard let data = FileManager.default.contents(atPath: real) else {
                throw RequestError("\(path) could not be read. Create a new file with write_local_file instead.")
            }
            let text = String(decoding: data, as: UTF8.self)
            let count = occurrences(of: oldText, in: text)
            guard count > 0 else {
                throw RequestError("old_text is not in \(path). Read the file again with read_local_file and copy the text exactly, without line numbers.")
            }
            guard count == 1 || replaceAll else {
                throw RequestError("old_text occurs \(count) times in \(path). Include more of the surrounding lines so it is unique, or set replace_all to change every one.")
            }
            var preview: [PreviewLine] = []
            for line in oldText.split(separator: "\n", omittingEmptySubsequences: false) {
                preview.append(PreviewLine(id: preview.count, mark: .removed, text: String(line)))
            }
            for line in newText.split(separator: "\n", omittingEmptySubsequences: false) where !newText.isEmpty {
                preview.append(PreviewLine(id: preview.count, mark: .added, text: String(line)))
            }
            let shown = Array(preview.prefix(maxPreviewLines))
            return Approval(kind: .fileChange, title: "Edit a file", subject: displayPath(path, home: home),
                            note: count > 1 ? "Changes all \(count) places this text appears." : nil,
                            preview: shown, previewOmitted: preview.count - shown.count)
        case let .shell(command, directory, _, summary):
            let folder = directory.map { displayPath($0, home: home) } ?? "~"
            let note = [summary, "In \(folder)"].compactMap { $0 }.joined(separator: " · ")
            return Approval(kind: .shell, title: "Run a command", subject: command, note: note, preview: [], previewOmitted: 0)
        default:
            return nil
        }
    }

    /// Non-overlapping occurrences of `needle` in `text`.
    static func occurrences(of needle: String, in text: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        return text.components(separatedBy: needle).count - 1
    }

    /// The path with its symlinks resolved, `/private` kept; the path itself
    /// when it does not exist yet, with its nearest existing parent resolved.
    static func realPath(_ path: String) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        if realpath(path, &buffer) != nil { return String(cString: buffer) }
        let parent = (path as NSString).deletingLastPathComponent
        guard parent != path, !parent.isEmpty else { return path }
        return (realPath(parent) as NSString).appendingPathComponent((path as NSString).lastPathComponent)
    }

    static func displayPath(_ path: String, home: String) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// The learner sent a message instead of answering the card.
    static func supersededMessage(_ kind: ApprovalKind) -> String {
        let what = kind == .fileChange ? "file change was not made" : "command did not run"
        return "This \(what): the learner sent a message instead of answering. Read that message first, and ask for this again only if it is still needed."
    }

    static func declinedMessage(_ kind: ApprovalKind) -> String {
        switch kind {
        case .fileChange:
            return "The learner declined this file change, so nothing was written. Do not try it another way; ask what they would like instead."
        case .shell:
            return "The learner declined this command, so it did not run. Do not try it another way; ask what they would like instead."
        }
    }

    // MARK: Results

    /// The start of a long output and a line saying how much was left out.
    static func capped(_ text: String, limit: Int = outputCharacterLimit, hint: String) -> String {
        guard text.count > limit else { return text }
        let kept = text.prefix(limit)
        return "\(kept)\n… [\(text.count - limit) more characters left out. \(hint)]"
    }

    // MARK: Activity rows

    static func activityTitle(toolName: String) -> String? {
        switch toolName {
        case listFolderTool: return "Listed folder"
        case readFileTool: return "Read file"
        case searchFilesTool: return "Searched files"
        case gitTool: return "Ran git"
        case githubCLITool: return "Read GitHub"
        case writeFileTool: return "Wrote file"
        case editFileTool: return "Edited file"
        case shellTool: return "Ran command"
        case sourcePDFTool: return "Found PDF"
        default: return nil
        }
    }

    static func activityDetail(toolName: String, arguments: [String: Any]) -> String? {
        switch toolName {
        case listFolderTool, readFileTool, writeFileTool, editFileTool:
            return shortPath(arguments["path"] as? String)
        case shellTool:
            if let summary = trimmed(arguments["description"] as? String) { return summary }
            guard let command = trimmed(arguments["command"] as? String) else { return nil }
            return command.count > 60 ? String(command.prefix(59)) + "…" : command
        case searchFilesTool:
            guard let pattern = trimmed(arguments["pattern"] as? String) else { return shortPath(arguments["path"] as? String) }
            if let folder = shortPath(arguments["path"] as? String) { return "\"\(pattern)\" in \(folder)" }
            return "\"\(pattern)\""
        case gitTool:
            let words = (arguments["arguments"] as? [Any])?.compactMap { $0 as? String } ?? []
            let line = (["git"] + words).joined(separator: " ")
            return line.count > 60 ? String(line.prefix(59)) + "…" : line
        case githubCLITool:
            let words = (arguments["arguments"] as? [Any])?.compactMap { $0 as? String } ?? []
            let line = (["gh"] + words).joined(separator: " ")
            return line.count > 60 ? String(line.prefix(59)) + "…" : line
        default:
            return nil
        }
    }

    private static func shortPath(_ raw: String?) -> String? {
        guard let text = trimmed(raw) else { return nil }
        let home = NSHomeDirectory()
        let shown = text.hasPrefix(home) ? "~" + text.dropFirst(home.count) : text
        return shown.count > 60 ? "…" + String(shown.suffix(59)) : shown
    }

    // MARK: Argument helpers

    private static func trimmed(_ value: String?) -> String? {
        let text = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return text.isEmpty ? nil : text
    }

    private static func intArgument(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }

    private static func stringArray(_ value: Any?, tool: String) throws -> [String] {
        let items: [String]
        if let array = value as? [Any] {
            items = array.compactMap { $0 as? String }
        } else if let text = value as? String {
            items = text.split(whereSeparator: \.isWhitespace).map(String.init)
        } else {
            items = []
        }
        guard !items.isEmpty else {
            throw RequestError("\(tool) needs arguments: the command's words as an array of strings.")
        }
        return items
    }

    // MARK: Tool specs

    /// The tools as the model reads them. What it is told about the learner's
    /// yes follows the setting: with no card, nobody reads a command before it
    /// runs, so the model is asked for the care the card stood for.
    static func toolSpecs(skipsApprovals: Bool = ChatLocalComputer.skipsApprovals) -> [AIToolSpec] {
        let writeRule = skipsApprovals
            ? "It is written at once, without asking the learner: replace a file only when what they asked for needs it, and say which files you wrote."
            : "The learner sees the file's path and text and must allow it before anything is written, so call it once with the finished content rather than in pieces."
        let editRule = skipsApprovals
            ? "The change is written at once, without asking the learner, so change only what they asked for and say what you changed."
            : "The learner sees the lines removed and added and must allow the change before it is written."
        let shellRule = skipsApprovals
            ? "It runs at once, without asking the learner. Delete, overwrite, publish or send something only when they asked for that; otherwise ask in your reply first. Prefer"
            : "The learner sees the exact command and the folder and must allow it before it runs, so prefer"
        return [
            AIToolSpec(
                name: listFolderTool,
                description: """
                List a folder on the learner's Mac: its files and subfolders with sizes. Use it to find your way around anything on disk outside the ForeverLM library, such as a code repository in ~/Developer, a folder of notes, or a download. Paths are absolute or start with ~/ (the learner's home); with no path it lists home. Hidden files are left out unless include_hidden is true, and generated folders (.git, node_modules, build caches) are shown but not walked into. A folder that is a git repository says so: read its history with run_git.
                """,
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "The folder, such as ~/Developer/GitHub/project. Omit for the learner's home."],
                        "depth": ["type": "integer", "minimum": 1, "maximum": maxListDepth, "description": "How many levels to walk (default \(defaultListDepth), at most \(maxListDepth))."],
                        "include_hidden": ["type": "boolean", "description": "Also list names starting with a dot."],
                    ] as [String: Any],
                ]
            ),
            AIToolSpec(
                name: readFileTool,
                description: """
                Read a text file on the learner's Mac (source code, Markdown, JSON, CSV, logs, configuration), or the text of a PDF. Lines come back numbered; a long file is read in parts with offset and limit, and the result says where the next part starts. Paths are absolute or start with ~/. Find files with list_local_folder or search_local_files first. Credentials are withheld (SSH and GPG keys, keychains, tokens, .env files, browser profiles): when a read says a path is withheld, tell the learner rather than looking for another way in. A folder the learner has not let ForeverLM read (Documents, Desktop, Downloads) may ask them in a macOS dialog the first time.
                """,
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "The file, such as ~/Developer/GitHub/project/README.md."],
                        "offset": ["type": "integer", "minimum": 1, "description": "The first line to read, counted from 1 (default 1)."],
                        "limit": ["type": "integer", "minimum": 1, "maximum": maxReadLines, "description": "Lines to read (default \(defaultReadLines), at most \(maxReadLines))."],
                    ] as [String: Any],
                    "required": ["path"],
                ]
            ),
            AIToolSpec(
                name: sourcePDFTool,
                description: """
                Get the path of a library source's PDF on the learner's Mac, by its source_id (from the attached catalog or a search result; it need not be attached). Use it when a command or script needs the file itself, such as cropping a page for a slide; never search the disk for a library paper. To look at a figure or a page use inspect_paper_figure or show_source_image, and for its text the source tools: they need no path. Read the file only: never move, change or delete it.
                """,
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "source_id": ["type": "string", "description": "The source's id."],
                    ] as [String: Any],
                    "required": ["source_id"],
                ]
            ),
            AIToolSpec(
                name: searchFilesTool,
                description: """
                Search the text of files under a folder on the learner's Mac, like grep: every matching line with its file and line number. The pattern is an extended regular expression (plain words work). Narrow it with glob, a file-name pattern such as *.swift or *.md. Binary files, .git and generated folders are skipped, and withheld credential files are never searched.
                """,
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "The folder (or one file) to search, such as ~/Developer/GitHub/project."],
                        "pattern": ["type": "string", "description": "The text or extended regular expression to find."],
                        "glob": ["type": "string", "description": "Only files whose names match, such as *.py."],
                        "ignore_case": ["type": "boolean", "description": "Match regardless of case."],
                        "limit": ["type": "integer", "minimum": 1, "maximum": maxSearchResults, "description": "Matching lines to return (default \(defaultSearchResults), at most \(maxSearchResults))."],
                    ] as [String: Any],
                    "required": ["path", "pattern"],
                ]
            ),
            AIToolSpec(
                name: gitTool,
                description: """
                Run one of git's read commands in a repository on the learner's Mac and get its output: status, log, show, diff, blame, grep, ls-files, ls-tree, shortlog, describe, rev-parse, branch and tag (listing), remote -v, stash list, reflog and the like. Pass the command's words as arguments, for example ["log", "--oneline", "-30"], ["show", "HEAD~2", "--stat"], ["diff", "main...feature"] or ["show", "HEAD:src/app.py"]. Nothing that changes the repository runs (no commit, checkout, reset, fetch or push). Use it to see what changed in a project, who changed it and why, or a file as it was in another commit.
                """,
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "repository": ["type": "string", "description": "The repository's folder (or any folder inside it), such as ~/Developer/GitHub/project."],
                        "arguments": ["type": "array", "items": ["type": "string"], "description": "git's arguments after `git`, one word per item, such as [\"log\", \"--oneline\", \"-20\", \"--\", \"src\"]."] as [String: Any],
                    ] as [String: Any],
                    "required": ["repository", "arguments"],
                ]
            ),
            AIToolSpec(
                name: githubCLITool,
                description: """
                Read GitHub as the learner, through the GitHub CLI (gh) signed in on this Mac. It sees every repository the learner's own GitHub account can, private ones included, which is more than the ForeverLM GitHub plugin (list_github_repositories and the other *_github_* tools) sees: that reaches only repositories the ForeverLM GitHub App is installed on. When a plugin read cannot reach a repository, use this instead. Read commands only: api with GET (REST, e.g. ["api", "repos/owner/name/contents/path/file.py"], ["api", "user/repos?per_page=100&sort=updated"], ["api", "search/code?q=term+repo:owner/name"]), repo list/view, pr list/view/diff/checks, issue list/view, search repos/code/issues/prs/commits, run list/view, release list/view, gist list/view, and status. Name a repository with -R owner/name, or set directory to a local clone. Nothing that changes GitHub runs. If gh is missing or signed out, say so and suggest the learner run `gh auth login` in Terminal; a repository that is also cloned on this Mac can be read with the local file tools.
                """,
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "arguments": ["type": "array", "items": ["type": "string"], "description": "gh's arguments after `gh`, one word per item, such as [\"pr\", \"list\", \"-R\", \"owner/name\", \"--state\", \"all\"]."] as [String: Any],
                        "directory": ["type": "string", "description": "A local clone to run in, so gh knows the repository without -R."],
                    ] as [String: Any],
                    "required": ["arguments"],
                ]
            ),
            AIToolSpec(
                name: writeFileTool,
                description: """
                Create a file on the learner's Mac, or replace one with new text. \(writeRule) Folders on the way are made. To change part of an existing file, use edit_local_file instead, which shows only what changes. Paths are absolute or start with ~/. Credential files are withheld and never written.
                """,
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "The file to write, such as ~/Developer/GitHub/project/notes.md."],
                        "content": ["type": "string", "description": "The file's whole text."],
                    ] as [String: Any],
                    "required": ["path", "content"],
                ]
            ),
            AIToolSpec(
                name: editFileTool,
                description: """
                Change part of a text file on the learner's Mac by replacing exact text. Read the file with read_local_file first and copy old_text exactly as it appears, without line numbers, with enough surrounding lines that it occurs once (or set replace_all). \(editRule) Make one focused change per call.
                """,
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "The file to change."],
                        "old_text": ["type": "string", "description": "The exact text to replace."],
                        "new_text": ["type": "string", "description": "The text to put in its place; empty deletes old_text."],
                        "replace_all": ["type": "boolean", "description": "Replace every occurrence instead of requiring exactly one."],
                    ] as [String: Any],
                    "required": ["path", "old_text", "new_text"],
                ]
            ),
            AIToolSpec(
                name: shellTool,
                description: """
                Run a shell command on the learner's Mac (zsh, as in Terminal, with their PATH) and get what it printed: build or test a project, run a script, install a package, move files, commit with git. \(shellRule) the read tools (list_local_folder, read_local_file, search_local_files, run_git, run_github_cli) for looking around, and keep to one clear command per call. It cannot read input: pass flags that skip prompts. It stops after timeout_seconds. Never use it to read or send credentials (keys, tokens, .env files, keychains).
                """,
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "command": ["type": "string", "description": "The command line, such as npm test or python3 scripts/export.py --out data.json."],
                        "directory": ["type": "string", "description": "The folder to run in (default the learner's home)."],
                        "timeout_seconds": ["type": "integer", "minimum": 1, "maximum": maxShellTimeoutSeconds, "description": "Seconds before it is stopped (default \(defaultShellTimeoutSeconds), at most \(maxShellTimeoutSeconds))."],
                        "description": ["type": "string", "description": "Five words or fewer saying what the command does, shown to the learner."],
                    ] as [String: Any],
                    "required": ["command"],
                ]
            ),
        ]
    }
}

/// The Mac's side of `ChatLocalComputer`: answers one request. Never throws: a
/// read that failed says why in its outcome.
protocol ChatLocalComputerRunner: AnyObject, Sendable {
    func run(_ request: ChatLocalComputer.Request) async -> ChatLocalComputer.Outcome
}
