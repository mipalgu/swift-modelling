//
// ComposeCommandTests.swift
// swift-ecore-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore
import Foundation
import ModellingCommandLine
import Testing

@testable import swift_ecore

/// Runs the compose command.
///
/// - Parameter arguments: The arguments after the subcommand.
/// - Returns: The result of the command.
@MainActor
private func compose(_ arguments: [String]) async throws -> SubprocessResult {
    try await executeSwiftEcore(command: "compose", arguments: arguments)
}

/// Runs the retype command.
///
/// - Parameter arguments: The arguments after the subcommand.
/// - Returns: The result of the command.
@MainActor
private func retype(_ arguments: [String]) async throws -> SubprocessResult {
    try await executeSwiftEcore(command: "retype", arguments: arguments)
}

/// The path of a composition fixture.
///
/// - Parameter name: The file name within the `compose` resources.
/// - Returns: The path.
private func fixture(_ name: String) throws -> String {
    try loadTestResource(named: name, subdirectory: "compose").path
}

/// The paths of the modular metamodels of the toy family, in composition order.
///
/// - Returns: The paths of `base.ecore`, `shapes.ecore` and `drawing.ecore`.
private func family() throws -> [String] {
    try ["base.ecore", "shapes.ecore", "drawing.ecore"].map(fixture)
}

/// The namespace URI of the `base` package of the toy family.
private let baseURI = "http://example.org/base"

/// The namespace URI of the `shapes` package of the toy family.
private let shapesURI = "http://example.org/shapes"

/// The options that flatten the toy family into the package `picture`.
private let pictureOptions = [
    "--name", "picture", "--ns-uri", "http://example.org/picture", "--ns-prefix", "picture",
]

/// A URI handler that refuses every document outside the file system, so that a test never
/// reaches the network.
private struct FileSystemOnlyHandler: URIHandler {
    /// The scheme of the URIs that are left to the file handler.
    static let fileScheme = "file"

    /// Whether a URI has a scheme other than `file`.
    ///
    /// - Parameter uri: The URI.
    /// - Returns: `true` for a URI outside the file system.
    func canHandle(_ uri: String) -> Bool {
        guard let scheme = URL(string: uri)?.scheme?.lowercased() else { return false }
        return scheme != Self.fileScheme
    }

    /// Refuses to read.
    ///
    /// - Parameter uri: The URI.
    /// - Returns: Never.
    /// - Throws: `URIHandlerError.notFound` always.
    func read(_ uri: String) async throws -> Data { throw URIHandlerError.notFound(uri) }

    /// Refuses to write.
    ///
    /// - Parameters:
    ///   - data: The bytes.
    ///   - uri: The URI.
    /// - Throws: `URIHandlerError.notFound` always.
    func write(_ data: Data, to uri: String) async throws { throw URIHandlerError.notFound(uri) }

    /// Reports that nothing exists outside the file system.
    ///
    /// - Parameter uri: The URI.
    /// - Returns: `false`.
    func exists(_ uri: String) async -> Bool { false }
}

/// Writes the toy family into a directory with every reference between its files written by
/// namespace URI instead of by file name.
///
/// - Parameter directory: The directory that receives `base.ecore`, `shapes.ecore` and
///   `drawing.ecore`.
/// - Returns: The paths of the files, in the order base, shapes, drawing.
private func writeFamilyByNamespace(into directory: URL) throws -> [String] {
    try ["base", "shapes", "drawing"].map { name in
        var text = try String(contentsOfFile: try fixture("\(name).ecore"), encoding: .utf8)
        for other in ["base", "shapes", "drawing"] {
            text = text.replacingOccurrences(of: "\(other).ecore#", with: "http://example.org/\(other)#")
        }
        let url = directory.appendingPathComponent("\(name).ecore")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url.path
    }
}

/// A metamodel whose class extends a class of a file that does not exist.
private let dangling = """
    <?xml version="1.0" encoding="UTF-8"?>
    <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
        xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="extras" nsURI="http://example.org/extras" nsPrefix="extras">
      <eClassifiers xsi:type="ecore:EClass" name="Sticker" eSuperTypes="base.ecore#//Named missing.ecore#//Gone"/>
    </ecore:EPackage>

    """

