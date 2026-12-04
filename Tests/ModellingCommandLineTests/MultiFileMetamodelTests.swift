//
// MultiFileMetamodelTests.swift
// ModellingCommandLineTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import Testing

@testable import ModellingCommandLine

/// A metamodel that is split over two documents, written into a fresh directory.
///
/// The `base` package declares the abstract class `Named` and the class `Tag`. The `shapes`
/// package extends `Named` and refers to `Tag` from another document, either by the relative
/// file name of that document or by the namespace URI of its package.
struct MultiFileMetamodel {
    /// The namespace URI of the `base` package.
    static let baseNamespace = "http://example.org/multifile/base"

    /// The namespace URI of the `shapes` package.
    static let shapesNamespace = "http://example.org/multifile/shapes"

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
          <eClassifiers xsi:type="ecore:EClass" name="Tag" eSuperTypes="#//Named"/>
        </ecore:EPackage>

        """

    /// The document of the `shapes` package, referring to `base` by the location of a document.
    ///
    /// - Parameter target: How the references name the document of `base`.
    /// - Returns: The document.
    static func shapes(referringTo target: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="shapes"
            nsURI="http://example.org/multifile/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EClass" name="Shape" abstract="true">
            <eSuperTypes href="\(target)#//Named"/>
            <eStructuralFeatures xsi:type="ecore:EReference" name="tags" upperBound="-1"
                eType="ecore:EClass \(target)#//Tag" containment="true"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Circle" eSuperTypes="#//Shape"/>
        </ecore:EPackage>

        """
    }

    /// A document with two root packages, the second of which extends a class of the first.
    static let twoRoots = """
        <?xml version="1.0" encoding="UTF-8"?>
        <xmi:XMI xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore">
          <ecore:EPackage name="first" nsURI="http://example.org/multifile/first" nsPrefix="first">
            <eClassifiers xsi:type="ecore:EClass" name="Item"/>
          </ecore:EPackage>
          <ecore:EPackage name="second" nsURI="http://example.org/multifile/second" nsPrefix="second">
            <eClassifiers xsi:type="ecore:EClass" name="Special" eSuperTypes="#/0/Item"/>
          </ecore:EPackage>
        </xmi:XMI>

        """

    /// The directory that holds the documents.
    let directory: URL

    /// Writes the documents into a fresh temporary directory.
    ///
    /// The directory holds `base.ecore`, `shapes.ecore`, which refers to `base.ecore` by its
    /// file name, and `shapes-ns.ecore`, which refers to it by the namespace URI of `base`.
    ///
    /// - Throws: Any error writing the files.
    init() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Self.base.write(to: url("base.ecore"), atomically: true, encoding: .utf8)
        try Self.shapes(referringTo: "base.ecore").write(to: url("shapes.ecore"), atomically: true, encoding: .utf8)
        try Self.shapes(referringTo: Self.baseNamespace)
            .write(to: url("shapes-ns.ecore"), atomically: true, encoding: .utf8)
    }

    /// The location of a document.
    ///
    /// - Parameter name: The file name of the document.
    /// - Returns: The location within ``directory``.
    func url(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    /// The path of a document.
    ///
    /// - Parameter name: The file name of the document.
    /// - Returns: The path within ``directory``.
    func path(_ name: String) -> String {
        url(name).path
    }

    /// Removes the directory and the documents.
    func remove() {
        try? FileManager.default.removeItem(at: directory)
    }

    /// Checks that the registered packages of a resource set form one metamodel.
    ///
    /// - Parameter resourceSet: The resource set with which both packages are registered.
    /// - Throws: An error if a package or class is missing.
    static func expectOneMetamodel(in resourceSet: ResourceSet) async throws {
        let base = try #require(await resourceSet.getMetamodel(uri: baseNamespace))
        let shapes = try #require(await resourceSet.getMetamodel(uri: shapesNamespace))
        let named = try #require(base.getEClass("Named"))
        let tag = try #require(base.getEClass("Tag"))
        let shape = try #require(shapes.getEClass("Shape"))
        let circle = try #require(shapes.getEClass("Circle"))
        #expect(shape.eSuperTypes.map(\.id) == [named.id])
        #expect(circle.conforms(to: named))
        #expect(named.isSuperTypeOf(circle))
        #expect(shape.getEReference(name: "tags")?.eType.id == tag.id)
    }
}

