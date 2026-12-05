//
// MultiFileImportTests.swift
// ModellingGeneratorsTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import Foundation
import Testing

@testable import ModellingGenerators
import GenModel

/// Tests that importing an Ecore model that refers to another document keeps what it refers to.
@Suite("Ecore models split over several files")
struct MultiFileImportTests {
    /// The document of the `base` package, which `shapes.ecore` extends.
    static let base = ecoreDocument(name: "base", body: """
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="name"
                eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Tag" eSuperTypes="#//Named"/>
        """)

    /// The document of the `shapes` package, whose classes extend and use those of `base.ecore`.
    static let shapes = ecoreDocument(name: "shapes", body: """
          <eClassifiers xsi:type="ecore:EClass" name="Shape" abstract="true">
            <eSuperTypes href="base.ecore#//Named"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="tags" upperBound="-1"
                eType="ecore:EClass base.ecore#//Tag" containment="true"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Circle" eSuperTypes="#//Shape"/>
        """)

    /// Writes both documents into one fresh `model` directory.
    ///
    /// - Returns: The location of `shapes.ecore`.
    static func writeDocuments() throws -> URL {
        let shapesURL = try writeEcore(shapes, path: "model/shapes.ecore")
        try base.write(
            to: shapesURL.deletingLastPathComponent().appendingPathComponent("base.ecore"),
            atomically: true, encoding: .utf8)
        return shapesURL
    }

    @Test("the documents that an Ecore model refers to are imported with it")
    @MainActor
    func referencedDocumentsAreImported() async throws {
        let shapesURL = try Self.writeDocuments()
        defer { try? FileManager.default.removeItem(at: shapesURL.deletingLastPathComponent().deletingLastPathComponent()) }
        let result = try await GenerationPipeline.ecoreToGenModel(ecoreURLs: [shapesURL])
        let text = try String(contentsOf: result.url, encoding: .utf8)

        #expect(result.packageCount == 2)
        #expect(result.classCount == 4)
        #expect(text.contains(#"ecoreClass="base.ecore#//Named""#), "\(text)")
        #expect(text.contains(#"ecoreClass="shapes.ecore#//Shape""#), "\(text)")
        #expect(!text.contains("usedGenPackages"), "\(text)")
    }

    @Test("without the referenced packages, the generator model uses them from a second generator model")
    @MainActor
    func referencedPackagesAreUsedOnly() async throws {
        let shapesURL = try Self.writeDocuments()
        defer { try? FileManager.default.removeItem(at: shapesURL.deletingLastPathComponent().deletingLastPathComponent()) }
        var options = GenModelImportOptions(atlOptions: .legacy)
        options.includesReferencedPackages = false
        let result = try await GenerationPipeline.ecoreToGenModel(ecoreURLs: [shapesURL], options: options)
        let text = try String(contentsOf: result.url, encoding: .utf8)

        #expect(text.contains(#"ecoreClass="base.ecore#//Named""#), "\(text)")
        #expect(text.contains(#"ecoreClass="shapes.ecore#//Shape""#), "\(text)")
        let models = try await Self.genModels(at: result.url)
        try #require(models.count == 2)
        #expect(models[0].usedGenPackages == models[1].genPackages)
        #expect(models[0].usedGenPackages.map { $0.ecorePackage?.name } == ["base"])
        #expect(models[0].genPackages.map { $0.ecorePackage?.name } == ["shapes"])
    }

    /// The bundled transformation, changed so that a generator model uses its own packages.
    ///
    /// - Returns: The text of the transformation.
    /// - Throws: An error if the bundled transformation cannot be read or has changed shape.
    static func transformationUsingOwnPackages() throws -> String {
        let bundled = try String(contentsOf: try #require(GenModelTransformation.resourceURL), encoding: .utf8)
        let binding = "genPackages <- thisModule.rootPackages->collect(p | thisModule.Package(p))"
        try #require(bundled.contains(binding))
        return bundled.replacingOccurrences(
            of: binding,
            with: binding + ",\n        usedGenPackages <- thisModule.rootPackages->collect(p | thisModule.Package(p))")
    }

    @Test("without the referenced packages, the used generator packages that the transformation sets are kept")
    @MainActor
    func usedPackagesOfTransformationAreKept() async throws {
        let shapesURL = try Self.writeDocuments()
        let directory = shapesURL.deletingLastPathComponent().deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: directory) }
        let transformation = directory.appendingPathComponent("Ecore2GenModel.atl")
        try Self.transformationUsingOwnPackages().write(to: transformation, atomically: true, encoding: .utf8)
        var options = GenModelImportOptions(atlOptions: .legacy)
        options.transformation = transformation
        options.includesReferencedPackages = false

        let result = try await GenerationPipeline.ecoreToGenModel(ecoreURLs: [shapesURL], options: options)

        let text = try String(contentsOf: result.url, encoding: .utf8)
        #expect(Self.usedGenPackages(in: text) == ["#/0/shapes #/1/base", "#/1/base"], "\(text)")
    }

    /// The used generator packages of each generator model of a document, as written.
    ///
    /// - Parameter text: The generator model document.
    /// - Returns: The value of each `usedGenPackages` attribute, in document order.
    static func usedGenPackages(in text: String) -> [String] {
        let attribute = GenModelConstants.FeatureName.usedGenPackages + "=\""
        return text.components(separatedBy: attribute).dropFirst().map { String($0.prefix { $0 != "\"" }) }
    }

    /// The generator models of a generator model document, with their Ecore packages.
    ///
    /// - Parameter url: The location of the document.
    /// - Returns: The generator models of the document, in order, whose references to Ecore
    ///   elements are resolved.
    /// - Throws: An error if the document cannot be loaded.
    static func genModels(at url: URL) async throws -> [GenElement] {
        let resourceSet = ResourceSet()
        _ = try await GenModelResource.load(url: url, resourceSet: resourceSet, resolution: .nameFragments)
        return await GenModelContext.snapshot(of: resourceSet).genModels
    }
}
