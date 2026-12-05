//
// RemoteLoadingCommandTests.swift
// swift-mtl-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore
import Foundation
import ModellingCommandLine
import Testing

@testable import swift_mtl

/// A transport that serves the remote `base` metamodel from memory and records its requests.
///
/// It stands for the network in the tests that run a command with `--allow-remote`.
private actor BaseTransport {
    /// The `base` metamodel, which declares the class `Named`.
    static let document = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="base"
            nsURI="http://example.org/remote/base" nsPrefix="base">
          <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true"/>
        </ecore:EPackage>
        """

    /// The locations that the transport was asked for, in order.
    private(set) var requested: [String] = []

    /// Serves a request with the `base` metamodel.
    ///
    /// - Parameter request: The request.
    /// - Returns: A successful response.
    func serve(_ request: RemoteURIHandler.Request) -> RemoteURIHandler.Response {
        requested.append(request.url.absoluteString)
        return RemoteURIHandler.Response(statusCode: 200, data: Data(Self.document.utf8))
    }

    /// A remote handler that reads through this transport.
    nonisolated var handler: RemoteURIHandler {
        RemoteURIHandler(transport: { request in await self.serve(request) })
    }
}

/// Finds the commands of a tool that take the option that allows remote loading.
///
/// A command takes the option if its help lists it among its options, so that the option is
/// found as a user sees it, whichever option group of the command declares it.
enum RemoteOptionCommands {
    /// A command and every command below it.
    ///
    /// - Parameter command: The root command of a tool, or a command within it.
    /// - Returns: The command followed by the commands below it, depth first.
    static func tree(of command: any ParsableCommand.Type) -> [any ParsableCommand.Type] {
        [command] + command.configuration.subcommands.flatMap { tree(of: $0) }
    }

    /// Whether the help of a command lists `--allow-remote` among its options.
    ///
    /// Options are listed on indented lines that start with their names; the discussion of a
    /// command, which may name the option as well, starts at the margin.
    ///
    /// - Parameters:
    ///   - command: The command.
    ///   - root: The root command of the tool.
    /// - Returns: `true` if an option line of the help starts with `--allow-remote`.
    static func takesRemoteLoadingOption(
        _ command: any ParsableCommand.Type, below root: any ParsableCommand.Type
    ) -> Bool {
        let name = "--" + RemoteLoadingOptions.optionName
        return root.helpMessage(for: command, includeHidden: true, columns: 10_000)
            .split(separator: "\n")
            .contains { line in
                guard line.first == " " else { return false }
                let option = line.drop { $0 == " " }
                return option.hasPrefix(name) && (option.count == name.count || option.dropFirst(name.count).first == " ")
            }
    }
}

/// Tests that `swift-mtl` reads remote documents only when it is allowed to.
///
/// No test reaches the network: a command run with `--allow-remote` reads through a transport
/// that serves documents from memory, and the host that the documents name cannot exist.
@Suite("swift-mtl - remote documents")
struct RemoteLoadingCommandTests {
    /// The location of a remote document that a metamodel refers to.
    static let remoteBase = "https://models.invalid/base.ecore"

    /// A metamodel whose class extends a class of a remote document.
    static let shapes = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="shapes"
            nsURI="http://example.org/remote/shapes" nsPrefix="shapes">
          <eClassifiers xsi:type="ecore:EClass" name="Shape" eSuperTypes="https://models.invalid/base.ecore#//Named"/>
        </ecore:EPackage>

        """

    @Test("every command that takes --allow-remote returns its options for the entry point, and no other does")
    func commandsTakingOptionReturnIt() {
        let root = SwiftMTLCommand.self
        let commands = RemoteOptionCommands.tree(of: root)
        for command in commands {
            let takesOption = RemoteOptionCommands.takesRemoteLoadingOption(command, below: root)
            #expect(takesOption == (command is any ReferenceResolvingCommand.Type), "\(command)")
        }
        #expect(commands.contains { RemoteOptionCommands.takesRemoteLoadingOption($0, below: root) })
    }

    /// A template whose main template takes one package and writes its name.
    static let template = """
        [module Names('http://www.eclipse.org/emf/2002/Ecore')]

        [template main(pkg : EPackage)]
        [file (pkg.name + '.txt', 'overwrite', 'UTF-8')][pkg.name/][/file]
        [/template]

        """

    @Test("a command run with --allow-remote reads through the remote handler, one without reads nothing",
        arguments: [true, false])
    @MainActor
    func commandReadsThroughHandlerOnlyWithOption(given: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let metamodel = directory.appendingPathComponent("shapes.ecore")
        let module = directory.appendingPathComponent("Names.mtl")
        try Self.shapes.write(to: metamodel, atomically: true, encoding: .utf8)
        try Self.template.write(to: module, atomically: true, encoding: .utf8)
        let transport = BaseTransport()
        let arguments = [
            "generate", module.path, "--model", metamodel.path,
            "--output", directory.appendingPathComponent("out").path,
        ] + (given ? ["--\(RemoteLoadingOptions.optionName)"] : [])

        var command = try SwiftMTLCommand.parseAsRoot(arguments)
        try await RemoteLoadingOptions.run(&command, through: transport.handler)

        #expect(Set(await transport.requested) == (given ? [Self.remoteBase] : []))
    }

    /// A remote location on the loopback interface at a port where nothing listens.
    ///
    /// Reading it fails at once without leaving the machine, so a run that is allowed to read
    /// remote documents is told apart from one that refuses to.
    static let loopbackBase = "http://127.0.0.1:9/base.ecore"

    @Test("the tool reads a remote document only when its command line gives --allow-remote", arguments: [true, false])
    func entryPointAppliesOption(given: Bool) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let metamodel = directory.appendingPathComponent("shapes.ecore")
        try Self.shapes.replacingOccurrences(of: Self.remoteBase, with: Self.loopbackBase)
            .write(to: metamodel, atomically: true, encoding: .utf8)
        let module = directory.appendingPathComponent("Names.mtl")
        try Self.template.write(to: module, atomically: true, encoding: .utf8)
        let arguments = [
            "generate", module.path, "--model", metamodel.path,
            "--output", directory.appendingPathComponent("out").path,
        ]
        let result = try await executeSwiftMTL(
            command: arguments[0], arguments: Array(arguments.dropFirst()) + (given ? ["--\(RemoteLoadingOptions.optionName)"] : []))
        let report = result.stderr
        let refusal = "remote loading is not allowed; give a file that defines it with --\(MetamodelOptions.optionName) "
            + "or map it to a file with --\(URIMapOptions.optionName) \(URIMapOptions.valueName); "
            + "give --\(RemoteLoadingOptions.optionName) only if it is to be read from the network"
        #expect(report.contains("to '\(Self.loopbackBase)' cannot be resolved"), "\(report)")
        #expect(report.contains(refusal) == !given, "\(report)")
    }
}
