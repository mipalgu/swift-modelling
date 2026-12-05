//
// RemoteRefusalAdviceTests.swift
// ModellingCommandLineTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import Testing

@testable import ModellingCommandLine

/// Tests of the advice that follows the report of a remote document that was not read.
///
/// The URI of such a document may be the namespace URI of a metamodel rather than the location
/// of a document, so the advice names the options that supply the metamodel from a file before
/// the option that reads the document from the network.
@Suite("Advice for a remote document that was not read")
struct RemoteRefusalAdviceTests {
    /// The namespace URI of a metamodel that a model refers to.
    static let namespaceURI = "http://example.org/refusal/library"

    /// The advice, as a user reads it, naming the options in the order in which they are tried.
    static let advice = "give a file that defines it with --\(MetamodelOptions.optionName) or map it to a file with "
        + "--\(URIMapOptions.optionName) \(URIMapOptions.uriPlaceholder)=\(URIMapOptions.pathPlaceholder); "
        + "give --\(RemoteLoadingOptions.optionName) only if it is to be read from the network"

    /// A warning that the references to a remote document cannot be resolved because it was not read.
    static let refused = SourceDiagnostic(
        severity: .warning, code: EcoreLoadDiagnostic.remoteDocumentNotRead,
        message: "2 references to '\(namespaceURI)' cannot be resolved, the first in 'eType' of 'p::A::b': "
            + "remote loading is not allowed",
        document: "file:///models/p.ecore",
        related: [
            SourceDiagnostic(
                severity: .information, code: EcoreLoadDiagnostic.remoteDocumentNotRead,
                message: "The reference in 'eType' of 'p::A::b' to '\(namespaceURI)#//B' cannot be resolved"),
            SourceDiagnostic(
                severity: .information, code: EcoreLoadDiagnostic.remoteDocumentNotRead,
                message: "The reference in 'eType' of 'p::A::c' to '\(namespaceURI)#//C' cannot be resolved"),
        ])

    /// The positions of the option names in a text, in the order in which the advice names them.
    ///
    /// - Parameter text: The text.
    /// - Returns: The start of `--metamodel`, of `--uri-map`, and of `--allow-remote`, each
    ///   `nil` if the text does not name the option.
    static func optionPositions(in text: String) -> [String.Index?] {
        [MetamodelOptions.optionName, URIMapOptions.optionName, RemoteLoadingOptions.optionName].map {
            text.range(of: "--\($0)")?.lowerBound
        }
    }

    @Test("the warning about a remote document that was not read is one line that ends with the advice")
    func warningEndsWithTheAdvice() {
        let lines = FileDiagnosticReport.lines(for: [Self.refused], file: "p.ecore")

        #expect(lines == [
            "warning: p.ecore: 2 references to '\(Self.namespaceURI)' cannot be resolved, the first in 'eType' of "
                + "'p::A::b': remote loading is not allowed; \(Self.advice)",
        ])
    }

    @Test("the advice names the metamodel option, then the URI mapping, then remote loading")
    func adviceNamesTheOptionsInOrder() throws {
        let line = try #require(FileDiagnosticReport.lines(for: [Self.refused], file: "p.ecore").first)
        let positions = Self.optionPositions(in: line).compactMap { $0 }

        #expect(positions.count == 3, "\(line)")
        #expect(positions == positions.sorted(), "\(line)")
        #expect(line.contains("--\(URIMapOptions.optionName) \(URIMapOptions.valueName)"), "\(line)")
        #expect(!line.contains("--\(RemoteLoadingOptions.optionName) to read it"), "\(line)")
    }

    @Test("verbose output keeps the advice on the warning and leaves it out of the notes")
    func notesHaveNoAdvice() {
        let lines = FileDiagnosticReport.lines(for: [Self.refused], file: "p.ecore", verbose: true)
        let warnings = lines.filter { $0.hasPrefix(ConversionWarningReport.warningPrefix) }
        let notes = lines.filter { $0.hasPrefix(FileDiagnosticReport.notePrefix) }

        #expect(warnings.count == 1, "\(lines)")
        #expect(warnings.allSatisfy { $0.hasSuffix(Self.advice) }, "\(lines)")
        #expect(notes.count == 2, "\(lines)")
        #expect(notes.allSatisfy { !$0.contains("--\(RemoteLoadingOptions.optionName)") }, "\(lines)")
    }

    @Test("a warning about a document that does not exist has no advice")
    func otherWarningsHaveNoAdvice() {
        var missing = Self.refused
        missing.code = EcoreLoadDiagnostic.unresolvedReference
        missing.message = "1 reference to 'missing.ecore' cannot be resolved, the first in 'eType' of 'p::A::b': "
            + "the document does not exist"

        let lines = FileDiagnosticReport.lines(for: [missing], file: "p.ecore")

        #expect(lines.count == 1)
        #expect(lines.allSatisfy { !$0.contains("--\(MetamodelOptions.optionName)") }, "\(lines)")
    }

    @Test("the error of a command that did not read a remote document gives the same advice")
    func errorGivesTheAdvice() {
        let error = RemoteLoadingError.disabled(Self.namespaceURI)

        #expect(error.description == "Remote loading is disabled: \(Self.namespaceURI) is not read; \(Self.advice)")
        #expect(error.localizedDescription == error.description)
    }
}