/// A metamodel whose class extends a class of the `base` package, named by its namespace URI.
private let byNamespace = """
    <?xml version="1.0" encoding="UTF-8"?>
    <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
        xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="tags" nsURI="http://example.org/tags" nsPrefix="tags">
      <eClassifiers xsi:type="ecore:EClass" name="Tag" eSuperTypes="http://example.org/base#//Named"/>
    </ecore:EPackage>

    """

/// A metamodel with one class that refers to nothing.
private let plain = """
    <?xml version="1.0" encoding="UTF-8"?>
    <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
        xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="notes" nsURI="http://example.org/notes" nsPrefix="notes">
      <eClassifiers xsi:type="ecore:EClass" name="Note"/>
    </ecore:EPackage>

    """

/// The namespace URI of a metamodel that no test provides.
private let unknownURI = "http://example.org/unknown"

/// Writes a copy of the `base` metamodel whose extra class extends a class of a namespace that
/// no test provides.
///
/// - Parameter url: The location of the copy.
/// - Throws: The error of the file system.
private func writeBaseWithDanglingReference(to url: URL) throws {
    let text = try String(contentsOfFile: try fixture("base.ecore"), encoding: .utf8).replacingOccurrences(
        of: "</ecore:EPackage>",
        with: """
              <eClassifiers xsi:type="ecore:EClass" name="Tagged" eSuperTypes="\(unknownURI)#//Thing"/>
            </ecore:EPackage>
            """)
    try text.write(to: url, atomically: true, encoding: .utf8)
}

/// The lines of standard error that report a warning.
///
/// - Parameter result: The result of a command.
/// - Returns: The lines that start with `warning: `.
private func warnings(of result: SubprocessResult) -> [Substring] {
    result.stderr.split(separator: "\n").filter { $0.hasPrefix(ConversionWarningReport.warningPrefix) }
}

/// The text by which a warning says that a reference cannot be resolved.
private let unresolvedPhrase = "cannot be resolved"

/// Whether a command warned that a reference of a file to a target cannot be resolved.
///
/// - Parameters:
///   - result: The result of a command.
///   - file: The file as the warning names it, or a part of its name.
///   - target: The target of the reference, or the document that holds it.
/// - Returns: `true` if a line of standard error starts with `warning: `, names the file before
///   the first `: ` after it, and says that a reference to the target cannot be resolved.
private func warns(_ result: SubprocessResult, in file: String, about target: String) -> Bool {
    warnings(of: result).contains { line in
        let named = line.dropFirst(ConversionWarningReport.warningPrefix.count).components(separatedBy: ": ").first ?? ""
        return named.hasSuffix(file) && line.contains(target) && line.contains(unresolvedPhrase)
    }
}

/// A transport that serves every remote document as the `base` metamodel and records the
/// locations it is asked for, so that no test reaches the network.
private actor RemoteBaseTransport {
    /// The locations that the transport was asked for, in order.
    private(set) var requested: [String] = []

    /// Serves a request with the `base` metamodel of the fixtures.
    ///
    /// - Parameter request: The request.
    /// - Returns: A successful response.
    func serve(_ request: RemoteURIHandler.Request) -> RemoteURIHandler.Response {
        requested.append(request.url.absoluteString)
        let data = (try? Data(contentsOf: URL(fileURLWithPath: try fixture("base.ecore")))) ?? Data()
        return RemoteURIHandler.Response(statusCode: 200, data: data)
    }

    /// A remote handler that reads through this transport.
    nonisolated var handler: RemoteURIHandler {
        RemoteURIHandler(transport: { request in await self.serve(request) })
    }
}

/// The location of a remote document that a test metamodel refers to; its host cannot exist.
private let remoteBase = "https://models.invalid/base.ecore"

