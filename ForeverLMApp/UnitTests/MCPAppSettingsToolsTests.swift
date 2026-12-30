import Foundation
import Testing
import AppKit
@testable import ForeverLM

#if os(macOS)

/// The Settings-parity tools (`MCPTools+AppSettings.swift` and its two
/// siblings): every control in the Settings window has a chat equivalent, so
/// the pane is never the only place a setting can be changed.
@Suite("MCP app settings tools", .serialized)
struct MCPAppSettingsToolsTests {

    private func payload(_ text: String) throws -> [String: Any] {
        guard let object = try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
            throw MCPError.invalidInput("Expected a JSON object, got: \(text.prefix(200))")
        }
        return object
    }

    @Test("Every Settings-parity tool is registered once, and its readers are marked read-only")
    func registered() throws {
        let names = MCPToolRegistry(store: MCPDataStore()).tools.map(\.name)
        let parity = MCPToolRegistry.settingsParityToolDefs.map(\.name)
        #expect(Set(parity).count == parity.count, "a Settings-parity tool is declared twice")
        for name in parity {
            #expect(names.filter { $0 == name }.count == 1, "\(name) is registered \(names.filter { $0 == name }.count) times")
        }
        for name in MCPToolRegistry.settingsParityReadOnlyToolNames {
            #expect(parity.contains(name), "\(name) is marked read-only but not declared")
            #expect(MCPToolRegistry.annotations(for: name)["readOnlyHint"] as? Bool == true)
        }
        #expect(MCPToolRegistry.annotations(for: "set_app_setting")["readOnlyHint"] as? Bool == false)
    }

    @Test("Chat skill instructions and the tutoring method use the Learning settings and can be reset")
    @MainActor
    func learningSkills() async throws {
        let name = "MCPAppSettingsToolsTests." + UUID().uuidString
        let storage = try #require(UserDefaults(suiteName: name))
        defer { storage.removePersistentDomain(forName: name) }
        try await Preferences.$binding.withValue(PreferenceStorageBinding(backing: storage)) {
            let entries = MCPDataStore.appSettingsCatalog()
            for skill in LearningChatSkill.allCases {
                let entry = try #require(entries.first { $0.id == "learning.skill." + skill.rawValue })
                try await entry.write("  Ask me for an example.  ")
                let saved = await entry.read()
                #expect(saved as? String == "Ask me for an example.")
                #expect(skill.configured.instructions == "Ask me for an example.")
                try await entry.write("")
                #expect(skill.configured == skill.defaults)
            }
            let method = try #require(entries.first { $0.id == "learning.prof.socratic_tutor" })
            try await method.write(true)
            #expect(Preferences.value(Prefs.Memory.profSocraticTutor))
            try await method.write(false)
            #expect(!Preferences.value(Prefs.Memory.profSocraticTutor))
        }
    }

    @Test("The catalog has unique ids, and every choice's value is one of its own options")
    @MainActor
    func catalogIsConsistent() async throws {
        let entries = MCPDataStore.appSettingsCatalog()
        let ids = entries.map(\.id)
        #expect(Set(ids).count == ids.count, "duplicate setting ids: \(ids)")
        for entry in entries {
            let row = await entry.payload(includeOptions: true)
            guard row["type"] as? String == "choice", let options = row["options"] as? [[String: Any]] else { continue }
            let values = options.compactMap { $0["value"] as? String }
            #expect(!values.isEmpty, "\(entry.id) offers no options")
            if let value = row["value"] as? String, !value.isEmpty {
                #expect(values.contains(value), "\(entry.id) reads \(value), which is not one of its options \(values)")
            }
        }
    }

    @Test("get_app_settings points at every pane that has tools of its own, and names them all")
    func dedicatedToolsExist() async throws {
        let names = Set(MCPToolRegistry(store: MCPDataStore()).tools.map(\.name))
        let read = try payload(try await MCPDataStore().getAppSettings(pane: nil, settingID: nil))
        let dedicated = try #require(read["dedicated_tools"] as? [[String: String]])
        for row in dedicated {
            for field in ["read", "write"] {
                for entry in (row[field] ?? "").split(separator: ",").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                    // A row may name the argument too, as "open_settings (billing)".
                    let tool = entry.split(separator: " ", maxSplits: 1).first.map(String.init) ?? entry
                    #expect(names.contains(tool), "\(row["pane"] ?? "?") points at \(entry), which is not a tool")
                }
            }
        }
    }

    @Test("set_app_setting writes through the pane's setter, reports changed, and refuses what the pane would")
    @MainActor
    func setThinkingMarkSpeed() async throws {
        let defaults = UserDefaults.standard
        let prior = defaults.object(forKey: LoadingIndicatorSpeed.key)
        defer {
            if let prior { defaults.set(prior, forKey: LoadingIndicatorSpeed.key) } else { defaults.removeObject(forKey: LoadingIndicatorSpeed.key) }
        }
        defaults.removeObject(forKey: LoadingIndicatorSpeed.key)
        let store = MCPDataStore()

        var row = try payload(try await store.setAppSetting(settingID: "appearance.thinking_mark_speed", value: 1.5))
        #expect(row["value"] as? Double == 1.5)
        #expect(row["changed"] as? Bool == true)
        #expect(defaults.double(forKey: LoadingIndicatorSpeed.key) == 1.5)

        row = try payload(try await store.setAppSetting(settingID: "appearance.thinking_mark_speed", value: 1.5))
        #expect(row["changed"] as? Bool == false)

        await #expect(throws: MCPError.self) {
            _ = try await store.setAppSetting(settingID: "appearance.thinking_mark_speed", value: 9)
        }
        await #expect(throws: MCPError.self) {
            _ = try await store.setAppSetting(settingID: "appearance.thinking_mark_speed", value: "fast")
        }
        await #expect(throws: MCPError.self) {
            _ = try await store.setAppSetting(settingID: "no.such.setting", value: true)
        }
        await #expect(throws: MCPError.self) {
            _ = try await store.setAppSetting(settingID: "images.icon_style", value: "watercolour")
        }
        #expect(defaults.double(forKey: LoadingIndicatorSpeed.key) == 1.5, "a refused call writes nothing")
    }

    @Test("mcp.keep_in_menu_bar is this Mac's own switch, on by default, and the MCP pane reads it")
    @MainActor
    func keepInMenuBar() async throws {
        let defaults = UserDefaults.standard
        let key = Prefs.MCP.keepInMenuBar.name
        let prior = defaults.object(forKey: key)
        defer {
            if let prior { defaults.set(prior, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        defaults.removeObject(forKey: key)
        #expect(MenuBarResidency.isOn, "on until the learner turns it off")
        let store = MCPDataStore()

        var row = try payload(try await store.setAppSetting(settingID: "mcp.keep_in_menu_bar", value: false))
        #expect(row["value"] as? Bool == false)
        #expect(row["reach"] as? String == "this_mac")
        #expect(!MenuBarResidency.isOn)
        #expect(NSApp.activationPolicy() == .regular, "turning it off never leaves ForeverLM without a Dock icon")

        row = try payload(try await store.setAppSetting(settingID: "mcp.keep_in_menu_bar", value: "on"))
        #expect(row["value"] as? Bool == true)
        #expect(defaults.bool(forKey: key))
        #expect(!SyncedPreferenceKeys.isSynced(key), "each Mac decides for itself")
        await #expect(throws: MCPError.self) {
            _ = try await store.setAppSetting(settingID: "mcp.keep_in_menu_bar", value: "sometimes")
        }
    }

    @Test("tasks.keep_mac_awake is this Mac's own switch for staying awake for scheduled tasks")
    @MainActor
    func keepMacAwakeForTasks() async throws {
        let defaults = UserDefaults.standard
        let key = ScheduledTaskWakePolicy.keepMacAwakeKey
        let prior = defaults.object(forKey: key)
        defer {
            ScheduledTaskRunner.shared.setKeepsMacAwake(prior as? Bool ?? false)
            if let prior { defaults.set(prior, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        ScheduledTaskRunner.shared.setKeepsMacAwake(false)
        let store = MCPDataStore()

        var row = try payload(try await store.setAppSetting(settingID: "tasks.keep_mac_awake", value: true))
        #expect(row["value"] as? Bool == true)
        #expect(row["changed"] as? Bool == true)
        #expect(row["reach"] as? String == "this_mac")
        #expect(defaults.bool(forKey: key))
        #expect(ScheduledTaskRunner.shared.keepsMacAwake, "the Tasks pane's cup reads the same switch")

        row = try payload(try await store.setAppSetting(settingID: "tasks.keep_mac_awake", value: "off"))
        #expect(row["value"] as? Bool == false)
        #expect(!ScheduledTaskRunner.shared.keepsMacAwake)
        #expect(!SyncedPreferenceKeys.isSynced(key), "each Mac decides for itself")
        await #expect(throws: MCPError.self) {
            _ = try await store.setAppSetting(settingID: "tasks.keep_mac_awake", value: "sometimes")
        }
    }

    @Test("quick_assistant.shortcut is this Mac's shortcut for the quick assistant, written as Settings records it")
    @MainActor
    func quickAssistantShortcut() async throws {
        let defaults = UserDefaults.standard
        let key = QuickAssistantShortcut.storageKey
        let prior = defaults.object(forKey: key)
        defer {
            if let prior { defaults.set(prior, forKey: key) } else { defaults.removeObject(forKey: key) }
            // The test host never started the quick assistant; give back
            // whatever key the writes below registered.
            QuickAssistantHotKey.shared.apply(nil)
        }
        defaults.removeObject(forKey: key)
        let store = MCPDataStore()
        let entry = try #require(MCPDataStore.appSettingsCatalog().first { $0.id == "quick_assistant.shortcut" })
        #expect(await entry.read() as? String == QuickAssistantShortcut.default.serialized, "never chosen is the default")

        // A combination nobody uses, so the test host holds nothing that matters.
        var row = try payload(try await store.setAppSetting(settingID: "quick_assistant.shortcut", value: "⌃⇧F19"))
        #expect(row["value"] as? String == "ctrl+shift+f19")
        #expect(row["reach"] as? String == "this_mac")
        #expect(defaults.string(forKey: key) == "ctrl+shift+f19", "Settings' recorder reads the same value")

        row = try payload(try await store.setAppSetting(settingID: "quick_assistant.shortcut", value: "off"))
        #expect(row["value"] as? String == "off")
        #expect(QuickAssistantShortcut.stored() == nil)
        #expect(QuickAssistantHotKey.shared.status == .off)

        await #expect(throws: MCPError.self) {
            _ = try await store.setAppSetting(settingID: "quick_assistant.shortcut", value: "k")
        }
        #expect(defaults.string(forKey: key) == "off", "a refused shortcut writes nothing")
        #expect(!SyncedPreferenceKeys.isSynced(key), "each Mac has its own keyboard and its own apps")
    }

    @Test("activity.layout switches the Activity pane between by source and history, and refuses anything else")
    func activityLayout() async throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: DayActivityLayout.storageKey)
        defer {
            if let saved { defaults.set(saved, forKey: DayActivityLayout.storageKey) } else { defaults.removeObject(forKey: DayActivityLayout.storageKey) }
        }
        defaults.removeObject(forKey: DayActivityLayout.storageKey)
        let store = MCPDataStore()

        let read = try payload(try await store.getAppSettings(pane: nil, settingID: "activity.layout"))
        let rows = try #require(read["settings"] as? [[String: Any]])
        #expect(rows.first?["value"] as? String == "by_source")
        #expect((rows.first?["options"] as? [[String: Any]])?.compactMap { $0["value"] as? String } == ["by_source", "history", "app_log"])

        let row = try payload(try await store.setAppSetting(settingID: "activity.layout", value: "history"))
        #expect(row["value"] as? String == "history")
        #expect(row["changed"] as? Bool == true)
        #expect(defaults.string(forKey: DayActivityLayout.storageKey) == DayActivityLayout.history.rawValue)
        #expect(DayActivityLayout.stored == .history)

        await #expect(throws: MCPError.self) {
            _ = try await store.setAppSetting(settingID: "activity.layout", value: "timeline")
        }
        #expect(DayActivityLayout.stored == .history, "a refused call writes nothing")
    }

    @Test("Your name lists the name and the crown switch, and a blank or overlong name is refused without a write")
    @MainActor
    func accountNameAndCrown() async throws {
        let defaults = UserDefaults.standard
        let prior = defaults.object(forKey: MacAccountUser.displayNamePreferenceKey) as? NSObject
        let store = MCPDataStore()

        let read = try payload(try await store.getAppSettings(pane: "Your name", settingID: nil))
        let rows = try #require(read["settings"] as? [[String: Any]])
        #expect(rows.compactMap { $0["id"] as? String } == ["account.display_name"])
        #expect(rows.allSatisfy { $0["reach"] as? String == "account" })

        // Only refusals here: an accepted rename is a synced write to the
        // host's own profile.
        let overlong = String(repeating: "x", count: MacAccountUser.maximumDisplayNameLength + 1)
        for refused in ["", "   \n", overlong] {
            await #expect(throws: MCPError.self) {
                _ = try await store.setAppSetting(settingID: "account.display_name", value: refused)
            }
        }
        #expect(defaults.object(forKey: MacAccountUser.displayNamePreferenceKey) as? NSObject == prior, "a refused rename writes nothing")
        #expect(MacAccountUser.normalizedDisplayName("  Ada Lovelace ") == "Ada Lovelace")
    }

    @Test("memory.review_layout draws the memory review as cards or as its conversation, and refuses anything else")
    func memoryReviewLayout() async throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: MemoryReviewLayout.storageKey)
        defer {
            if let saved { defaults.set(saved, forKey: MemoryReviewLayout.storageKey) } else { defaults.removeObject(forKey: MemoryReviewLayout.storageKey) }
        }
        defaults.removeObject(forKey: MemoryReviewLayout.storageKey)
        let store = MCPDataStore()

        let read = try payload(try await store.getAppSettings(pane: nil, settingID: "memory.review_layout"))
        let rows = try #require(read["settings"] as? [[String: Any]])
        #expect(rows.first?["value"] as? String == "cards")
        #expect((rows.first?["options"] as? [[String: Any]])?.compactMap { $0["value"] as? String } == ["cards", "conversation"])

        let row = try payload(try await store.setAppSetting(settingID: "memory.review_layout", value: "conversation"))
        #expect(row["value"] as? String == "conversation")
        #expect(row["changed"] as? Bool == true)
        #expect(MemoryReviewLayout.stored == .conversation)

        await #expect(throws: MCPError.self) {
            _ = try await store.setAppSetting(settingID: "memory.review_layout", value: "deck")
        }
        #expect(MemoryReviewLayout.stored == .conversation, "a refused call writes nothing")
    }

    @Test("steer_app steps through slides and stops at either end; a moment reads as a player shows it")
    func steering() throws {
        let next = try AppViewStep(arguments: ["action": "next_slide"])
        #expect(next.target(from: nil, count: 3) == 0)
        #expect(next.target(from: 1, count: 3) == 2)
        #expect(next.target(from: 2, count: 3) == nil)
        #expect(try AppViewStep(arguments: ["action": "previous_slide"]).target(from: 0, count: 3) == nil)
        let named = try AppViewStep(arguments: ["action": "go_to_slide", "slide": 3])
        #expect(named.target(from: 0, count: 3) == 2)
        #expect(named.target(from: 0, count: 2) == nil)
        #expect(throws: MCPError.self) { try AppViewStep(arguments: ["action": "seek"]) }
        #expect(throws: MCPError.self) { try AppViewStep(arguments: ["action": "fly"]) }
        let opening = try AppViewOpening(arguments: ["kind": "source", "id": "s1", "at": "12:34", "slide": "5"])
        #expect(opening.seconds == 754)
        #expect(opening.slide == 5)
        #expect(!opening.toFront && !opening.plays)
        #expect(try AppViewOpening(arguments: ["kind": "source", "at": 90]).seconds == 90)
    }

    @Test("open_settings names only real panes, and run_settings_action only real buttons")
    func unknownPaneAndAction() async throws {
        await #expect(throws: MCPError.self) {
            _ = try await MCPDataStore().openSettings(pane: "nowhere")
        }
        await #expect(throws: MCPError.self) {
            _ = try await MCPDataStore().runSettingsAction(action: "format_disk")
        }
        let paneIDs = MCPDataStore.settingsPaneIDs.map { $0.id }
        #expect(Set(paneIDs).count == paneIDs.count)
        // The plan and the AI spend are two panes since 2026-09-28.
        #expect(MCPDataStore.settingsPaneIDs.first { $0.id == "billing" }?.target == .pane(.aiBilling))
        #expect(MCPDataStore.settingsPaneIDs.first { $0.id == "ai_usage" }?.target == .pane(.aiUsage))
        for row in MCPDataStore.settingsOnlyInTheWindow {
            #expect(paneIDs.contains(row["open_settings"] ?? ""), "\(row["control"] ?? "?") points at an unknown pane")
        }
    }
}

#endif
