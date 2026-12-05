//
// GenModelReloadUsedPackagesTests.swift
// ModellingGeneratorsTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import Foundation
import GenModel
import Testing

@testable import ModellingGenerators

/// Tests that reloading an existing generator model adds the packages that it uses to those that the fresh
/// generator model uses.
@Suite("Reloading the used generator packages of an existing generator model")
struct GenModelReloadUsedPackagesTests {
    /// A used generator package of another generator model, which no test resolves.
    static let otherPackage = "platform:/plugin/org.example/model/Other.genmodel#//other"

    /// A second used generator package of another generator model, which no test resolves.
    static let furtherPackage = "platform:/plugin/org.example/model/Further.genmodel#//further"

    /// The used generator package of the `shapes` model that refers to the `base` package of the same document.
    static let basePackage = "#/1/base"

    /// The import options that keep the packages of `base.ecore` in a second generator model.
    static var usingReferencedPackages: GenModelImportOptions {
        var options = GenModelImportOptions(atlOptions: .legacy)
        options.includesReferencedPackages = false
        return options
    }

    /// Imports an Ecore model, edits the generator model that the import wrote, and imports again, reloading it.
    ///
    /// - Parameters:
    ///   - ecoreURL: The location of the Ecore model, beside the documents that it refers to.
    ///   - options: The import options of both imports.
    ///   - edit: The change to the text of the first generator model.
    /// - Returns: The text of the generator model of the second import.
    /// - Throws: Any error of the imports or of the edit.
    @MainActor
    static func reload(
        _ ecoreURL: URL, options: GenModelImportOptions, editing edit: (String) throws -> String
    ) async throws -> String {
        var first = options
        first.output = ecoreURL.deletingLastPathComponent().appendingPathComponent("existing.genmodel")
        let existing = try await GenerationPipeline.ecoreToGenModel(ecoreURLs: [ecoreURL], options: first)
        let text = try edit(try String(contentsOf: existing.url, encoding: .utf8))
        try text.write(to: existing.url, atomically: true, encoding: .utf8)
        var second = options
        second.reload = existing.url
        second.output = ecoreURL.deletingLastPathComponent().appendingPathComponent("reloaded.genmodel")
        let reloaded = try await GenerationPipeline.ecoreToGenModel(ecoreURLs: [ecoreURL], options: second)
        #expect(reloaded.reloaded)
        return try String(contentsOf: reloaded.url, encoding: .utf8)
    }

    /// Removes the documents of a test.
    ///
    /// - Parameter url: A document in the `model` folder of the scratch folder of the test.
    static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent().deletingLastPathComponent())
    }

    /// Lists used generator packages in the generator model of a document.
    ///
    /// - Parameters:
    ///   - text: The text of the document.
    ///   - current: The `usedGenPackages` attribute that the document has.
    ///   - packages: The used generator packages to list instead.
    /// - Returns: The edited document.
    /// - Throws: An error if the document does not have the attribute.
    static func listing(_ text: String, replacing current: String, with packages: [String]) throws -> String {
        let attribute = GenModelConstants.FeatureName.usedGenPackages
        return try edited(
            text, replacing: "\(attribute)=\"\(current)\"",
            with: "\(attribute)=\"\(packages.joined(separator: " "))\"")
    }

    @Test("used packages of the fresh model are kept, and those of the existing model follow them once each")
    @MainActor
    func freshUsedPackagesAreKept() async throws {
        let shapesURL = try MultiFileImportTests.writeDocuments()
        defer { Self.remove(shapesURL) }

        let text = try await Self.reload(shapesURL, options: Self.usingReferencedPackages) {
            try Self.listing($0, replacing: Self.basePackage, with: [Self.otherPackage])
        }

        #expect(
            MultiFileImportTests.usedGenPackages(in: text) == ["\(Self.basePackage) \(Self.otherPackage)"], "\(text)")
    }

    @Test("resolved and unresolved used packages of the existing model are added without repetition, in order")
    @MainActor
    func mixedUsedPackagesAreAddedOnce() async throws {
        let shapesURL = try MultiFileImportTests.writeDocuments()
        defer { Self.remove(shapesURL) }

        let text = try await Self.reload(shapesURL, options: Self.usingReferencedPackages) {
            try Self.listing(
                $0, replacing: Self.basePackage,
                with: [Self.otherPackage, Self.basePackage, Self.furtherPackage, Self.otherPackage])
        }

        #expect(
            MultiFileImportTests.usedGenPackages(in: text)
                == ["\(Self.basePackage) \(Self.otherPackage) \(Self.furtherPackage)"], "\(text)")
    }

    @Test("a generator model that uses its own package keeps using it when it is reloaded")
    @MainActor
    func ownPackageIsKept() async throws {
        let url = try writeEcore(MultiFileImportTests.base, path: "model/base.ecore")
        defer { Self.remove(url) }
        let attribute = GenModelConstants.FeatureName.usedGenPackages
        let ownPackage = "#//base"

        let text = try await Self.reload(url, options: GenModelImportOptions(atlOptions: .legacy)) {
            let marker = " \(GenModelConstants.FeatureName.modelName)="
            return try edited($0, replacing: marker, with: " \(attribute)=\"\(ownPackage)\"\(marker)")
        }

        #expect(MultiFileImportTests.usedGenPackages(in: text) == [ownPackage], "\(text)")
    }

    @Test("reloading a reloaded generator model changes none of its used packages")
    @MainActor
    func reloadingAgainIsStable() async throws {
        let shapesURL = try MultiFileImportTests.writeDocuments()
        defer { Self.remove(shapesURL) }
        let once = try await Self.reload(shapesURL, options: Self.usingReferencedPackages) {
            try Self.listing($0, replacing: Self.basePackage, with: [Self.otherPackage])
        }

        let twice = try await Self.reload(shapesURL, options: Self.usingReferencedPackages) { _ in once }

        #expect(MultiFileImportTests.usedGenPackages(in: twice) == MultiFileImportTests.usedGenPackages(in: once))
    }
}