@Suite("swift-ecore compose")
struct ComposeCommandTests {
    @Test("an unresolved reference among the inputs is an error that names it, unless allowed")
    @MainActor
    func unresolvedInputReference() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        try FileManager.default.copyItem(
            at: URL(fileURLWithPath: try fixture("base.ecore")), to: directory.appendingPathComponent("base.ecore"))
        let extras = directory.appendingPathComponent("extras.ecore")
        try dangling.write(to: extras, atomically: true, encoding: .utf8)
        let inputs = [directory.appendingPathComponent("base.ecore").path, extras.path]
        let output = directory.appendingPathComponent("merged.ecore").path
        let options = ["--name", "merged", "--ns-uri", "http://example.org/merged", "-o", output]

        let refused = try await compose(inputs + options)
        #expect(!refused.succeeded)
        #expect(refused.stderr.contains("warning:"), "\(refused.stderr)")
        #expect(refused.stderr.contains("missing.ecore#//Gone"), "\(refused.stderr)")
        #expect(refused.stderr.contains("--allow-unresolved"), "\(refused.stderr)")
        #expect(!FileManager.default.fileExists(atPath: output))

        let allowed = try await compose(inputs + options + ["--allow-unresolved"])
        #expect(allowed.succeeded, "\(allowed.stdout)\(allowed.stderr)")
        #expect(warns(allowed, in: extras.path, about: "missing.ecore"), "\(allowed.stderr)")
        let text = try String(contentsOfFile: output, encoding: .utf8)
        #expect(text.contains("missing.ecore#//Gone"), "\(text)")
    }

    @Test("references by namespace URI between the inputs resolve whatever their order", arguments: [false, true])
    @MainActor
    func inputOrderIndependence(reversed: Bool) async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        var inputs = try writeFamilyByNamespace(into: directory)
        if reversed { inputs.reverse() }
        let output = directory.appendingPathComponent("family.ecore")
        let result = try await compose(inputs + ["--mode", "multi-root", "-o", output.path])
        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
        let roots = try await EPackage.rootPackages(url: output)
        let shape = try #require(roots.lazy.compactMap { $0.getEClass("Shape") }.first)
        let named = try #require(roots.lazy.compactMap { $0.getEClass("Named") }.first)
        #expect(shape.eSuperTypes.map(\.id) == [named.id])
    }

    @Test("flattens the family into a package equal to the hand-written one, with a trace")
    @MainActor
    func flatten() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let output = directory.appendingPathComponent("picture.ecore").path
        let trace = directory.appendingPathComponent("picture-trace.json").path
        let result = try await compose(
            try family() + pictureOptions + ["--annotations-from", baseURI, "-o", output, "--trace", trace])
        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(result.stdout.contains(output))

        let comparison = try await executeSwiftEcore(
            command: "compare", arguments: ["--exit-code", try fixture("picture.ecore"), output])
        #expect(comparison.succeeded, "\(comparison.stdout)\(comparison.stderr)")

        let decoded = try CompositionTrace(jsonData: Data(contentsOf: URL(fileURLWithPath: trace)))
        #expect(decoded.mode == .flatten)
        #expect(decoded.entries.count == 7)
        let circle = MetamodelElementKey(packageURI: shapesURI, name: "Circle")
        #expect(decoded.composed(for: circle) == MetamodelElementKey(packageURI: "http://example.org/picture", name: "Circle"))
    }

    @Test("composing the same files twice writes identical bytes")
    @MainActor
    func deterministic() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        var outputs: [Data] = []
        for run in 1...2 {
            let output = directory.appendingPathComponent("picture-\(run).ecore")
            let trace = directory.appendingPathComponent("trace-\(run).json")
            let result = try await compose(
                try family() + pictureOptions + [
                    "--annotations-from", baseURI, "--origin-annotations", "-o", output.path, "--trace", trace.path,
                ])
            #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
            outputs.append(try Data(contentsOf: output))
            outputs.append(try Data(contentsOf: trace))
        }
        #expect(outputs[0] == outputs[2])
        #expect(outputs[1] == outputs[3])
        #expect(String(decoding: outputs[0], as: UTF8.self).contains(CompositionOriginAnnotation.source))
    }

    @Test("clashing package documentation is an error unless a policy decides")
    @MainActor
    func packageAnnotationPolicy() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let output = directory.appendingPathComponent("picture.ecore").path
        let clash = try await compose(try family() + pictureOptions + ["-o", output])
        #expect(!clash.succeeded)
        for fragment in ["documentation", "Shared vocabulary.", "Shapes of a drawing.", baseURI, shapesURI] {
            #expect(clash.stderr.contains(fragment), "\(fragment): \(clash.stderr)")
        }
        #expect(!FileManager.default.fileExists(atPath: output))

        let dropped = try await compose(try family() + pictureOptions + ["--package-annotations", "drop", "-o", output])
        #expect(dropped.succeeded, "\(dropped.stdout)\(dropped.stderr)")
        let package = try #require(try await EPackage.rootPackages(url: URL(fileURLWithPath: output)).first)
        #expect(package.eAnnotations.isEmpty)
        #expect(package.getEClass("Named")?.eAnnotations.isEmpty == false)

        let conflicting = try await compose(
            try family() + pictureOptions + [
                "--package-annotations", "drop", "--annotations-from", baseURI, "-o", output, "--force",
            ])
        #expect(!conflicting.succeeded)
    }

    @Test("applies a rename map and a classifier order")
    @MainActor
    func renamesAndOrder() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let output = directory.appendingPathComponent("picture.ecore").path
        let result = try await compose(
            try family() + pictureOptions + [
                "--annotations-from", baseURI, "--renames", try fixture("renames.json"),
                "--classifier-order", try fixture("order.txt"), "-o", output,
            ])
        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        let package = try #require(try await EPackage.rootPackages(url: URL(fileURLWithPath: output)).first)
        #expect(package.eClassifiers.map { $0.name } == ["Named", "Colour", "Shape", "Disc", "Label", "Square", "Drawing"])
        let shape = try #require(package.getEClass("Shape"))
        #expect(package.getEClass("Disc")?.eSuperTypes.map(\.id) == [shape.id])
    }

    @Test("reports every name clash with both origins")
    @MainActor
    func nameClashes() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        var inputs: [String] = []
        for side in ["left", "right"] {
            let url = directory.appendingPathComponent("\(side).ecore")
            try """
                <?xml version="1.0" encoding="UTF-8"?>
                <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                    xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="\(side)" nsURI="http://example.org/\(side)" nsPrefix="\(side)">
                  <eClassifiers xsi:type="ecore:EClass" name="Item"/>
                  <eClassifiers xsi:type="ecore:EClass" name="Node"/>
                </ecore:EPackage>
                """.write(to: url, atomically: true, encoding: .utf8)
            inputs.append(url.path)
        }
        let output = directory.appendingPathComponent("merged.ecore").path
        let result = try await compose(inputs + ["--name", "merged", "--ns-uri", "http://example.org/merged", "-o", output])
        #expect(!result.succeeded)
        for fragment in ["Item", "Node", "http://example.org/left", "http://example.org/right"] {
            #expect(result.stderr.contains(fragment), "\(fragment): \(result.stderr)")
        }
        #expect(!FileManager.default.fileExists(atPath: output))
    }

    @Test("nests the packages or writes them as several roots that reload with every reference resolved")
    @MainActor
    func nestAndMultiRoot() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        for mode in ["nest", "multi-root"] {
            let output = directory.appendingPathComponent("\(mode).ecore")
            var arguments = try family() + ["--mode", mode, "-o", output.path]
            if mode == "nest" { arguments += pictureOptions }
            let result = try await compose(arguments)
            #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
            let text = try String(contentsOf: output, encoding: .utf8)
            #expect(!text.contains(".ecore#"), "\(mode)")
            let roots = try await EPackage.rootPackages(url: output)
            let packages = mode == "nest" ? roots.flatMap(\.eSubpackages) : roots
            #expect(packages.map(\.name) == ["base", "shapes", "drawing"], "\(mode)")
            let named = try #require(packages.first?.getEClass("Named"))
            let shape = try #require(packages.dropFirst().first?.getEClass("Shape"))
            let drawing = try #require(packages.last?.getEClass("Drawing"))
            #expect(shape.eSuperTypes.map(\.id) == [named.id])
            #expect(drawing.getEReference(name: "shapes")?.eType.id == shape.id)
            #expect(drawing.getEReference(name: "shapes")?.opposite == shape.getEReference(name: "drawing")?.id)
            #expect(packages[1].getEAnnotationDetail(
                source: AnnotationSource.genModel, key: AnnotationSource.GenModelKey.documentation) == "Shapes of a drawing.")
        }
    }

    @Test("rejects fewer than two inputs, a missing package name and an existing output")
    @MainActor
    func usageErrors() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let output = directory.appendingPathComponent("picture.ecore").path
        let single = try await compose([try fixture("base.ecore")] + pictureOptions + ["-o", output])
        #expect(!single.succeeded)
        let unnamed = try await compose(try family() + ["--annotations-from", baseURI, "-o", output])
        #expect(!unnamed.succeeded)
        #expect(unnamed.stderr.contains("name"), "\(unnamed.stderr)")
        try "".write(toFile: output, atomically: true, encoding: .utf8)
        let existing = try await compose(try family() + pictureOptions + ["--annotations-from", baseURI, "-o", output])
        #expect(!existing.succeeded)
        #expect(existing.stderr.contains(output), "\(existing.stderr)")
        let forced = try await compose(
            try family() + pictureOptions + ["--annotations-from", baseURI, "-o", output, "--force"])
        #expect(forced.succeeded, "\(forced.stdout)\(forced.stderr)")
    }

    @Test("the composed package takes the given namespace prefix, or else its name")
    @MainActor
    func namespacePrefix() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let named = directory.appendingPathComponent("named.ecore")
        let prefixed = directory.appendingPathComponent("prefixed.ecore")
        let options = ["--mode", "nest", "--name", "family", "--ns-uri", "http://example.org/family"]
        let defaulted = try await compose(try family() + options + ["-o", named.path])
        #expect(defaulted.succeeded, "\(defaulted.stdout)\(defaulted.stderr)")
        #expect(try await EPackage.rootPackages(url: named).first?.nsPrefix == "family")
        let given = try await compose(try family() + options + ["--ns-prefix", "fam", "-o", prefixed.path])
        #expect(given.succeeded, "\(given.stdout)\(given.stderr)")
        let package = try #require(try await EPackage.rootPackages(url: prefixed).first)
        #expect(package.nsPrefix == "fam")
        #expect(package.eSubpackages.map(\.nsPrefix) == ["base", "shapes", "drawing"])
    }

    @Test("a reference to a namespace URI that is not among the inputs only warns")
    @MainActor
    func unknownNamespaceWarns() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let tags = directory.appendingPathComponent("tags.ecore")
        let notes = directory.appendingPathComponent("notes.ecore")
        try byNamespace.write(to: tags, atomically: true, encoding: .utf8)
        try plain.write(to: notes, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("out.ecore")
        let result = try await compose([tags.path, notes.path, "--mode", "multi-root", "-o", output.path])
        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(warnings(of: result).count == 1, "\(result.stderr)")
        #expect(warns(result, in: tags.path, about: "http://example.org/base"), "\(result.stderr)")
        #expect(FileManager.default.fileExists(atPath: output.path))
    }

    @Test("a reference to the namespace URI of another input that cannot be resolved is an error")
    @MainActor
    func unresolvedInputNamespaceIsAnError() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let tags = directory.appendingPathComponent("tags.ecore")
        try byNamespace.replacingOccurrences(of: "base#//Named", with: "base#//Missing")
            .write(to: tags, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("out.ecore")
        let inputs = [try fixture("base.ecore"), tags.path, "--mode", "multi-root", "-o", output.path]
        let refused = try await compose(inputs)
        #expect(!refused.succeeded)
        #expect(warns(refused, in: tags.path, about: "http://example.org/base"), "\(refused.stderr)")
        #expect(
            refused.stderr.contains(
                "The input metamodels refer to what cannot be resolved: http://example.org/base#//Missing"),
            "\(refused.stderr)")
        #expect(!FileManager.default.fileExists(atPath: output.path))
        let allowed = try await compose(inputs + ["--allow-unresolved"])
        #expect(allowed.succeeded, "\(allowed.stdout)\(allowed.stderr)")
    }

    @Test("--uri-map names the file of a namespace, and the warnings of that file are reported")
    @MainActor
    func uriMapResolvesNamespace() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let tags = directory.appendingPathComponent("tags.ecore")
        let notes = directory.appendingPathComponent("notes.ecore")
        let mapped = directory.appendingPathComponent("vocabulary.ecore")
        try byNamespace.write(to: tags, atomically: true, encoding: .utf8)
        try plain.write(to: notes, atomically: true, encoding: .utf8)
        try writeBaseWithDanglingReference(to: mapped)
        let output = directory.appendingPathComponent("out.ecore")
        let result = try await compose([
            tags.path, notes.path, "--mode", "multi-root", "-o", output.path,
            "--uri-map", "http://example.org/base=\(mapped.path)",
        ])
        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(warnings(of: result).count == 1, "\(result.stderr)")
        #expect(warns(result, in: "vocabulary.ecore", about: unknownURI), "\(result.stderr)")
        let text = try String(contentsOf: output, encoding: .utf8)
        #expect(text.contains("eSuperTypes=\"http://example.org/base#//Named\""), "\(text)")
    }

    @Test("--allow-remote lets the command read a remote document, and without it nothing is read",
        arguments: [true, false])
    func remoteLoading(given: Bool) async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let tags = directory.appendingPathComponent("tags.ecore")
        let notes = directory.appendingPathComponent("notes.ecore")
        try byNamespace.replacingOccurrences(of: "http://example.org/base#", with: "\(remoteBase)#")
            .write(to: tags, atomically: true, encoding: .utf8)
        try plain.write(to: notes, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("out.ecore")
        let transport = RemoteBaseTransport()
        var command = try SwiftEcoreCommand.parseAsRoot(
            ["compose", tags.path, notes.path, "--mode", "multi-root", "-o", output.path]
                + (given ? ["--\(RemoteLoadingOptions.optionName)"] : []))
        #expect(command is any ReferenceResolvingCommand)
        try await RemoteLoadingOptions.run(&command, through: transport.handler)
        #expect(await transport.requested == (given ? [remoteBase] : []))
        #expect(FileManager.default.fileExists(atPath: output.path))
    }
}

