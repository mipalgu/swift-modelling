//
// ParseErrorRedactionCommandTests.swift
// swift-ecore-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import Foundation
import ModellingCommandLine
import Testing

/// Tests that `swift-ecore` names no credentials of a URI when its command line cannot be parsed.
@Suite("swift-ecore - credentials in command line parse errors")
struct ParseErrorRedactionCommandTests {
    /// A URI with a name and a password in its authority.
    static let credentialURI = "https://user:secret@models.invalid/base.ecore"

    /// The URI without its user information.
    static let redactedURI = "https://models.invalid/base.ecore"

    /// The password of the URI.
    static let password = "secret"

    @Test(
        "a URI mapping that does not parse is reported without its credentials",
        arguments: [credentialURI, "\(credentialURI)="])
    @MainActor
    func mappingIsRedacted(mapping: String) async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let model = directory.appendingPathComponent("model.xmi").path

        let result = try await executeSwiftEcore(
            command: "validate", arguments: [model, "--\(URIMapOptions.optionName)", mapping])

        #expect(result.exitCode == ExitCode.validationFailure.rawValue, "\(result.stderr)")
        #expect(!result.stderr.contains(Self.password), "\(result.stderr)")
        #expect(!result.stdout.contains(Self.password), "\(result.stdout)")
        #expect(result.stderr.contains(Self.redactedURI), "\(result.stderr)")
        #expect(result.stderr.contains("--\(URIMapOptions.optionName)"), "\(result.stderr)")
    }

    @Test("a command line error without credentials is reported as the argument parser reports it")
    @MainActor
    func otherErrorsAreKept() async throws {
        let result = try await executeSwiftEcore(command: "validate", arguments: ["model.xmi", "--unknown-option"])

        #expect(result.exitCode == ExitCode.validationFailure.rawValue, "\(result.stderr)")
        #expect(result.stderr.hasPrefix("Error: Unknown option '--unknown-option'"), "\(result.stderr)")
    }
}