/// The URIs other than file URIs that a resource set was asked to read.
actor RemoteReads {
    /// The URIs, in the order in which they were requested.
    private(set) var uris: [String] = []

    /// Records a request.
    ///
    /// - Parameter uri: The URI that was requested.
    func record(_ uri: String) {
        uris.append(uri)
    }

    /// A resource set that reads no document over the network, with the record of its reads.
    ///
    /// Every URI that has a scheme other than `file` is served by a handler that records the
    /// URI and fails, so that no such document is read from anywhere.
    ///
    /// - Returns: The resource set and the record of the URIs that it was asked to read.
    static func offlineResourceSet() async -> (ResourceSet, RemoteReads) {
        let reads = RemoteReads()
        let resourceSet = ResourceSet()
        await resourceSet.setURIHandlers([
            ClosureURIHandler(
                canHandle: { uri in URL(string: uri)?.scheme.map { $0.lowercased() != FileURIHandler.scheme } ?? false },
                read: { uri in
                    await reads.record(uri)
                    throw URIHandlerError.notFound(uri)
                })
        ])
        return (resourceSet, reads)
    }
}

/// Tests that the metamodel files of one command line form one metamodel.
@Suite("Metamodels split over several files")
struct MultiFileMetamodelTests {
    @Test("metamodel files given together keep the identity of their classes", arguments: [
        ["shapes.ecore", "base.ecore"], ["base.ecore", "shapes.ecore"],
    ])
    @MainActor
    func filesGivenTogether(names: [String]) async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        let options = try MetamodelOptions.parse(names.flatMap { ["--metamodel", files.path($0)] })
        let resourceSet = try #require(try await options.resourceSet())
        try await MultiFileMetamodel.expectOneMetamodel(in: resourceSet)
    }

    @Test("a metamodel file registers the files that it refers to")
    @MainActor
    func referencedFileIsRegistered() async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        let options = try MetamodelOptions.parse(["-m", files.path("shapes.ecore")])
        let resourceSet = try #require(try await options.resourceSet())
        try await MultiFileMetamodel.expectOneMetamodel(in: resourceSet)
    }

    @Test("files loaded into one resource set share their packages")
    @MainActor
    func loadPackagesShareOneResourceSet() async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        let (resourceSet, reads) = await RemoteReads.offlineResourceSet()
        let shapes = try #require(
            try await MetamodelRegistration.loadPackages(at: files.path("shapes.ecore"), in: resourceSet).first)
        let base = try #require(
            try await MetamodelRegistration.loadPackages(at: files.path("base.ecore"), in: resourceSet).first)
        let named = try #require(base.getEClass("Named"))
        #expect(shapes.getEClass("Shape")?.eSuperTypes.map(\.id) == [named.id])
        #expect(await resourceSet.count() == 2)
        #expect(await reads.uris.isEmpty)
    }

    @Test("a reference by namespace URI resolves against the metamodel files whatever their order", arguments: [
        ["base.ecore", "shapes-ns.ecore"], ["shapes-ns.ecore", "base.ecore"],
    ])
    @MainActor
    func namespaceReferenceResolvesAgainstMetamodelFile(names: [String]) async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        var report = ""
        let (resourceSet, reads) = await RemoteReads.offlineResourceSet()
        await MetamodelRegistration.mapNamespaceURIs(of: names.map(files.path), in: resourceSet)
        for name in names {
            try await MetamodelRegistration.registerMetamodels(
                at: files.path(name), into: resourceSet, diagnosticOutput: { report += $0 })
        }
        try await MultiFileMetamodel.expectOneMetamodel(in: resourceSet)
        #expect(report.isEmpty, "\(report)")
        #expect(await reads.uris.isEmpty)
    }

    @Test("metamodel files of one command resolve references by namespace URI whatever their order", arguments: [
        ["base.ecore", "shapes-ns.ecore"], ["shapes-ns.ecore", "base.ecore"],
    ])
    @MainActor
    func commandFilesAreOrderIndependent(names: [String]) async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        let options = try MetamodelOptions.parse(names.flatMap { ["--metamodel", files.path($0)] })
        let resourceSet = try #require(try await options.resourceSet())
        try await MultiFileMetamodel.expectOneMetamodel(in: resourceSet)
        for resource in await resourceSet.getResources() {
            #expect(await resource.loadDiagnostics.isEmpty, "\(resource.uri)")
        }
    }

    @Test("a target with a scheme is a URI, any other target a path", arguments: [
        ("file:/models/base.ecore", "file:///models/base.ecore"), ("file:///models/base.ecore", "file:///models/base.ecore"),
        ("urn:example:base", "urn:example:base"), ("https://example.org/base.ecore", "https://example.org/base.ecore"),
    ])
    func uriTargetsKeepTheirScheme(target: String, expected: String) {
        #expect(URIMapOptions.location(of: target) == URIReference.canonicalise(expected))
    }

    @Test("a directory target keeps or lacks its trailing slash whether or not the directory exists")
    func directoryTargets() throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        let existing = files.directory.path
        #expect(!URIMapOptions.location(of: existing).hasSuffix("/"))
        #expect(URIMapOptions.location(of: existing + "/").hasSuffix("/"))
        let missing = files.directory.appendingPathComponent("missing").path
        #expect(!URIMapOptions.location(of: missing).hasSuffix("/"))
        #expect(URIMapOptions.location(of: missing + "/").hasSuffix("/"))
        #expect(URIMapOptions.location(of: "C:/models/base.ecore").hasPrefix(DocumentLocation.fileScheme + ":"))
    }

    @Test("the resource of a metamodel file read as a model holds its first root package only")
    @MainActor
    func modelResourceHoldsFirstRoot() async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        let path = files.path("two-roots.ecore")
        try MultiFileMetamodel.twoRoots.write(toFile: path, atomically: true, encoding: .utf8)
        let resourceSet = ResourceSet()
        let first = try await MetamodelRegistration.registerMetamodel(at: path, into: resourceSet)
        let resource = await MetamodelRegistration.modelResource(at: path, holding: first, in: resourceSet)

        #expect(first.name == "first")
        #expect(await resource.getRootObjects().map { $0.id } == [first.id])
        #expect(resource.uri == URIReference.canonicalise(files.url("two-roots.ecore").absoluteString))
        #expect(await resource.resourceSet === resourceSet)
    }

    @Test("the further root packages of a metamodel file read as a model resolve by position and by name")
    @MainActor
    func furtherRootsOfModelResolve() async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        let path = files.path("two-roots.ecore")
        try MultiFileMetamodel.twoRoots.write(toFile: path, atomically: true, encoding: .utf8)
        let resourceSet = ResourceSet()
        let first = try await MetamodelRegistration.registerMetamodel(at: path, into: resourceSet)
        let resource = await MetamodelRegistration.modelResource(at: path, holding: first, in: resourceSet)

        let second = try #require(await resourceSet.getMetamodel(uri: "http://example.org/multifile/second"))
        #expect(second.name == "second")
        #expect(await ResourceProxy(uri: resource.uri, fragment: "/1").resolve(in: resourceSet) == second.id)
        #expect(await ResourceProxy(uri: resource.uri, fragment: "/0").resolve(in: resourceSet) == first.id)
        let item = try #require(first.getEClass("Item"))
        #expect(second.getEClass("Special")?.eSuperTypes.map(\.id) == [item.id])
    }

    @Test("the URI map option reads the uri=path pairs it is given")
    func uriMapOption() throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        let options = try MetamodelFormatOptions.parse([
            "--uri-map", "\(MultiFileMetamodel.baseNamespace)=\(files.path("base.ecore"))",
        ])
        let location = URIReference.canonicalise(files.url("base.ecore").absoluteString)
        #expect(options.ecoreLoadOptions.uriMap == [MultiFileMetamodel.baseNamespace: location])
        #expect(throws: (any Error).self) { try MetamodelFormatOptions.parse(["--uri-map", "no-separator"]) }
    }

    @Test("a mapping without a target is a usage error that shows the form of a mapping")
    func uriMapWithoutTarget() {
        let mapping = MultiFileMetamodel.baseNamespace + "="
        do {
            _ = try MetamodelFormatOptions.parse(["--\(URIMapOptions.optionName)", mapping])
            Issue.record("a mapping without a target was accepted")
        } catch {
            let message = MetamodelFormatOptions.fullMessage(for: error)
            #expect(message.contains(mapping) && message.contains(URIMapOptions.valueName), "\(message)")
            #expect(MetamodelFormatOptions.exitCode(for: error) == .validationFailure, "\(message)")
        }
    }

    @Test("a reference by namespace URI resolves through the URI map option")
    @MainActor
    func namespaceReferenceResolvesThroughURIMap() async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        let format = try MetamodelFormatOptions.parse([
            "--uri-map", "\(MultiFileMetamodel.baseNamespace)=\(files.path("base.ecore"))",
        ])
        let (resourceSet, reads) = await RemoteReads.offlineResourceSet()
        try await MetamodelRegistration.registerMetamodels(
            at: files.path("shapes-ns.ecore"), into: resourceSet, options: format.ecoreLoadOptions)
        try await MultiFileMetamodel.expectOneMetamodel(in: resourceSet)
        #expect(await reads.uris.isEmpty)
    }

    @Test("a reference that cannot be resolved is reported as a warning")
    @MainActor
    func unresolvedReferenceIsReported() async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        for verbose in [false, true] {
            var report = ""
            let (resourceSet, reads) = await RemoteReads.offlineResourceSet()
            try await MetamodelRegistration.registerMetamodels(
                at: files.path("shapes-ns.ecore"), into: resourceSet, verbose: verbose, diagnosticOutput: { report += $0 })
            let requested = await reads.uris
            #expect(Set(requested) == [MultiFileMetamodel.baseNamespace], "\(requested)")
            let lines = report.split(separator: "\n")
            #expect(lines.filter { $0.hasPrefix("warning:") }.count == 1, "\(report)")
            #expect(report.contains("to '\(MultiFileMetamodel.baseNamespace)' cannot be resolved"), "\(report)")
            #expect(report.contains("the first in 'eSuperTypes' of 'shapes::Shape'"), "\(report)")
            #expect(report.contains("\(MultiFileMetamodel.baseNamespace)#//Named") == verbose, "\(report)")
            #expect(report.contains("'shapes::Shape::tags'") == verbose, "\(report)")
        }
    }

    @Test("metamodel files whose references resolve report nothing")
    @MainActor
    func resolvedReferencesReportNothing() async throws {
        let files = try MultiFileMetamodel()
        defer { files.remove() }
        var report = ""
        let (resourceSet, reads) = await RemoteReads.offlineResourceSet()
        for name in ["base.ecore", "shapes.ecore", "shapes-ns.ecore"] {
            try await MetamodelRegistration.registerMetamodels(
                at: files.path(name), into: resourceSet, diagnosticOutput: { report += $0 })
        }
        #expect(report.isEmpty, "\(report)")
        #expect(await reads.uris.isEmpty)
    }
}
