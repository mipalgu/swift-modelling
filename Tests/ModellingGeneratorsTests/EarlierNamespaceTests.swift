//
// EarlierNamespaceTests.swift
// ModellingGeneratorsTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import Foundation
import MTL
import Testing

@testable import ModellingGenerators

/// The namespace of the type mapping metamodel, and the artefacts of users that name its earlier prefix.
///
/// The recorded artefacts in the `earlier-namespace` fixture folder are type tables, a type mapping
/// metamodel and a template as the bundled template sets shipped them with the earlier prefix. Each
/// one is used to replace a bundled file, and the generated files must be byte for byte the files that
/// the same artefact gives with the current prefix.
@Suite("The namespace of the type mapping metamodel")
struct EarlierNamespaceTests {
    /// The fixture folder of the recorded artefacts that name the earlier prefix.
    static let folder = "earlier-namespace"

    /// The languages of the bundled template sets that have a type table.
    static let languages = ["c", "cpp", "java", "swift"]

    /// The namespace URI of the type mapping metamodel under the earlier prefix.
    static let earlierTypeMapping = ModellingNamespace.earlierPrefix + ModellingNamespace.typeMappingPath

    /// Reads a recorded artefact that names the earlier namespace of the type mapping metamodel.
    ///
    /// - Parameter path: The path of the artefact relative to the fixture folder.
    /// - Returns: The text of the artefact.
    static func recorded(_ path: String) throws -> String {
        let text = try String(contentsOf: Fixtures.url(of: "\(folder)/\(path)"), encoding: .utf8)
        #expect(text.contains(earlierTypeMapping), "\(path) does not name the earlier namespace")
        #expect(!text.contains(ModellingNamespace.prefix), "\(path) names the current prefix")
        return text
    }

    /// The text of an artefact with the current prefix in place of the earlier one.
    ///
    /// - Parameter text: The text of an artefact that names the earlier prefix.
    /// - Returns: The same text with the current prefix.
    static func current(_ text: String) -> String {
        text.replacingOccurrences(of: ModellingNamespace.earlierPrefix, with: ModellingNamespace.prefix)
    }

    /// The import options that the expectations of the library fixture were reviewed for in a language.
    ///
    /// - Parameter language: The language of a bundled template set.
    /// - Returns: The import options of the library fixture.
    static func libraryOptions(_ language: String) throws -> GenModelImportOptions {
        let fixture = "library"
        switch language {
        case "c": return try #require(CGoldenCase.named(fixture)).options
        case "cpp": return try #require(CppGoldenCase.named(fixture)).options
        case "swift": return try #require(SwiftGoldenCase.named(fixture)).options
        default: return try #require(JavaGoldenCase.all.first { $0.fixture == fixture }).options
        }
    }

    /// Generates the library fixture with one bundled file replaced, and reads every generated file.
    ///
    /// - Parameters:
    ///   - language: The language of the template set.
    ///   - name: The name of the bundled file to replace.
    ///   - text: The text of the replacement.
    /// - Returns: The content of each generated file by its path relative to the output directory.
    @MainActor
    static func generateLibrary(language: String, replacing name: String, with text: String) async throws
        -> [String: Data]
    {
        let scratch = try ScratchDirectory()
        defer { scratch.remove() }
        try scratch.write(text, to: name)
        let generated = try await GeneratedProject.make(
            "library", stem: "library", options: try libraryOptions(language), language: language)
        defer { generated.remove() }
        try await generated.generate(options: GenerationOptions(templatePaths: [scratch.url]))
        var files: [String: Data] = [:]
        for path in generated.generatedPaths() {
            files[path] = try Data(contentsOf: generated.file(path))
        }
        return files
    }

    /// Checks that a recorded artefact gives the same files as the artefact with the current prefix.
    ///
    /// - Parameters:
    ///   - language: The language of the template set.
    ///   - name: The name of the bundled file that the artefact replaces.
    ///   - path: The path of the recorded artefact relative to the fixture folder.
    ///   - sourceLocation: The location of the check.
    @MainActor
    static func expectSameOutput(
        language: String, replacing name: String, withRecorded path: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) async throws {
        let earlier = try recorded(path)
        let withEarlier = try await generateLibrary(language: language, replacing: name, with: earlier)
        let withCurrent = try await generateLibrary(language: language, replacing: name, with: current(earlier))
        #expect(!withCurrent.isEmpty, sourceLocation: sourceLocation)
        #expect(withEarlier.keys.sorted() == withCurrent.keys.sorted(), sourceLocation: sourceLocation)
        let differing = withCurrent.keys.filter { withEarlier[$0] != withCurrent[$0] }.sorted()
        #expect(differing.isEmpty, "these files differ: \(differing)", sourceLocation: sourceLocation)
    }

