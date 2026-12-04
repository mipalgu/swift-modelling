//
// MultiFileMetamodelCommandTests.swift
// swift-ecore-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import ModellingCommandLine
import Testing

/// Tests of the commands of `swift-ecore` with a metamodel that is split over several files.
@Suite("swift-ecore - metamodels split over several files", .serialized)
struct MultiFileMetamodelCommandTests {
    /// The namespace URI of the `base` package.
    static let baseNamespace = "http://example.org/multifile/base"

    /// The document of the `base` package.
    static let base = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="base"
            nsURI="http://example.org/multifile/base" nsPrefix="base">
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="name"
                eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
          </eClassifiers>
        </ecore:EPackage>

        """

    /// The document of the `shapes` package, whose class extends `Named` of another document.
    ///
    /// - Parameter target: How the reference names the document of `base`.
    /// - Returns: The document.
    static func shapes(referringTo target: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="shapes"
            nsURI="http://example.org/multifile/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EClass" name="Shape">
            <eSuperTypes href="\(target)#//Named"/>
          </eClassifiers>
        </ecore:EPackage>

        """
    }

    /// The name of a metamodel file that no test writes.
    static let missingFile = "missing.ecore"

    /// A model whose root is a shape, with the name that the shape inherits from `Named`.
    static let model = """
        <?xml version="1.0" encoding="UTF-8"?>
        <shapes:Shape xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:shapes="http://example.org/multifile/shapes" name="square"/>

        """

    /// Writes the documents into a fresh temporary directory.
    ///
    /// - Returns: The directory, holding `base.ecore`, `shapes.ecore`, which refers to it by
    ///   file name, `shapes-ns.ecore`, which refers to it by namespace URI,
    ///   `shapes-missing.ecore`, which refers to a file that does not exist, and `square.xmi`.
    static func writeDocuments() throws -> URL {
        let directory = try createTemporaryDirectory()
        try base.write(to: directory.appendingPathComponent("base.ecore"), atomically: true, encoding: .utf8)
        try shapes(referringTo: "base.ecore")
            .write(to: directory.appendingPathComponent("shapes.ecore"), atomically: true, encoding: .utf8)
        try shapes(referringTo: baseNamespace)
            .write(to: directory.appendingPathComponent("shapes-ns.ecore"), atomically: true, encoding: .utf8)
        try shapes(referringTo: missingFile)
            .write(to: directory.appendingPathComponent("shapes-missing.ecore"), atomically: true, encoding: .utf8)
        try model.write(to: directory.appendingPathComponent("square.xmi"), atomically: true, encoding: .utf8)
        return directory
    }

    @Test("generating Swift from a file keeps the supertypes of the files it refers to")
    @MainActor
    func generateKeepsSupertypes() async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        let output = directory.appendingPathComponent("swift")

        let result = try await executeSwiftEcore(
            command: "generate",
            arguments: [directory.appendingPathComponent("shapes.ecore").path, "--language", "swift", "-o", output.path])

        #expect(result.succeeded, "\(result.stderr)")
        let shape = try String(contentsOf: output.appendingPathComponent("shapes/Shape.swift"), encoding: .utf8)
        #expect(shape.contains("class Shape: EObject, Named"), "\(shape)")
        #expect(FileManager.default.fileExists(atPath: output.appendingPathComponent("base/Named.swift").path))
    }

    @Test("a model conforms to metamodel files given together", arguments: [
        ["shapes.ecore", "base.ecore"], ["base.ecore", "shapes.ecore"], ["shapes.ecore"],
    ])
    @MainActor
    func validateWithSeveralFiles(names: [String]) async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        let metamodels = names.flatMap { ["-m", directory.appendingPathComponent($0).path] }

        let result = try await executeSwiftEcore(
            command: "validate", arguments: [directory.appendingPathComponent("square.xmi").path] + metamodels)

        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
    }

    @Test("generating without the referenced packages writes only the given file, still referring to the others")
    @MainActor
    func generateWithoutReferencedPackages() async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        let output = directory.appendingPathComponent("swift")

        let result = try await executeSwiftEcore(
            command: "generate",
            arguments: [
                directory.appendingPathComponent("shapes.ecore").path, "--language", "swift", "-o", output.path,
                "--no-referenced-packages",
            ])

        #expect(result.succeeded, "\(result.stderr)")
        let shape = try String(contentsOf: output.appendingPathComponent("shapes/Shape.swift"), encoding: .utf8)
        #expect(shape.contains("class Shape: EObject, Named"), "\(shape)")
        #expect(!FileManager.default.fileExists(atPath: output.appendingPathComponent("base").path))
    }

    @Test("generating a verification language writes only the given file's packages", arguments: [
        "alloy", "eventb", "lean", "tla",
    ])
    @MainActor
    func verificationLanguagesSkipReferencedPackages(language: String) async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        let output = directory.appendingPathComponent(language)

        let result = try await executeSwiftEcore(
            command: "generate",
            arguments: [directory.appendingPathComponent("shapes.ecore").path, "--language", language, "-o", output.path])

        #expect(result.succeeded, "\(result.stderr)")
        let written = (FileManager.default.subpaths(atPath: output.path) ?? []).map { URL(fileURLWithPath: $0).lastPathComponent }
        #expect(written.contains { $0.lowercased().hasPrefix("shapes") }, "\(written)")
        #expect(!written.contains { $0.lowercased().hasPrefix("base") }, "\(written)")
    }

    @Test("generating with the referenced packages, as by default, writes the packages of the files referred to",
        arguments: [[], ["--referenced-packages"]])
    @MainActor
    func generateWithReferencedPackages(option: [String]) async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        let output = directory.appendingPathComponent("swift")

        let result = try await executeSwiftEcore(
            command: "generate",
            arguments: [
                directory.appendingPathComponent("shapes.ecore").path, "--language", "swift", "-o", output.path,
            ] + option)

        #expect(result.succeeded, "\(result.stderr)")
        #expect(FileManager.default.fileExists(atPath: output.appendingPathComponent("shapes/Shape.swift").path))
        #expect(FileManager.default.fileExists(atPath: output.appendingPathComponent("base").path))
    }

    @Test("metamodel files that refer to each other in a cycle validate a model without warnings", arguments: [
        ["base.ecore", "shapes.ecore", "drawing.ecore"], ["drawing.ecore", "shapes.ecore", "base.ecore"],
        ["shapes.ecore", "drawing.ecore", "base.ecore"],
    ])
    @MainActor
    func cycleOfMetamodelFilesValidatesCleanly(names: [String]) async throws {
        let metamodels = try names.flatMap { ["-m", try loadTestResource(named: $0, subdirectory: "compose").path] }
        let model = try loadTestResource(named: "sketch.xmi", subdirectory: "compose").path

        let result = try await executeSwiftEcore(command: "validate", arguments: [model] + metamodels)

        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
    }

    @Test("a reference by namespace URI resolves whatever the order of the metamodel files", arguments: [
        ["shapes-ns.ecore", "base.ecore"], ["base.ecore", "shapes-ns.ecore"],
    ])
    @MainActor
    func namespaceReferenceIsOrderIndependent(names: [String]) async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        let metamodels = names.flatMap { ["-m", directory.appendingPathComponent($0).path] }

        let result = try await executeSwiftEcore(
            command: "validate", arguments: [directory.appendingPathComponent("square.xmi").path] + metamodels)

        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
    }

    @Test("converting a model with several metamodel files refers to the metamodels by their namespace URIs")
    @MainActor
    func convertKeepsMetamodelReferences() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let metamodels = try ["base.ecore", "shapes.ecore", "drawing.ecore"].flatMap {
            ["-m", try loadTestResource(named: $0, subdirectory: "compose").path]
        }
        let output = directory.appendingPathComponent("sketch.xmi")

        let result = try await executeSwiftEcore(
            command: "convert",
            arguments: [try loadTestResource(named: "sketch.xmi", subdirectory: "compose").path, output.path] + metamodels)

        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        let written = try String(contentsOf: output, encoding: .utf8)
        let expected = try String(
            contentsOf: try loadTestResource(named: "sketch-converted.xmi", subdirectory: "compose"), encoding: .utf8)
        #expect(Self.namespaceDeclarations(in: written) == Self.namespaceDeclarations(in: expected), "\(written)")
        #expect(!written.contains(".ecore#"), "\(written)")
        #expect(Self.typeReferences(in: written) == Self.typeReferences(in: expected), "\(written)")
    }

    /// The namespace declarations of a document, in order.
    ///
    /// - Parameter text: The document.
    /// - Returns: Each `xmlns` attribute with its value.
    static func namespaceDeclarations(in text: String) -> [String] {
        text.split(separator: " ").filter { $0.hasPrefix("xmlns") }.map { String($0.prefix { $0 != ">" }) }
    }

    /// The type references of a document, in order.
    ///
    /// - Parameter text: The document.
    /// - Returns: Each `xsi:type` attribute with its value.
    static func typeReferences(in text: String) -> [String] {
        text.split(separator: " ").filter { $0.hasPrefix("xsi:type=") }.map(String.init)
    }

    /// Three metamodel documents and a model, by file name: `top.ecore` extends `middle.ecore`
    /// by its namespace URI, and `middle.ecore` extends `bottom.ecore` by its file name.
    ///
    /// The namespace URIs name a closed port of the loopback address, so that a document that
    /// would be read from one of them fails at once without leaving the machine.
    static let chain: [String: String] = [
        "top.ecore": chainPackage("top", #"<eClassifiers xsi:type="ecore:EClass" name="Top" eSuperTypes="http://127.0.0.1:9/chain/middle#//Middle"/>"#),
        "middle.ecore": chainPackage("middle", #"<eClassifiers xsi:type="ecore:EClass" name="Middle" eSuperTypes="bottom.ecore#//Bottom"/>"#),
        "bottom.ecore": chainPackage("bottom", """
            <eClassifiers xsi:type="ecore:EClass" name="Bottom" abstract="true">
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="name"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
              </eClassifiers>
            """),
        "top.xmi": """
            <?xml version="1.0" encoding="UTF-8"?>
            <top:Top xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:top="http://127.0.0.1:9/chain/top" name="peak"/>

            """,
    ]

    /// A metamodel document of the chain.
    ///
    /// - Parameters:
    ///   - name: The name of the package, which ends its namespace URI.
    ///   - classifiers: The classifiers of the package.
    /// - Returns: The document.
    static func chainPackage(_ name: String, _ classifiers: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="\(name)"
            nsURI="http://127.0.0.1:9/chain/\(name)" nsPrefix="\(name)">
          \(classifiers)
        </ecore:EPackage>

        """
    }

    @Test("a file loaded through its namespace URI resolves its relative references against its own location",
        arguments: [
            ["top.ecore", "middle.ecore", "bottom.ecore"], ["top.ecore", "bottom.ecore", "middle.ecore"],
            ["bottom.ecore", "top.ecore", "middle.ecore"],
        ], [false, true])
    @MainActor
    func namespaceTargetResolvesRelativeReferences(names: [String], allowsRemote: Bool) async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        for (name, text) in Self.chain {
            try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        let metamodels = names.flatMap { ["-m", directory.appendingPathComponent($0).path] }

        let result = try await executeSwiftEcore(
            command: "validate",
            arguments: [directory.appendingPathComponent("top.xmi").path] + metamodels
                + (allowsRemote ? ["--\(RemoteLoadingOptions.optionName)"] : []))

        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
        #expect(!(result.stdout + result.stderr).contains("127.0.0.1:9/chain/bottom"), "\(result.stdout)\(result.stderr)")
    }

    @Test("the URI map option resolves a reference by namespace URI")
    @MainActor
    func uriMapResolvesNamespaceReference() async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }

        let result = try await executeSwiftEcore(
            command: "validate",
            arguments: [
                directory.appendingPathComponent("square.xmi").path,
                "-m", directory.appendingPathComponent("shapes-ns.ecore").path,
                "--uri-map", "\(Self.baseNamespace)=\(directory.appendingPathComponent("base.ecore").path)",
            ])

        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
    }

    @Test("a reference that cannot be resolved is reported as a warning")
    @MainActor
    func unresolvedReferenceWarns() async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }

        let result = try await executeSwiftEcore(
            command: "validate",
            arguments: [
                directory.appendingPathComponent("square.xmi").path,
                "-m", directory.appendingPathComponent("shapes-missing.ecore").path,
            ])

        #expect(result.stderr.contains("warning:"), "\(result.stderr)")
        #expect(result.stderr.contains("the first in 'eSuperTypes' of 'shapes::Shape'"), "\(result.stderr)")
        #expect(result.stderr.contains("/\(Self.missingFile)' cannot be resolved"), "\(result.stderr)")
        #expect(result.stderr.contains("the document does not exist"), "\(result.stderr)")
        #expect(!result.stderr.contains("\(Self.missingFile)#//Named"), "\(result.stderr)")
    }

    @Test("verbose output lists each reference that cannot be resolved")
    @MainActor
    func unresolvedReferenceDetailsWhenVerbose() async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }

        let result = try await executeSwiftEcore(
            command: "validate",
            arguments: [
                directory.appendingPathComponent("square.xmi").path,
                "-m", directory.appendingPathComponent("shapes-missing.ecore").path, "--verbose",
            ])

        #expect(result.stderr.contains("note: "), "\(result.stderr)")
        #expect(result.stderr.contains("\(Self.missingFile)#//Named"), "\(result.stderr)")
    }
}
