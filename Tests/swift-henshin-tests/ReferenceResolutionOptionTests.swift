//
// ReferenceResolutionOptionTests.swift
// swift-henshin-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import Foundation
import Testing

@testable import swift_henshin

/// Tests that the commands that read a module resolve the references of their metamodels as
/// the command line says.
@Suite("swift-henshin reference resolution options", .serialized)
struct ReferenceResolutionOptionTests {
    /// The namespace URI of the `base` package.
    static let baseNamespace = "http://example.org/henshin/base"

    /// The document of the `base` package, which declares the class `Named`.
    static let base = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="base"
            nsURI="http://example.org/henshin/base" nsPrefix="base">
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true"/>
        </ecore:EPackage>

        """

    /// The document of the `shapes` package, whose class extends `Named` by the namespace URI of `base`.
    static let shapes = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="shapes"
            nsURI="http://example.org/henshin/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EClass" name="Shape" eSuperTypes="http://example.org/henshin/base#//Named"/>
        </ecore:EPackage>

        """

    @Test("the loader of a module reads the metamodels with the URI map of the command line")
    @MainActor
    func loaderCarriesURIMap() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("base.ecore")
        let options = try ModuleOptions.parse(["--uri-map", "\(Self.baseNamespace)=\(base.path)"])

        let loader = options.loader(settings: try options.settings())

        #expect(loader.options.uriMap == [Self.baseNamespace: URIReference.canonicalise(base.absoluteString)])
    }

    @Test("a metamodel reference by namespace URI resolves through --uri-map and is reported without it",
        arguments: [true, false])
    func validateResolvesThroughURIMap(mapped: Bool) async throws {
        let directory = try Fixture.copyDepot()
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try Fixture.write(Self.base, named: "base.ecore", in: directory)
        _ = try Fixture.write(Self.shapes, named: "shapes.ecore", in: directory)

        let run = try await runSwiftHenshin(
            ["validate", Fixture.textModule, "--metamodel", "shapes.ecore"]
                + (mapped ? ["--uri-map", "\(Self.baseNamespace)=base.ecore"] : []),
            in: directory)

        let reported = run.output.contains(Self.baseNamespace) || run.error.contains(Self.baseNamespace)
        #expect(reported == !mapped, "\(run.output)\(run.error)")
    }
}
