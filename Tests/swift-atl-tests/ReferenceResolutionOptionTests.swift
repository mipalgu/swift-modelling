//
// ReferenceResolutionOptionTests.swift
// swift-atl-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import Foundation
import ModellingCommandLine
import ModellingGenerators
import Testing

@testable import swift_atl

/// Tests that `swift-atl generate` resolves the references of an Ecore model to other documents
/// as the command line says.
@Suite("swift-atl reference resolution options", .serialized)
struct ReferenceResolutionOptionTests {
    /// The namespace URI of the `base` package.
    static let baseNamespace = "http://example.org/atl/base"

    /// The document of the `base` package, which declares the class `Named`.
    static let base = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="base"
            nsURI="http://example.org/atl/base" nsPrefix="base">
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true"/>
        </ecore:EPackage>

        """

    /// The document of the `shapes` package, whose class extends `Named` of `base.ecore`.
    static let shapes = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="shapes"
            nsURI="http://example.org/atl/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EClass" name="Shape" eSuperTypes="base.ecore#//Named"/>
        </ecore:EPackage>

        """

    @Test("the import options of generate carry the URI map and the choice of the referenced packages",
        arguments: [true, false])
    func importOptionsFollowCommandLine(includesReferenced: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let base = directory.appendingPathComponent("base.ecore")
        let command = try GenerateCommand.parse(
            [
                directory.appendingPathComponent("shapes.ecore").path, "--language", "genmodel",
                "--uri-map", "\(Self.baseNamespace)=\(base.path)",
            ] + (includesReferenced ? [] : ["--no-\(ReferencedPackagesOptions.optionName)"]))

        let options = try command.importOptions(settings: try command.semanticsOptions.settings())

        #expect(options.uriMap == [Self.baseNamespace: URIReference.canonicalise(base.absoluteString)])
        #expect(options.includesReferencedPackages == includesReferenced)
    }

    @Test("generate imports the referenced packages, or uses them from a second generator model without them",
        arguments: [true, false])
    @MainActor
    func generateFollowsReferencedPackagesOption(includesReferenced: Bool) async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        try Self.base.write(to: directory.appendingPathComponent("base.ecore"), atomically: true, encoding: .utf8)
        let shapes = directory.appendingPathComponent("shapes.ecore")
        try Self.shapes.write(to: shapes, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("shapes.genmodel")

        let result = try await executeSwiftATL(
            command: "generate",
            arguments: [shapes.path, "--language", "genmodel", "--output", output.path]
                + (includesReferenced ? [] : ["--no-\(ReferencedPackagesOptions.optionName)"]))

        #expect(result.succeeded, "\(result.stderr)")
        let text = try String(contentsOf: output, encoding: .utf8)
        #expect(text.contains(#"ecoreClass="base.ecore#//Named""#), "\(text)")
        #expect(text.contains("usedGenPackages") == !includesReferenced, "\(text)")
    }
}
