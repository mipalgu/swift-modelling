//
// CredentialRedactionTests.swift
// ModellingCommandLineTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore
import EMFBase
import Foundation
import ModellingCommandLine
import Testing

/// An error whose description names a URI as it was given, with its credentials.
private struct CredentialBearingError: Error, CustomStringConvertible {
    /// The URI that the error names.
    let uri: String

    /// A sentence that names the URI.
    var description: String { "Cannot read \(uri)" }
}

/// A command whose messages the tests take as those that a tool prints for an error.
private struct MessageProbeCommand: ParsableCommand {}

/// Tests that the tools never print the credentials of a URI.
@Suite("Credentials in command line output")
struct CredentialRedactionTests {
    /// A URI with a name and a password in its authority.
    static let credentialURI = "https://user:secret@models.invalid/base.ecore"

    /// The URI without its user information.
    static let redactedURI = "https://models.invalid/base.ecore"

    /// A file URI of another host with a name and a password in its authority.
    static let credentialFileURI = "file://user:secret@models.invalid/share/base.ecore"

    @Test("the lines of a diagnostic name its document, message and details without credentials")
    func diagnosticLinesAreRedacted() {
        let detail = SourceDiagnostic(
            severity: .information, code: "test.detail", message: "refers to \(Self.credentialURI)#//Named")
        let diagnostic = SourceDiagnostic(
            severity: .warning, code: "test.warning", message: "Cannot resolve \(Self.credentialFileURI)",
            document: Self.credentialURI, related: [detail])

        let lines = FileDiagnosticReport.lines(for: [diagnostic], file: nil, verbose: true)

        #expect(lines.count == 2)
        for line in lines { #expect(!line.contains("secret"), "\(line)") }
        #expect(lines.first?.hasPrefix(ConversionWarningReport.warningPrefix + Self.redactedURI + ": ") == true, "\(lines)")
        #expect(lines.last?.contains(Self.redactedURI + "#//Named") == true, "\(lines)")
    }

    @Test("the error that stops a command names its URIs without credentials and keeps its exit code")
    func commandErrorsAreRedacted() {
        let errors: [any Error] = [
            CredentialBearingError(uri: Self.credentialURI), CredentialBearingError(uri: Self.credentialFileURI),
            ValidationError("Cannot read \(Self.credentialURI)"),
        ]
        for error in errors {
            let reported = RemoteLoadingOptions.commandLineError(for: error)
            let message = MessageProbeCommand.fullMessage(for: reported)
            #expect(!message.contains("secret"), "\(message)")
            #expect(message.contains("models.invalid"), "\(message)")
            #expect(MessageProbeCommand.exitCode(for: reported) == MessageProbeCommand.exitCode(for: error))
        }
    }

    @Test("an error without credentials and an exit code are reported as they are")
    func otherErrorsAreKept() {
        let plain = CredentialBearingError(uri: Self.redactedURI)
        #expect(RemoteLoadingOptions.commandLineError(for: plain) is CredentialBearingError)
        #expect(RemoteLoadingOptions.commandLineError(for: ExitCode(3)) as? ExitCode == ExitCode(3))
    }
}
