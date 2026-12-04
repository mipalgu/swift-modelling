//
// TutorialReplayLocaleTests.swift
// TutorialTests
//
// Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import Testing

/// Tests that the Terminal scripts of the tutorials sort text in the same order whatever the locale of the
/// test process.
@Suite("Tutorial replay locale")
struct TutorialReplayLocaleTests {
    /// A locale whose collation differs from the byte order of the text.
    static let parentLocale = "en_AU.UTF-8"

    /// Another locale, set for a single category.
    static let categoryLocale = "en_GB.UTF-8"

    /// The names of the files that the script lists, in byte order.
    static let listedNames = ["B", "Project.swift", "ProjectStatus.swift", "a"]

    /// The text before the line in which the script reports its locale variables.
    static let reportMarker = "locale:"

    /// The text with which the script reports a variable that is not set.
    static let unsetMarker = "unset"

    /// The shell expansion that reports the value of a variable.
    ///
    /// - Parameter variable: The name of the variable.
    /// - Returns: An expansion that gives the value of the variable, or ``unsetMarker`` if it is not set.
    static func expansion(of variable: String) -> String {
        "${\(variable)-\(unsetMarker)}"
    }

    /// The environment of a test process with the given locale variables.
    ///
    /// The environment of this process provides every other variable, such as the search path.
    ///
    /// - Parameter variables: The locale variables to set.
    /// - Returns: The environment of this process without its locale variables, with the given ones.
    static func parentEnvironment(_ variables: [String: String]) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment.filter {
            !$0.key.hasPrefix(TutorialReplayConfiguration.localeCategoryPrefix)
                && $0.key != TutorialReplayConfiguration.defaultLocaleVariable
        }
        environment.merge(variables) { $1 }
        return environment
    }

    @Test("Without an overriding locale, only the collation is set")
    func collationOnly() {
        let settings = TutorialReplayEnvironment.localeSettings(inheriting: [
            TutorialReplayConfiguration.defaultLocaleVariable: Self.parentLocale,
            "LC_CTYPE": Self.categoryLocale,
        ])
        #expect(settings == [TutorialReplayConfiguration.collationVariable: TutorialReplayConfiguration.collation])
    }

    @Test("An empty overriding locale counts as not set")
    func emptyOverridingLocale() {
        let settings = TutorialReplayEnvironment.localeSettings(inheriting: [
            TutorialReplayConfiguration.overridingLocaleVariable: "",
            TutorialReplayConfiguration.defaultLocaleVariable: Self.parentLocale,
        ])
        #expect(settings == [TutorialReplayConfiguration.collationVariable: TutorialReplayConfiguration.collation])
    }

    @Test("An overriding locale becomes the default locale, and the categories it overrode are removed")
    func overridingLocaleMoves() {
        let settings = TutorialReplayEnvironment.localeSettings(inheriting: [
            TutorialReplayConfiguration.overridingLocaleVariable: Self.parentLocale,
            TutorialReplayConfiguration.defaultLocaleVariable: Self.categoryLocale,
            TutorialReplayConfiguration.collationVariable: Self.categoryLocale,
            "LC_CTYPE": Self.categoryLocale,
        ])
        let expected: [String: String?] = [
            TutorialReplayConfiguration.overridingLocaleVariable: nil,
            TutorialReplayConfiguration.defaultLocaleVariable: Self.parentLocale,
            TutorialReplayConfiguration.collationVariable: TutorialReplayConfiguration.collation,
            "LC_CTYPE": nil,
        ]
        #expect(settings == expected)
    }

    @Test(
        "Scripts list files in byte order and keep the locale of the test process otherwise",
        .enabled(if: TutorialReplayConfiguration.canReplayShellScripts),
        arguments: [
            [TutorialReplayConfiguration.defaultLocaleVariable: TutorialReplayLocaleTests.parentLocale],
            [
                TutorialReplayConfiguration.defaultLocaleVariable: TutorialReplayLocaleTests.parentLocale,
                TutorialReplayConfiguration.overridingLocaleVariable: TutorialReplayLocaleTests.parentLocale,
            ],
        ])
    func scriptsUseFixedCollation(locale: [String: String]) async throws {
        let environment = try TutorialReplayEnvironment(parentEnvironment: Self.parentEnvironment(locale))
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(TutorialReplayConfiguration.workingDirectoryName)
            .appendingPathComponent("locale-" + UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: root)
            try? FileManager.default.removeItem(at: environment.toolsDirectory)
        }
        let listing = root.appendingPathComponent("listing")
        let logs = root.appendingPathComponent("logs")
        try FileManager.default.createDirectory(at: listing, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        for name in Self.listedNames.reversed() {
            try Data().write(to: listing.appendingPathComponent(name))
        }
        let collation = TutorialReplayConfiguration.collationVariable
        let overriding = TutorialReplayConfiguration.overridingLocaleVariable
        let fallback = TutorialReplayConfiguration.defaultLocaleVariable
        let script = root.appendingPathComponent("list.sh")
        try """
            ls
            echo "\(Self.reportMarker) \(Self.expansion(of: collation)) \(Self.expansion(of: overriding)) \(Self.expansion(of: fallback))"

            """.write(to: script, atomically: true, encoding: .utf8)

        let run = try await environment.run(script: script, in: listing, toolLog: logs)

        #expect(run.succeeded, "\(run.termination): \(run.output)")
        let lines = run.output.split(separator: "\n").map(String.init)
        #expect(Array(lines.prefix(Self.listedNames.count)) == Self.listedNames, "\(run.output)")
        let report = [Self.reportMarker, TutorialReplayConfiguration.collation, Self.unsetMarker, Self.parentLocale]
        #expect(lines.last == report.joined(separator: " "), "\(run.output)")
    }
}
