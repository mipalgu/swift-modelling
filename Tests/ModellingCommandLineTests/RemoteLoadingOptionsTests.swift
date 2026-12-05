//
// RemoteLoadingOptionsTests.swift
// ModellingCommandLineTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore
import Foundation
import ModellingCommandLine
import Testing

/// A transport that serves one document from memory and records the requests it receives.
///
/// It stands for the network wherever remote loading is in effect, so that no test reaches
/// any host.
actor RecordingTransport {
    /// The text of the document that every request receives.
    private let document: String

    /// The locations that the transport was asked for, in order.
    private(set) var requested: [String] = []

    /// Creates a transport.
    ///
    /// - Parameter document: The text of the document that every request receives.
    init(document: String) {
        self.document = document
    }

    /// Serves a request.
    ///
    /// - Parameter request: The request.
    /// - Returns: A successful response with the document.
    func serve(_ request: RemoteURIHandler.Request) -> RemoteURIHandler.Response {
        requested.append(request.url.absoluteString)
        return RemoteURIHandler.Response(statusCode: 200, data: Data(document.utf8))
    }

    /// A remote handler that reads through this transport.
    nonisolated var handler: RemoteURIHandler {
        RemoteURIHandler(transport: { request in await self.serve(request) })
    }
}

/// What a probe command observed while it ran, which it reports by throwing it.
struct ProbeOutcome: Error {
    /// Whether a new resource set allowed remote loading while the command ran.
    let allowedRemoteLoading: Bool
}

/// A command that takes the metamodel options and reports whether remote loading is in effect.
struct RemoteProbeCommand: AsyncParsableCommand, ReferenceResolvingCommand {
    /// The options that commands take for reading metamodels.
    @OptionGroup var format: MetamodelFormatOptions

    /// The options that decide where referenced documents are read, those of ``format``.
    var referenceResolution: ReferenceResolutionOptions { format.resolution }

    /// Reports whether a new resource set allows remote loading.
    ///
    /// - Throws: ``ProbeOutcome`` always, with the observation.
    func run() async throws {
        throw ProbeOutcome(allowedRemoteLoading: await ResourceSet().allowsRemoteLoading)
    }
}

/// A command that takes the metamodel options but does not return them to the entry point.
struct UndeclaredProbeCommand: AsyncParsableCommand {
    /// The options that commands take for reading metamodels.
    @OptionGroup var format: MetamodelFormatOptions

    /// Reports whether a new resource set allows remote loading.
    ///
    /// - Throws: ``ProbeOutcome`` always, with the observation.
    func run() async throws {
        throw ProbeOutcome(allowedRemoteLoading: await ResourceSet().allowsRemoteLoading)
    }
}

/// Tests for the option that allows the tools to read remote documents.
///
/// No test reaches the network: a transport that serves a document from memory stands for it.
@Suite("Remote loading option")
struct RemoteLoadingOptionsTests {
    /// A host name that cannot exist.
    static let host = "models.invalid"

    /// A remote location.
    static let remoteURI = "https://\(host)/base.ecore"

    /// A metamodel that the transport serves.
    static let document = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="base"
            nsURI="http://example.org/remote/base" nsPrefix="base"/>
        """

    @Test("parsing the option changes nothing until the command runs")
    func parsingHasNoSideEffect() throws {
        let options = try MetamodelFormatOptions.parse(["--\(RemoteLoadingOptions.optionName)"])
        #expect(options.resolution.remoteLoading.allowsRemoteLoading)
        #expect(RemoteLoading.handler == nil)
    }

    @Test("a command parsed with the option runs with remote loading in effect, one without does not",
        arguments: [true, false])
    func optionTakesEffectForTheRun(given: Bool) async throws {
        let transport = RecordingTransport(document: Self.document)
        let arguments = given ? ["--\(RemoteLoadingOptions.optionName)"] : []
        let command: any ParsableCommand = try RemoteProbeCommand.parseAsRoot(arguments)
        #expect(RemoteLoadingOptions.allowsRemoteLoading(in: command) == given)

        let read = await RemoteLoadingOptions.withRemoteLoading(for: command, through: transport.handler) {
            let resourceSet = ResourceSet()
            let allowed = await resourceSet.allowsRemoteLoading
            let loaded = (try? await resourceSet.loadEcoreResource(uri: Self.remoteURI)) != nil
            return (allowed, loaded)
        }
        #expect(read.0 == given)
        #expect(read.1 == given)
        #expect(await transport.requested == (given ? [Self.remoteURI] : []))
        #expect(RemoteLoading.handler == nil)
    }

    @Test("the command itself runs within the scope of the option", arguments: [true, false])
    func commandRunsWithinScope(given: Bool) async throws {
        var command: any ParsableCommand = try RemoteProbeCommand.parseAsRoot(
            given ? ["--\(RemoteLoadingOptions.optionName)"] : [])
        do {
            try await RemoteLoadingOptions.run(&command, through: RecordingTransport(document: Self.document).handler)
            Issue.record("the probe reports its outcome by throwing it")
        } catch let outcome as ProbeOutcome {
            #expect(outcome.allowedRemoteLoading == given)
        }
    }

    @Test("the option is found through the options that a command returns, and in no other way")
    func optionIsFoundThroughReturnedOptions() throws {
        let arguments = ["--\(RemoteLoadingOptions.optionName)"]
        #expect(RemoteLoadingOptions.allowsRemoteLoading(in: try RemoteProbeCommand.parseAsRoot(arguments)))
        #expect(!RemoteLoadingOptions.allowsRemoteLoading(in: try UndeclaredProbeCommand.parseAsRoot(arguments)))
    }

    @Test("a refused remote read names the document without the user information of its URI")
    func refusalRedactsUserInformation() {
        let error = RemoteLoadingError.disabled("https://reader:secret@\(Self.host)/base.ecore")
        #expect(!error.description.contains("reader"), "\(error.description)")
        #expect(!error.description.contains("secret"), "\(error.description)")
        #expect(error.description.contains(Self.remoteURI), "\(error.description)")
        #expect(error.localizedDescription == error.description)
    }

    @Test("a refused remote read tells the user of a tool about the option")
    func refusedReadNamesOption() {
        let error = RemoteLoadingOptions.commandLineError(for: URIHandlerError.remoteLoadingDisabled(Self.remoteURI))
        let description = error.localizedDescription
        #expect(description.contains(Self.remoteURI), "\(description)")
        #expect(description.contains("--\(RemoteLoadingOptions.optionName)"), "\(description)")
        let other = URIHandlerError.notFound(Self.remoteURI)
        #expect(RemoteLoadingOptions.commandLineError(for: other) as? URIHandlerError == other)
    }
}
