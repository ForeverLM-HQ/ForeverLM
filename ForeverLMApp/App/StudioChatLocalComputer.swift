#if os(macOS)
import Foundation
import PDFKit

/// Answers the chat's local computer tools (`ChatLocalComputer`) on this Mac:
/// folder listings and file reads straight from disk, searches through
/// `/usr/bin/grep`, git's read commands through `/usr/bin/git`, and GitHub
/// through the learner's own `gh`.
///
/// Every path is resolved through its symlinks before the withheld check, so a
/// link inside a project cannot lead a read into `~/.ssh`. The app is not
/// sandboxed; macOS itself still asks the learner before ForeverLM first reads
/// Documents, Desktop or Downloads, and a refusal there comes back as a result
/// that says how to allow it.
final class StudioChatLocalComputer: ChatLocalComputerRunner, @unchecked Sendable {
    private let home: String
    private let fileManager = FileManager.default

    init(home: String = NSHomeDirectory()) {
        self.home = (home as NSString).standardizingPath
    }

    func run(_ request: ChatLocalComputer.Request) async -> ChatLocalComputer.Outcome {
        switch request {
        case let .listFolder(path, depth, includeHidden):
            return await Task.detached(priority: .userInitiated) { [self] in
                listFolder(path, depth: depth, includeHidden: includeHidden)
            }.value
        case let .readFile(path, offset, limit):
            return await Task.detached(priority: .userInitiated) { [self] in
                readFile(path, offset: offset, limit: limit)
            }.value
        case let .search(path, pattern, glob, ignoreCase, limit):
            return await search(path, pattern: pattern, glob: glob, ignoreCase: ignoreCase, limit: limit)
        case let .git(repository, arguments):
            return await git(repository, arguments: arguments)
        case let .githubCLI(arguments, directory):
            return await githubCLI(arguments, directory: directory)
        case let .writeFile(path, content):
            return await Task.detached(priority: .userInitiated) { [self] in
                writeFile(path, content: content)
            }.value
        case let .editFile(path, oldText, newText, replaceAll):
            return await Task.detached(priority: .userInitiated) { [self] in
                editFile(path, oldText: oldText, newText: newText, replaceAll: replaceAll)
            }.value
        case let .shell(command, directory, timeoutSeconds, _):
            return await shell(command, directory: directory, timeoutSeconds: timeoutSeconds)
        }
    }

    // MARK: Changes (each allowed by the learner first)

