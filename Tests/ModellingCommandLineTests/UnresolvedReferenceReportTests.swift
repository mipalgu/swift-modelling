//
// UnresolvedReferenceReportTests.swift
// ModellingCommandLineTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import Testing

@testable import ModellingCommandLine

/// Tests of how the warnings about unresolved references to other documents are reported.
@Suite("Unresolved reference reports")
struct UnresolvedReferenceReportTests {
    /// A warning about two references to one document, with their details.
    static let grouped = SourceDiagnostic(
        severity: .warning, code: EcoreLoadDiagnostic.unresolvedReference,
        message: "2 references to 'missing.ecore' cannot be resolved, the first in 'eType' of 'p::A::b': "
            + "the document does not exist",
        document: "file:///models/p.ecore",
        related: [
            SourceDiagnostic(
                severity: .information, code: EcoreLoadDiagnostic.unresolvedReference,
                message: "The reference in 'eType' of 'p::A::b' to 'missing.ecore#//B' cannot be resolved"),
            SourceDiagnostic(
                severity: .information, code: EcoreLoadDiagnostic.unresolvedReference,
                message: "The reference in 'eType' of 'p::A::c' to 'missing.ecore#//C' cannot be resolved"),
        ])

    @Test("a warning about the references to one document is one line without the details")
    func detailsAreLeftOutByDefault() {
        #expect(FileDiagnosticReport.lines(for: [Self.grouped], file: "p.ecore") == [
            "warning: p.ecore: 2 references to 'missing.ecore' cannot be resolved, the first in 'eType' of "
                + "'p::A::b': the document does not exist",
        ])
    }

    @Test("verbose output lists each reference after the warning")
    func detailsAreShownWhenVerbose() {
        #expect(FileDiagnosticReport.lines(for: [Self.grouped], file: "p.ecore", verbose: true) == [
            "warning: p.ecore: 2 references to 'missing.ecore' cannot be resolved, the first in 'eType' of "
                + "'p::A::b': the document does not exist",
            "note: p.ecore: The reference in 'eType' of 'p::A::b' to 'missing.ecore#//B' cannot be resolved",
            "note: p.ecore: The reference in 'eType' of 'p::A::c' to 'missing.ecore#//C' cannot be resolved",
        ])
    }

    @Test("a remote document that was not read is reported with the option that allows reading it")
    func refusedRemoteReadAdvisesTheOption() {
        var refused = Self.grouped
        refused.code = EcoreLoadDiagnostic.remoteDocumentNotRead
        refused.message = "1 reference to 'https://models.invalid/base.ecore' cannot be resolved, the first in "
            + "'eSuperTypes' of 'p::A': remote loading is not allowed"
        let lines = FileDiagnosticReport.lines(for: [refused], file: "p.ecore")
        #expect(lines.count == 1)
        #expect(lines.first?.hasSuffix(
            ": remote loading is not allowed; give a file that defines it with --\(MetamodelOptions.optionName) "
                + "or map it to a file with --\(URIMapOptions.optionName) \(URIMapOptions.valueName); "
                + "give --\(RemoteLoadingOptions.optionName) only if it is to be read from the network") == true)
    }

    @Test("loading a metamodel file reports one line for each document that cannot be read")
    @MainActor
    func loadingReportsOneLinePerDocument() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("p.ecore").path
        try """
            <?xml version="1.0" encoding="UTF-8"?>
            <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="p" nsURI="http://example.org/report/p" nsPrefix="p">
              <eClassifiers xsi:type="ecore:EClass" name="A">
                <eStructuralFeatures xsi:type="ecore:EReference" name="b" eType="ecore:EClass missing.ecore#//B"/>
                <eStructuralFeatures xsi:type="ecore:EReference" name="c" eType="ecore:EClass missing.ecore#//C"/>
                <eStructuralFeatures xsi:type="ecore:EReference" name="d" eType="ecore:EClass https://models.invalid/d.ecore#//D"/>
              </eClassifiers>
            </ecore:EPackage>
            """.write(toFile: path, atomically: true, encoding: .utf8)
        for verbose in [false, true] {
            var output = ""
            _ = try await MetamodelRegistration.registerMetamodels(
                at: path, into: ResourceSet(), verbose: verbose, diagnosticOutput: { output += $0 })
            let lines = output.split(separator: "\n").filter { !$0.hasPrefix("  ") && !$0.hasPrefix("Registering") }
            let warnings = lines.filter { $0.hasPrefix("warning: ") }
            let notes = lines.filter { $0.hasPrefix("note: ") }
            #expect(warnings.count == 2, "\(output)")
            #expect(notes.count == (verbose ? 3 : 0), "\(output)")
            #expect(warnings.contains { $0.contains("2 references to ") && $0.hasSuffix("the document does not exist") })
            #expect(warnings.contains {
                $0.hasSuffix("give --\(RemoteLoadingOptions.optionName) only if it is to be read from the network")
            })
        }
    }
}