@Suite("swift-ecore retype")
struct RetypeCommandTests {
    /// Composes the toy family into a temporary directory.
    ///
    /// - Parameter directory: The directory that receives `picture.ecore` and `trace.json`.
    /// - Returns: The paths of the composed metamodel and of the trace.
    /// - Throws: An expectation failure if the composition fails.
    @MainActor
    private func composeFamily(into directory: URL) async throws -> (metamodel: String, trace: String) {
        let metamodel = directory.appendingPathComponent("picture.ecore").path
        let trace = directory.appendingPathComponent("trace.json").path
        let result = try await compose(
            try family() + pictureOptions + ["--annotations-from", baseURI, "-o", metamodel, "--trace", trace])
        try #require(result.succeeded, "\(result.stdout)\(result.stderr)")
        return (metamodel, trace)
    }

    /// The metamodel options of the modular side.
    ///
    /// - Parameter side: The option that names the side.
    /// - Returns: The option followed by each modular metamodel.
    private func modular(_ side: String) throws -> [String] {
        try family().flatMap { [side, $0] }
    }

    @Test("retypes a model to the composed metamodel and back to an equal model")
    @MainActor
    func roundTrip() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let (metamodel, trace) = try await composeFamily(into: directory)
        let composed = directory.appendingPathComponent("sketch-picture.xmi").path
        let toComposed = try await retype(
            [try fixture("sketch.xmi"), "--trace", trace, "--direction", "to-composed"] + (try modular("--source-metamodel"))
                + ["--target-metamodel", metamodel, "-o", composed])
        #expect(toComposed.succeeded, "\(toComposed.stdout)\(toComposed.stderr)")
        let text = try String(contentsOfFile: composed, encoding: .utf8)
        #expect(text.contains("<picture:Drawing"))
        #expect(text.contains("xsi:type=\"picture:Circle\""))
        #expect(!text.contains(shapesURI))