    private func writeFile(_ path: String, content: String) -> ChatLocalComputer.Outcome {
        let real = ChatLocalComputer.realPath(path)
        if ChatLocalComputer.isWithheld(real, home: home) || ChatLocalComputer.isWithheld(path, home: home) {
            return failure(ChatLocalComputer.withheldMessage(path))
        }
        let existed = fileManager.fileExists(atPath: real)
        do {
            try fileManager.createDirectory(atPath: (real as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            try Data(content.utf8).write(to: URL(fileURLWithPath: real), options: .atomic)
        } catch {
            return failure("\(path) could not be written: \(error.localizedDescription)")
        }
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false).count
        return ChatLocalComputer.Outcome(text: "\(existed ? "Replaced" : "Created") \(displayPath(real)) (\(lines) lines, \(Self.size(content.utf8.count))).", isError: false)
    }

    private func editFile(_ path: String, oldText: String, newText: String, replaceAll: Bool) -> ChatLocalComputer.Outcome {
        let real = ChatLocalComputer.realPath(path)
        if ChatLocalComputer.isWithheld(real, home: home) || ChatLocalComputer.isWithheld(path, home: home) {
            return failure(ChatLocalComputer.withheldMessage(path))
        }
        guard let data = fileManager.contents(atPath: real) else {
            return failure("\(path) could not be read.")
        }
        let text = String(decoding: data, as: UTF8.self)
        let count = ChatLocalComputer.occurrences(of: oldText, in: text)
        guard count > 0 else {
            return failure("old_text is no longer in \(path); the file changed since it was read. Read it again.")
        }
        guard count == 1 || replaceAll else {
            return failure("old_text now occurs \(count) times in \(path). Read it again and include more context.")
        }
        let updated = replaceAll
            ? text.replacingOccurrences(of: oldText, with: newText)
            : text.replacingCharacters(in: text.range(of: oldText)!, with: newText)
        do {
            try Data(updated.utf8).write(to: URL(fileURLWithPath: real), options: .atomic)
        } catch {
            return failure("\(path) could not be written: \(error.localizedDescription)")
        }
        return ChatLocalComputer.Outcome(text: "Edited \(displayPath(real)): \(count) replacement\(count == 1 ? "" : "s").", isError: false)
    }

    private func shell(_ command: String, directory: String?, timeoutSeconds: Int) async -> ChatLocalComputer.Outcome {
        var folder = home
        if let directory {
            switch checkedRealPath(directory) {
            case .failure(let outcome): return outcome
            case .success(let value): folder = isDirectory(value) ? value : (value as NSString).deletingLastPathComponent
            }
        }
        // A login shell, so the learner's PATH and tools are there as in
        // Terminal; stdin is empty, so a prompt fails instead of waiting.
        let result = await CodeProcess.run(
            executable: "/bin/zsh",
            arguments: ["-l", "-c", command],
            environment: commandEnvironment(extra: [
                "GIT_TERMINAL_PROMPT": "0", "GH_PROMPT_DISABLED": "1", "PAGER": "cat", "GIT_PAGER": "cat",
                "NO_COLOR": "1", "CI": "1", "SHELL": "/bin/zsh",
            ]),
            directory: folder,
            timeout: TimeInterval(timeoutSeconds),
            captureLimit: 2_000_000
        )
        if let launchError = result.launchError { return failure("The command could not start: \(launchError)") }
        if result.cancelled { return failure("The command was stopped.") }
        let stdout = result.stdout
        let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = "$ \(command)\n(in \(displayPath(folder)))\n"
        if !stdout.isEmpty { text += ChatLocalComputer.capped(stdout, limit: 40_000, hint: "Pipe the output through head or tail, or write it to a file and read it.") }
        if !stderr.isEmpty { text += (stdout.isEmpty ? "" : "\n") + "[stderr]\n" + ChatLocalComputer.capped(stderr, limit: 12_000, hint: "Narrow the command.") }
        if stdout.isEmpty, stderr.isEmpty { text += "(printed nothing)" }
        if result.timedOut {
            return ChatLocalComputer.Outcome(text: text + "\n[stopped after \(timeoutSeconds) seconds]", isError: true)
        }
        let status = result.status.map(String.init) ?? "signal"
        text += "\n[exit status \(status)]"
        return ChatLocalComputer.Outcome(text: text, isError: result.status != 0)
    }

    // MARK: Paths

    private func failure(_ text: String) -> ChatLocalComputer.Outcome {
        ChatLocalComputer.Outcome(text: "Error: \(text)", isError: true)
    }

    private enum CheckedPath {
        case success(String)
        case failure(ChatLocalComputer.Outcome)
    }

    /// The real path, or the failure to return instead.
    private func checkedRealPath(_ path: String) -> CheckedPath {
        guard fileManager.fileExists(atPath: path) else {
            return .failure(failure("\(path) does not exist. List its parent folder with list_local_folder to see what is there."))
        }
        let real = CodeProcess.realPath(URL(fileURLWithPath: path)).path
        if ChatLocalComputer.isWithheld(real, home: home) || ChatLocalComputer.isWithheld(path, home: home) {
            return .failure(failure(ChatLocalComputer.withheldMessage(path)))
        }
        return .success(real)
    }

    private func isDirectory(_ path: String) -> Bool {
        var directory: ObjCBool = false
        return fileManager.fileExists(atPath: path, isDirectory: &directory) && directory.boolValue
    }

    private func permissionMessage(_ path: String) -> String {
        "macOS has not let ForeverLM read \(path). The learner can allow it in System Settings › Privacy & Security › Files and Folders (or Full Disk Access) and ask again."
    }

    private func displayPath(_ path: String) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    // MARK: Listing

    private func listFolder(_ path: String, depth: Int, includeHidden: Bool) -> ChatLocalComputer.Outcome {
        let real: String
        switch checkedRealPath(path) {
        case .failure(let outcome): return outcome
        case .success(let value): real = value
        }
        guard isDirectory(real) else {
            return failure("\(path) is a file, not a folder. Read it with read_local_file.")
        }
        do {
            _ = try fileManager.contentsOfDirectory(atPath: real)
        } catch {
            return failure(permissionMessage(path))
        }

        var lines: [String] = []
        var truncated = false
        walk(URL(fileURLWithPath: real), prefix: "", level: 1, depth: depth, includeHidden: includeHidden, lines: &lines, truncated: &truncated)

        var header = "Folder \(displayPath(real))"
        if fileManager.fileExists(atPath: real + "/.git") {
            header += " — a git repository: read its history with run_git."
        }
        var text = header + "\n" + (lines.isEmpty ? "(empty)" : lines.joined(separator: "\n"))
        if truncated {
            text += "\n… [stopped at \(ChatLocalComputer.maxListEntries) entries; list a subfolder or lower depth to see the rest]"
        }
        return ChatLocalComputer.Outcome(text: text, isError: false)
    }

    private func walk(_ folder: URL, prefix: String, level: Int, depth: Int, includeHidden: Bool, lines: inout [String], truncated: inout Bool) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let children = try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: []) else {
            lines.append("\(prefix)  (could not be read)")
            return
        }
        let sorted = children
            .filter { includeHidden || !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        for child in sorted {
            guard lines.count < ChatLocalComputer.maxListEntries else {
                truncated = true
                return
            }
            let name = child.lastPathComponent
            let values = try? child.resourceValues(forKeys: Set(keys))
            let relative = prefix + name
            if ChatLocalComputer.isWithheld(child.path, home: home) {
                lines.append("\(relative)\(values?.isDirectory == true ? "/" : "")  [withheld]")
                continue
            }
            if values?.isSymbolicLink == true {
                let target = (try? fileManager.destinationOfSymbolicLink(atPath: child.path)) ?? "?"
                lines.append("\(relative) -> \(target)")
                continue
            }
            if values?.isDirectory == true {
                let unwalked = ChatLocalComputer.unwalkedFolderNames.contains(name)
                lines.append("\(relative)/\(unwalked && level < depth ? "  (not walked)" : "")")
                if level < depth, !unwalked {
                    walk(child, prefix: relative + "/", level: level + 1, depth: depth, includeHidden: includeHidden, lines: &lines, truncated: &truncated)
                }
            } else {
                lines.append("\(relative)  \(Self.size(values?.fileSize ?? 0))")
            }
        }
    }

