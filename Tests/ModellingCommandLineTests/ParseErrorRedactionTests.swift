//
// ParseErrorRedactionTests.swift
// ModellingCommandLineTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import EMFBase
import Foundation
import Testing

@testable import ModellingCommandLine

/// A command that takes URI mappings and metamodel files, as the commands of the tools do.
private struct MappingProbeCommand: ParsableCommand {
    /// The mappings of URIs to files.
    @OptionGroup var uriMap: URIMapOptions

    /// The metamodel files.
    @Option(name: .customLong(MetamodelOptions.optionName)) var metamodels: [String] = []
}

/// Tests that a tool whose command line cannot be parsed names no credentials of a URI.
@Suite("Credentials in command line parse errors")
struct ParseErrorRedactionTests {
    /// A URI with a name and a password in its authority.
    static let credentialURI = "https://user:secret@models.invalid/base.ecore"

    /// The URI without its user information.
    static let redactedURI = "https://models.invalid/base.ecore"

    /// The name and the password of the URI.
    static let credentials = ["user", "secret"]

    /// The error of parsing a command line.
    ///
    /// - Parameter arguments: The command line, which must not parse.
    /// - Returns: The error that parsing throws.
    static func parseError(of arguments: [String]) -> (any Error)? {
        do {
            _ = try MappingProbeCommand.parseAsRoot(arguments)
            return nil
        } catch {
            return error
        }
    }

    @Test(
        "a command line that does not parse is reported without the credentials of its URIs",
        arguments: [
            ["--\(URIMapOptions.optionName)", credentialURI],
            ["--\(URIMapOptions.optionName)", "\(credentialURI)="],
            ["--\(MetamodelOptions.optionName)", "a.ecore", "--\(URIMapOptions.optionName)", "=\(credentialURI)"],
        ])
    func credentialsAreRedacted(arguments: [String]) throws {
        let error = try #require(Self.parseError(of: arguments))
        let original = MappingProbeCommand.fullMessage(for: error)
        try #require(original.contains(Self.credentials[1]), "\(original)")

        let report = try #require(RemoteLoadingOptions.redactedParseMessage(for: error, of: MappingProbeCommand.self))

        for credential in Self.credentials { #expect(!report.contains("\(credential)@"), "\(report)") }
        #expect(!report.contains(Self.credentials[1]), "\(report)")
        #expect(report == DocumentLocation.redactingUserInformation(in: original))
    }

    @Test("a mapping that does not parse is reported with its URI, its option and the usage")
    func reportKeepsTheRestOfTheMessage() throws {
        let error = try #require(Self.parseError(of: ["--\(URIMapOptions.optionName)", Self.credentialURI]))

        let report = try #require(RemoteLoadingOptions.redactedParseMessage(for: error, of: MappingProbeCommand.self))

        #expect(report.contains(Self.redactedURI), "\(report)")
        #expect(report.contains("--\(URIMapOptions.optionName)"), "\(report)")
        #expect(report.contains("Usage:"), "\(report)")
        #expect(MappingProbeCommand.exitCode(for: error) == .validationFailure)
    }

    @Test(
        "a command line error without credentials is left to the argument parser",
        arguments: [["--unknown-option"], ["--\(URIMapOptions.optionName)", Self.redactedURI]])
    func otherMessagesAreKept(arguments: [String]) throws {
        let error = try #require(Self.parseError(of: arguments))

        #expect(RemoteLoadingOptions.redactedParseMessage(for: error, of: MappingProbeCommand.self) == nil)
    }

    @Test("a request for help is left to the argument parser")
    func helpIsKept() {
        let request = CleanExit.helpRequest(MappingProbeCommand.self)

        #expect(RemoteLoadingOptions.redactedParseMessage(for: request, of: MappingProbeCommand.self) == nil)
    }
}