        let restored = directory.appendingPathComponent("sketch.xmi").path
        let toModular = try await retype(
            [composed, "--trace", trace, "--direction", "to-modular", "--source-metamodel", metamodel]
                + (try modular("--target-metamodel")) + ["-o", restored])
        #expect(toModular.succeeded, "\(toModular.stdout)\(toModular.stderr)")
        let resourceSet = ResourceSet()
        await resourceSet.setURIHandlers([FileSystemOnlyHandler()])
        try await ModelIO.registerMetamodels(at: try family().map { URL(fileURLWithPath: $0) }, in: resourceSet)
        let original = try await ModelIO.load(url: URL(fileURLWithPath: try fixture("sketch.xmi")), resourceSet: resourceSet)
        let expected = directory.appendingPathComponent("expected.xmi")
        _ = try await ModelIO.save(original.resource, to: expected)
        let restoredText = try String(contentsOfFile: restored, encoding: .utf8)
        #expect(restoredText == (try String(contentsOf: expected, encoding: .utf8)))
        #expect(restoredText.contains("xsi:type=\"shapes:Circle\""))
        #expect(restoredText.contains("box"))

        let again = directory.appendingPathComponent("sketch-again.xmi").path
        let second = try await retype(
            [restored, "--trace", trace, "--direction", "to-composed"] + (try modular("--source-metamodel"))
                + ["--target-metamodel", metamodel, "-o", again])
        #expect(second.succeeded, "\(second.stdout)\(second.stderr)")
        #expect(try Data(contentsOf: URL(fileURLWithPath: again)) == Data(contentsOf: URL(fileURLWithPath: composed)))
    }

    @Test("an object whose class the trace does not cover is an error naming the object and the class")
    @MainActor
    func uncoveredClass() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let (metamodel, trace) = try await composeFamily(into: directory)
        let full = try CompositionTrace(jsonData: Data(contentsOf: URL(fileURLWithPath: trace)))
        let partial = CompositionTrace(mode: full.mode, entries: full.entries.filter { $0.source.name != "Square" })
        try partial.encoded().write(to: URL(fileURLWithPath: trace))
        let output = directory.appendingPathComponent("out.xmi").path
        let result = try await retype(
            [try fixture("sketch.xmi"), "--trace", trace, "--direction", "to-composed"] + (try modular("--source-metamodel"))
                + ["--target-metamodel", metamodel, "-o", output])
        #expect(!result.succeeded)
        for fragment in ["//@shapes.1", "Square", shapesURI] {
            #expect(result.stderr.contains(fragment), "\(fragment): \(result.stderr)")
        }
        #expect(!FileManager.default.fileExists(atPath: output))
    }

    @Test("metamodels that refer to each other by namespace URI retype a model whatever their order",
        arguments: [false, true])
    @MainActor
    func metamodelOrderIndependence(reversed: Bool) async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        var family = try writeFamilyByNamespace(into: directory)
        if reversed { family.reverse() }
        let (metamodel, trace) = try await composeFamily(into: directory)
        let output = directory.appendingPathComponent("sketch-picture.xmi").path
        let result = try await retype(
            [try fixture("sketch.xmi"), "--trace", trace, "--direction", "to-composed"]
                + family.flatMap { ["--source-metamodel", $0] } + ["--target-metamodel", metamodel, "-o", output])
        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
        #expect(try String(contentsOfFile: output, encoding: .utf8).contains("xsi:type=\"picture:Circle\""))
    }

    @Test("requires the metamodels of both sides")
    @MainActor
    func usage() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let (_, trace) = try await composeFamily(into: directory)
        let output = directory.appendingPathComponent("out.xmi").path
        let missing = try await retype(
            [try fixture("sketch.xmi"), "--trace", trace, "--direction", "to-composed"] + (try modular("--source-metamodel"))
                + ["-o", output])
        #expect(!missing.succeeded)
        #expect(missing.stderr.contains("--target-metamodel"), "\(missing.stderr)")
        #expect(!FileManager.default.fileExists(atPath: output))
    }

    @Test("a metamodel with a reference to a missing file stops the command unless --allow-unresolved is given")
    @MainActor
    func allowUnresolved() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let (metamodel, trace) = try await composeFamily(into: directory)
        let extras = directory.appendingPathComponent("extras.ecore")
        try dangling.replacingOccurrences(of: "base.ecore#//Named ", with: "")
            .write(to: extras, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("out.xmi").path
        let arguments = [try fixture("sketch.xmi"), "--trace", trace, "--direction", "to-composed"]
            + (try modular("--source-metamodel")) + ["--source-metamodel", extras.path, "--target-metamodel", metamodel, "-o", output]
        let refused = try await retype(arguments)
        #expect(!refused.succeeded)
        #expect(warns(refused, in: extras.path, about: "missing.ecore"), "\(refused.stderr)")
        #expect(refused.stderr.contains("--allow-unresolved"), "\(refused.stderr)")
        #expect(!FileManager.default.fileExists(atPath: output))
        let allowed = try await retype(arguments + ["--allow-unresolved"])
        #expect(allowed.succeeded, "\(allowed.stdout)\(allowed.stderr)")
        #expect(try String(contentsOfFile: output, encoding: .utf8).contains("xsi:type=\"picture:Circle\""))
    }

    @Test("--uri-map names the file of a namespace that the metamodels refer to")
    @MainActor
    func uriMap() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let family = try writeFamilyByNamespace(into: directory)
        let (metamodel, trace) = try await composeFamily(into: directory)
        let output = directory.appendingPathComponent("sketch-picture.xmi").path
        let result = try await retype(
            [try fixture("sketch.xmi"), "--trace", trace, "--direction", "to-composed"]
                + family.dropFirst().flatMap { ["--source-metamodel", $0] }
                + ["--target-metamodel", metamodel, "-o", output, "--uri-map", "http://example.org/base=\(family[0])"])
        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
        #expect(try String(contentsOfFile: output, encoding: .utf8).contains("name=\"sun\""))
    }

    @Test("the retype command takes the options that decide where referenced documents are read")
    func takesReferenceResolutionOptions() throws {
        let command = try SwiftEcoreCommand.parseAsRoot([
            "retype", "model.xmi", "--trace", "trace.json", "--direction", "to-composed", "--source-metamodel", "a.ecore",
            "--target-metamodel", "b.ecore", "-o", "out.xmi", "--uri-map", "http://example.org/base=base.ecore",
            "--allow-remote",
        ])
        let resolving = try #require(command as? any ReferenceResolvingCommand)
        #expect(resolving.referenceResolution.uriMap.mappings.map(\.uri) == ["http://example.org/base"])
        #expect(resolving.referenceResolution.remoteLoading.allowsRemoteLoading)
    }

    @Test("the documents and references that the compose and retype commands report are named without credentials")
    func reportsNameNoCredentials() {
        let document = "https://user:secret@models.invalid/base.ecore"
        let displayName = CompositionFiles.displayName(of: document)
        #expect(!displayName.contains("secret"), "\(displayName)")
        #expect(displayName.contains("models.invalid/base.ecore"), "\(displayName)")
        let description = CompositionCommandError.unresolvedReferences([document + "#//Named"]).errorDescription ?? ""
        #expect(!description.contains("secret"), "\(description)")
        #expect(description.contains("models.invalid/base.ecore#//Named"), "\(description)")
    }
}