    @Test("A namespace URI under either prefix is accepted under both")
    func acceptedURIs() {
        let path = "test/library/1.0"
        let current = ModellingNamespace.prefix + path
        let earlier = ModellingNamespace.earlierPrefix + path
        #expect(ModellingNamespace.acceptedURIs(for: current) == [current, earlier])
        #expect(ModellingNamespace.acceptedURIs(for: earlier) == [earlier, current])
        #expect(ModellingNamespace.acceptedURIs(for: "http://example.org/library") == ["http://example.org/library"])
        #expect(ModellingNamespace.acceptedURIs(for: "http://swift-modelling.organisation/x") == [
            "http://swift-modelling.organisation/x"
        ])
    }

    @Test("The type mapping namespace is the path below the current prefix")
    func typeMappingNamespace() {
        #expect(ModellingNamespace.typeMapping == "http://mipalgu.github.io/swift-modelling/typemapping/1.0")
        #expect(Self.earlierTypeMapping == "http://swift-modelling.org/typemapping/1.0")
    }

    @Test("The bundled template sets name the current namespace only")
    func bundledFilesNameCurrentNamespace() throws {
        let root = try #require(TemplateSet.bundledRoot)
        let enumerator = try #require(
            FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]))
        var checked = 0
        for case let url as URL in enumerator
        where (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
            let text = try String(contentsOf: url, encoding: .utf8)
            #expect(!text.contains(ModellingNamespace.earlierPrefix), "\(url.lastPathComponent) names the earlier prefix")
            checked += 1
        }
        #expect(checked > 0)
        for language in Self.languages {
            let directory = root.appendingPathComponent(language)
            let metamodel = try String(
                contentsOf: directory.appendingPathComponent("TypeMapping.ecore"), encoding: .utf8)
            #expect(metamodel.contains(#"nsURI="\#(ModellingNamespace.typeMapping)""#), "\(language)")
            let table = try String(
                contentsOf: directory.appendingPathComponent("\(language)-types.xmi"), encoding: .utf8)
            #expect(table.contains(#"xmlns:typemapping="\#(ModellingNamespace.typeMapping)""#), "\(language)")
        }
    }

    @Test("The type mapping metamodel of a run is found under both prefixes", arguments: languages)
    func registeredUnderBothPrefixes(_ language: String) async throws {
        let set = try TemplateSet.assemble(language: language)
        defer { set.remove() }
        let resourceSet = ResourceSet()
        let models = try await TemplateRun.loadDataModels(of: set, into: resourceSet)
        #expect(!models.roots.isEmpty)
        let current = try #require(await resourceSet.getMetamodel(uri: ModellingNamespace.typeMapping))
        let earlier = try #require(await resourceSet.getMetamodel(uri: Self.earlierTypeMapping))
        #expect(earlier.id == current.id)
        #expect(current.nsURI == ModellingNamespace.typeMapping)
    }

    @Test("A module header that names the earlier namespace binds to the bundled type mapping metamodel")
    func moduleHeaderBindsUnderEarlierNamespace() async throws {
        let set = try TemplateSet.assemble(language: "java")
        defer { set.remove() }
        let resourceSet = ResourceSet()
        _ = try await TemplateRun.loadDataModels(of: set, into: resourceSet)
        let typeMapping = try #require(await resourceSet.getMetamodel(uri: ModellingNamespace.typeMapping))
        #expect(typeMapping.nsURI == ModellingNamespace.typeMapping)
        let module = try await MTLParser().parse("[module m('\(Self.earlierTypeMapping)')/]", filename: "m.mtl")
        let bound = module.binding(to: [typeMapping], accepting: ModellingNamespace.acceptedURIs(for:))
        #expect(bound.unboundMetamodelURIs.isEmpty)
        #expect(bound.metamodels.values.map(\.nsURI) == [ModellingNamespace.typeMapping])
        let exact = module.binding(to: [typeMapping])
        #expect(exact.metamodels.isEmpty)
        #expect(exact.unboundMetamodelURIs == [Self.earlierTypeMapping])
    }

    @Test("A type table that names the earlier namespace gives the same files", arguments: languages)
    @MainActor
    func earlierTypeTable(_ language: String) async throws {
        try await Self.expectSameOutput(
            language: language, replacing: "\(language)-types.xmi", withRecorded: "\(language)-types.xmi")
    }

    @Test("A type mapping metamodel that names the earlier namespace gives the same files")
    @MainActor
    func earlierTypeMappingMetamodel() async throws {
        try await Self.expectSameOutput(
            language: "cpp", replacing: "TypeMapping.ecore", withRecorded: "cpp-TypeMapping.ecore")
    }

    @Test("A template whose module names the earlier namespace gives the same files")
    @MainActor
    func earlierModuleHeader() async throws {
        try await Self.expectSameOutput(language: "java", replacing: "Header.mtl", withRecorded: "java-Header.mtl")
    }
}