    private static func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }

    // MARK: Reading

    private static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp", "ico", "icns"]

    private func readFile(_ path: String, offset: Int, limit: Int) -> ChatLocalComputer.Outcome {
        let real: String
        switch checkedRealPath(path) {
        case .failure(let outcome): return outcome
        case .success(let value): real = value
        }
        guard !isDirectory(real) else {
            return failure("\(path) is a folder. List it with list_local_folder.")
        }
        let ext = (real as NSString).pathExtension.lowercased()
        let attributes = try? fileManager.attributesOfItem(atPath: real)
        let bytes = (attributes?[.size] as? NSNumber)?.intValue ?? 0

        if ext == "pdf" {
            guard let document = PDFDocument(url: URL(fileURLWithPath: real)) else {
                return failure("\(path) could not be opened as a PDF.")
            }
            let text = (0..<document.pageCount)
                .compactMap { document.page(at: $0)?.string }
                .enumerated()
                .map { "[Page \($0.offset + 1)]\n\($0.element)" }
                .joined(separator: "\n\n")
            guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return failure("\(path) is a PDF with no text layer (a scan). Import it into the library to have its pages read.")
            }
            return numbered(text, path: real, offset: offset, limit: limit, note: "PDF, \(document.pageCount) pages")
        }
        if Self.imageExtensions.contains(ext) {
            return failure("\(path) is an image (\(Self.size(bytes))). read_local_file reads text; describe it from its name, or import it into the library to look at it.")
        }
        guard bytes <= ChatLocalComputer.maxReadBytes else {
            return failure("\(path) is \(Self.size(bytes)), more than read_local_file reads. Search it with search_local_files instead.")
        }
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: real))
        } catch {
            return failure(permissionMessage(path))
        }
        if data.prefix(8_192).contains(0) {
            return failure("\(path) is a binary file (\(Self.size(bytes))), not text.")
        }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return numbered(text, path: real, offset: offset, limit: limit, note: nil)
    }

    private func numbered(_ text: String, path: String, offset: Int, limit: Int, note: String?) -> ChatLocalComputer.Outcome {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let total = lines.count
        guard offset <= max(total, 1) else {
            return failure("\(displayPath(path)) has \(total) lines; offset \(offset) is past its end.")
        }
        let start = offset - 1
        let end = min(start + limit, total)
        let width = String(end).count
        var body = ""
        var characters = 0
        var last = start
        for index in start..<end {
            var line = String(lines[index])
            if line.hasSuffix("\r") { line.removeLast() }
            if line.count > ChatLocalComputer.maxLineCharacters {
                line = String(line.prefix(ChatLocalComputer.maxLineCharacters)) + " … [line cut]"
            }
            let number = String(index + 1)
            let row = String(repeating: " ", count: max(0, width - number.count)) + number + "\t" + line + "\n"
            if characters + row.count > ChatLocalComputer.outputCharacterLimit, index > start { break }
            body += row
            characters += row.count
            last = index + 1
        }
        var header = displayPath(path)
        if let note { header += " (\(note))" }
        var footer: String
        if last < total {
            footer = "[Lines \(offset)–\(last) of \(total). Continue with offset \(last + 1).]"
        } else {
            footer = "[Lines \(offset)–\(last) of \(total); end of file.]"
        }
        if total == 0 || (total == 1 && lines[0].isEmpty) { footer = "[Empty file.]" }
        return ChatLocalComputer.Outcome(text: "\(header)\n\(body)\(footer)", isError: false)
    }

    // MARK: Searching

    private func search(_ path: String, pattern: String, glob: String?, ignoreCase: Bool, limit: Int) async -> ChatLocalComputer.Outcome {
        let real: String
        switch checkedRealPath(path) {
        case .failure(let outcome): return outcome
        case .success(let value): real = value
        }
        var arguments = ["-rnIE", "-m", "50", "--color=never"]
        if ignoreCase { arguments.append("-i") }
        for name in ChatLocalComputer.unwalkedFolderNames.sorted() {
            arguments.append("--exclude-dir=\(name)")
        }
        for folder in ChatLocalComputer.withheldHomeFolders {
            arguments.append("--exclude-dir=\((folder as NSString).lastPathComponent)")
        }
        for name in ChatLocalComputer.withheldFileNames.sorted() {
            arguments.append("--exclude=\(name)")
        }
        arguments += ["--exclude=.env", "--exclude=.env.*", "--exclude=id_*"]
        for ext in ChatLocalComputer.withheldFileExtensions.sorted() {
            arguments.append("--exclude=*.\(ext)")
        }
        if let glob { arguments.append("--include=\(glob)") }
        arguments += ["-e", pattern, "--", real]

        let result = await CodeProcess.run(
            executable: "/usr/bin/grep",
            arguments: arguments,
            environment: ["PATH": "/usr/bin:/bin", "LC_ALL": "en_US.UTF-8"],
            directory: nil,
            timeout: ChatLocalComputer.commandTimeoutSeconds,
            captureLimit: 4_000_000
        )
        if let launchError = result.launchError { return failure("grep could not start: \(launchError)") }
        if result.cancelled { return failure("The search was stopped.") }
        if result.status == 2, result.stdout.isEmpty {
            let reason = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if reason.contains("Operation not permitted") { return failure(permissionMessage(path)) }
            return failure("grep failed: \(reason.isEmpty ? "no reason given" : String(reason.prefix(600)))")
        }

        var matches: [String] = []
        var more = 0
        for line in result.stdout.split(separator: "\n") {
            let file = line.split(separator: ":", maxSplits: 1).first.map(String.init) ?? ""
            if ChatLocalComputer.isWithheld(file, home: home) { continue }
            if matches.count >= limit { more += 1; continue }
            var shown = displayPath(String(line))
            if shown.count > 400 { shown = String(shown.prefix(400)) + " … [line cut]" }
            matches.append(shown)
        }
        guard !matches.isEmpty else {
            let note = result.timedOut ? " before the search timed out; search a smaller folder" : ""
            return ChatLocalComputer.Outcome(text: "No lines match \"\(pattern)\" under \(displayPath(real))\(glob.map { " in \($0) files" } ?? "")\(note).", isError: false)
        }
        var text = matches.joined(separator: "\n")
        if more > 0 { text += "\n… [\(more) more matching lines; narrow path, glob or pattern]" }
        if result.timedOut { text += "\n… [the search timed out; results are partial]" }
        return ChatLocalComputer.Outcome(text: text, isError: false)
    }

    // MARK: git

    private func git(_ repository: String, arguments: [String]) async -> ChatLocalComputer.Outcome {
        let real: String
        switch checkedRealPath(repository) {
        case .failure(let outcome): return outcome
        case .success(let value): real = value
        }
        let folder = isDirectory(real) ? real : (real as NSString).deletingLastPathComponent
        // Configuration that runs programs is switched off for every call:
        // a repository's own config could name an fsmonitor hook or a pager.
        let fixed = [
            "-C", folder, "--no-pager",
            "-c", "core.fsmonitor=false", "-c", "core.pager=cat", "-c", "color.ui=never",
            "-c", "diff.external=", "-c", "core.sshCommand=false", "-c", "credential.helper=",
        ]
        let result = await CodeProcess.run(
            executable: "/usr/bin/git",
            arguments: fixed + arguments,
            environment: commandEnvironment(extra: ["GIT_TERMINAL_PROMPT": "0", "GIT_PAGER": "cat", "GIT_OPTIONAL_LOCKS": "0"]),
            directory: folder,
            timeout: ChatLocalComputer.commandTimeoutSeconds
        )
        return commandOutcome(result, command: "git " + arguments.joined(separator: " "),
                              hint: "Narrow the command: a path after --, -n with a count, or --stat instead of the full diff.")
    }

    // MARK: GitHub CLI

    private static let ghCandidates = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", "/usr/bin/gh"]

    private func githubCLI(_ arguments: [String], directory: String?) async -> ChatLocalComputer.Outcome {
        guard let gh = Self.ghCandidates.first(where: { fileManager.isExecutableFile(atPath: $0) }) else {
            return failure("The GitHub CLI (gh) is not installed on this Mac. The learner can install it with `brew install gh` and sign in with `gh auth login` in Terminal; until then, read GitHub with the ForeverLM GitHub plugin tools, or a local clone with list_local_folder and run_git.")
        }
        var folder: String?
        if let directory {
            switch checkedRealPath(directory) {
            case .failure(let outcome): return outcome
            case .success(let value): folder = isDirectory(value) ? value : (value as NSString).deletingLastPathComponent
            }
        }
        let result = await CodeProcess.run(
            executable: gh,
            arguments: arguments,
            environment: commandEnvironment(extra: [
                "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "GH_PAGER": "cat",
                "NO_COLOR": "1", "GH_SPINNER_DISABLED": "1", "GIT_TERMINAL_PROMPT": "0",
            ]),
            directory: folder ?? home,
            timeout: ChatLocalComputer.commandTimeoutSeconds
        )
        var outcome = commandOutcome(result, command: "gh " + arguments.joined(separator: " "),
                                     hint: "Narrow the request: --limit, --json with fewer fields, or a smaller per_page.")
        if outcome.isError, result.stderr.contains("gh auth login") || result.stderr.contains("not logged") {
            outcome.text += "\nThe GitHub CLI on this Mac is not signed in. The learner can run `gh auth login` in Terminal."
        }
        return outcome
    }

    // MARK: Commands

    private func commandEnvironment(extra: [String: String]) -> [String: String] {
        var environment = [
            "HOME": home,
            "PATH": "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8",
            "TERM": "dumb",
        ]
        if let user = ProcessInfo.processInfo.environment["USER"] { environment["USER"] = user }
        if let developer = ProcessInfo.processInfo.environment["DEVELOPER_DIR"] { environment["DEVELOPER_DIR"] = developer }
        environment.merge(extra) { _, new in new }
        return environment
    }

    private func commandOutcome(_ result: CodeProcess.Result, command: String, hint: String) -> ChatLocalComputer.Outcome {
        if let launchError = result.launchError { return failure("\(command) could not start: \(launchError)") }
        if result.cancelled { return failure("\(command) was stopped.") }
        let stdout = result.stdout
        let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if result.timedOut {
            return failure("\(command) ran past \(Int(ChatLocalComputer.commandTimeoutSeconds)) seconds and was stopped. \(hint)\n\(ChatLocalComputer.capped(stdout, limit: 8_000, hint: hint))")
        }
        guard result.status == 0 else {
            let reason = stderr.isEmpty ? stdout : stderr
            return failure("\(command) exited with status \(result.status.map(String.init) ?? "signal"): \(ChatLocalComputer.capped(reason, limit: 4_000, hint: hint))")
        }
        var text = stdout.isEmpty ? "(\(command) printed nothing)" : ChatLocalComputer.capped(stdout, hint: hint)
        if !stderr.isEmpty, !stdout.isEmpty { text += "\n[stderr] \(String(stderr.prefix(2_000)))" }
        return ChatLocalComputer.Outcome(text: text, isError: false)
    }
}
#endif
