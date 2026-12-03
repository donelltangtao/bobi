#!/usr/bin/swift
// ClaudeHookRemovalTests.swift — standalone test script for the Claude Code
// hook install/uninstall removal logic in HookServer.swift.
// Run from repo root:
//   swift Bobi/Tests/ClaudeHookRemovalTests.swift
//
// Covers #854: install and uninstall must remove only Bobi's own bobi-hook
// entries, never whole groups that merely mention "bobi"/"Bobi".
// Keep in sync with HookServer.swift (removeNbHookEntries + the per-event
// cleanup in buildHooksData / uninstallClaudeHooks).

import Foundation

var passed = 0
var failed = 0

func check(_ name: String, _ groups: [[String: Any]],
           contains: [String] = [], notContains: [String] = [],
           expectEmpty: Bool = false) {
    var ok = expectEmpty ? groups.isEmpty : true
    if !expectEmpty {
        let data = (try? JSONSerialization.data(withJSONObject: groups, options: [.sortedKeys])) ?? Data()
        let json = String(data: data, encoding: .utf8) ?? ""
        for needle in contains where !json.contains(needle) { ok = false }
        for needle in notContains where json.contains(needle) { ok = false }
    }
    if ok { passed += 1; print("PASS  \(name)") }
    else { failed += 1; print("FAIL  \(name)") }
}

// ── Copy of removeNbHookEntries from HookServer.swift ─────────────────────────
// Keep in sync with HookServer.swift removeNbHookEntries(from:).
func removeNbHookEntries(from groups: [[String: Any]]) -> [[String: Any]] {
    groups.compactMap { group -> [String: Any]? in
        // Legacy flat entry — command at group level
        if let cmd = group["command"] as? String, cmd.contains("bobi-hook") { return nil }
        // Group format — filter inner hooks
        if var innerHooks = group["hooks"] as? [[String: Any]] {
            innerHooks.removeAll { ($0["command"] as? String)?.contains("bobi-hook") == true }
            if innerHooks.isEmpty { return nil }
            var updated = group
            updated["hooks"] = innerHooks
            return updated
        }
        return group
    }
}

// ── Mirror of the per-event cleanup the Claude paths run ──────────────────────
// buildHooksData removes Bobi's own previous entries, then appends a fresh one.
let nbCmd = "\"$HOME/Library/Application Support/Bobi/bobi-hook\""

func installEvent(_ existing: [[String: Any]], timeout: Int) -> [[String: Any]] {
    var cleaned = removeNbHookEntries(from: existing)
    cleaned.append(["hooks": [["type": "command", "command": nbCmd, "timeout": timeout]]])
    return cleaned
}

// 1. Install keeps a user group whose command only mentions "bobi"
let userLint = ["matcher": "Bash",
                "hooks": [["type": "command", "command": "~/dev/bobi/scripts/lint.sh", "timeout": 5]]] as [String: Any]
let bobiGroup = ["hooks": [["type": "command", "command": nbCmd, "timeout": 10]]] as [String: Any]
check("1. install keeps the user's ~/dev/bobi lint group",
      installEvent([userLint, bobiGroup], timeout: 10),
      contains: ["~/dev/bobi/scripts/lint.sh", "Bash"])

// 2. Install replaces Bobi's own previous group without duplicating it
let installedTwice = installEvent(installEvent([bobiGroup], timeout: 10), timeout: 10)
let nbPlainCount = installedTwice.flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }
    .filter { ($0["command"] as? String) == nbCmd }.count
if nbPlainCount == 1 { passed += 1; print("PASS  2. reinstall leaves exactly one plain bobi-hook entry") }
else { failed += 1; print("FAIL  2. reinstall leaves exactly one plain bobi-hook entry (found \(nbPlainCount))") }

// 3. Uninstall keeps a user hook that merely mentions "bobi"
let mixed = [["matcher": "n",
              "hooks": [["type": "command", "command": "echo bobi", "timeout": 5],
                        ["type": "command", "command": nbCmd, "timeout": 10]]] as [String: Any]]
check("3. uninstall keeps \"echo bobi\", drops only the bobi-hook entry",
      removeNbHookEntries(from: mixed),
      contains: ["echo bobi"],
      notContains: ["bobi-hook"])

// 4. Uninstall drops a group that held only Bobi's hook
check("4. uninstall drops bobi-only groups entirely",
      removeNbHookEntries(from: [bobiGroup]),
      expectEmpty: true)

// 5. Uninstall keeps a user hook whose path mentions Bobi but not bobi-hook
let nbish = [["hooks": [["type": "command", "command": "/opt/Bobi/something-else", "timeout": 5]]] as [String: Any]
check("5. uninstall keeps a /opt/Bobi path that is not our hook",
      removeNbHookEntries(from: nbish),
      contains: ["/opt/Bobi/something-else"])

// 6. Legacy flat entries with bobi-hook are removed; others are kept
let legacy = [["command": nbCmd] as [String: Any],
              ["command": "~/bin/own.sh"] as [String: Any]]
check("6. legacy flat entries: only the bobi-hook one goes",
      removeNbHookEntries(from: legacy),
      contains: ["own.sh"],
      notContains: ["bobi-hook"])

print("")
print("Results: \(passed) passed, \(failed) failed")
exit(failed > 0 ? 1 : 0)
