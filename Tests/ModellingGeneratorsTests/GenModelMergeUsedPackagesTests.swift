//
// GenModelMergeUsedPackagesTests.swift
// ModellingGeneratorsTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import Foundation
import GenModel
import Testing

@testable import ModellingGenerators

/// Tests that the generator model of the given files keeps the packages that the transformation
/// lets it use when the packages of the files that they refer to are added to its used packages.
@Suite("Used generator packages of a generator model without the referenced packages")
struct GenModelMergeUsedPackagesTests {
    /// The assignment of the generator packages in the rule of the generator model.
    static let packagesAssignment = "genPackages <- thisModule.rootPackages->collect(p | thisModule.Package(p))"

    /// The same assignment, followed by one that lets the generator model use its own packages.
    static var selfUsingAssignments: String {
        packagesAssignment + ",\n        \(GenModelConstants.FeatureName.usedGenPackages) <- "
            + "thisModule.rootPackages->collect(p | thisModule.Package(p))"
    }

    /// Writes a copy of the bundled transformation whose generator models use their own packages.
    ///
    /// - Parameter directory: The directory to write the copy into.
    /// - Returns: The location of the copy.
    /// - Throws: An error if the bundled transformation cannot be read or does not assign the
    ///   generator packages as expected.
    static func writeSelfUsingTransformation(into directory: URL) throws -> URL {
        let bundled = try #require(GenModelTransformation.resourceURL)
        let text = try String(contentsOf: bundled, encoding: .utf8)
        let copy = directory.appendingPathComponent("SelfUsing.atl")
        try edited(text, replacing: packagesAssignment, with: selfUsingAssignments)
            .write(to: copy, atomically: true, encoding: .utf8)
        return copy
    }

    @Test("packages that the transformation lets the model use stay first, followed by the referenced packages")
    @MainActor
    func transformedUsedPackagesAreKept() async throws {
        let shapesURL = try MultiFileImportTests.writeDocuments()
        let root = shapesURL.deletingLastPathComponent().deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        var options = GenModelImportOptions(
            transformation: try Self.writeSelfUsingTransformation(into: root), atlOptions: .legacy)
        options.includesReferencedPackages = false

        let result = try await GenerationPipeline.ecoreToGenModel(ecoreURLs: [shapesURL], options: options)

        let text = try String(contentsOf: result.url, encoding: .utf8)
        #expect(MultiFileImportTests.usedGenPackages(in: text) == ["#/0/shapes #/1/base", "#/1/base"], "\(text)")
    }
}
