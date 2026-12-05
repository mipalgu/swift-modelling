//
// BigNumberCommandTests.swift
// swift-ecore-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import ModellingCommandLine
import Subprocess
import Testing

#if canImport(System)
    import System
#else
    import SystemPackage
#endif

/// Tests that the commands of `swift-ecore` keep every digit of numbers of arbitrary precision.
///
/// A model holds integers beyond the range of `Int` in `EBigInteger` attributes and a decimal
/// number with more significant digits than a `Double` holds in an `EBigDecimal` attribute.
/// Showing, validating and converting the model to JSON and back must neither round nor
/// truncate any of them, and neither must AQL expressions that compute with them or compare
/// them, evaluated with the AQL tool that is built beside `swift-ecore`.
@Suite("swift-ecore - numbers of arbitrary precision", .serialized)
struct BigNumberCommandTests {
    /// The largest unsigned 64-bit integer, which is beyond the range of `Int`.
    static let balance = "18446744073709551615"

    /// Two to the power of 128, which is beyond the range of every fixed-width integer type.
    static let limit = "340282366920938463463374607431768211456"

    /// A limit within the range of `Int`.
    static let smallLimit = "7"

    /// A decimal number of 30 significant digits.
    static let rate = "1234567890.12345678901234567891"

    /// The numbers of the model, as they must appear in every output.
    static var numbers: [String] { [balance, limit, smallLimit, rate] }

    /// The metamodel, a class with attributes of the arbitrary precision Ecore types.
    static let ecore = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="ledger"
            nsURI="http://example.org/bignumbers/ledger" nsPrefix="ledger">
          <eClassifiers xsi:type="ecore:EClass" name="Account">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="name"
                eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="balance"
                eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EBigInteger"/>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="limits" upperBound="-1"
                eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EBigInteger"/>
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="rate"
                eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EBigDecimal"/>
          </eClassifiers>
        </ecore:EPackage>

        """

    /// The model, an account that holds the numbers.
    static let xmi = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ledger:Account xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:ledger="http://example.org/bignumbers/ledger" name="vault"
            balance="\(balance)" rate="\(rate)">
          <limits>\(limit)</limits>
          <limits>\(smallLimit)</limits>
        </ledger:Account>

        """

    /// Writes the metamodel and the model.
    ///
    /// - Returns: The directory that holds `ledger.ecore` and `accounts.xmi`.
    /// - Throws: Any error writing the files.
    static func writeDocuments() throws -> URL {
        let directory = try createTemporaryDirectory()
        try ecore.write(to: directory.appendingPathComponent("ledger.ecore"), atomically: true, encoding: .utf8)
        try xmi.write(to: directory.appendingPathComponent("accounts.xmi"), atomically: true, encoding: .utf8)
        return directory
    }

    /// The lines of a text that show the value of an attribute.
    ///
    /// - Parameters:
    ///   - name: The name of the attribute.
    ///   - text: The text, as a command shows a model.
    /// - Returns: The lines that start with the name and an equals sign, without leading space.
    static func shownValues(of name: String, in text: String) -> [String] {
        text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("\(name) = ") }
    }

    /// Checks that a text shows every number of the model as an attribute value.
    ///
    /// - Parameter text: The text, as a command shows the model.
    static func expectShownValues(in text: String) {
        #expect(shownValues(of: "balance", in: text) == ["balance = \(balance)"], "\(text)")
        #expect(shownValues(of: "limits", in: text) == ["limits = [\(limit), \(smallLimit)]"], "\(text)")
        #expect(shownValues(of: "rate", in: text) == ["rate = \(rate)"], "\(text)")
    }

    /// The name of the AQL tool, which is built beside `swift-ecore`.
    static var aqlToolName: String {
        #if os(Windows)
        "swift-aql.exe"
        #else
        "swift-aql"
        #endif
    }

    /// Evaluates an AQL expression on the account with the AQL tool.
    ///
    /// - Parameters:
    ///   - expression: The expression, whose `self` is the account.
    ///   - directory: The directory that holds the documents.
    /// - Returns: The result of the tool.
    /// - Throws: An error if the tool is not beside `swift-ecore` or cannot be run.
    @MainActor
    static func evaluate(_ expression: String, in directory: URL) async throws -> SubprocessResult {
        let tool = URL(fileURLWithPath: try swiftEcoreExecutablePath()).deletingLastPathComponent()
            .appendingPathComponent(aqlToolName).path
        try #require(FileManager.default.isExecutableFile(atPath: tool), "\(tool)")
        let arguments = [
            "evaluate", "-e", expression, "--model", directory.appendingPathComponent("accounts.xmi").path,
            "--\(MetamodelOptions.optionName)", directory.appendingPathComponent("ledger.ecore").path,
        ]
        let result = try await withProcessSlot {
            try await Subprocess.run(
                .path(FilePath(tool)), arguments: Arguments(arguments), environment: childEnvironment([:]),
                output: .string(limit: capturedOutputLimit), error: .string(limit: capturedOutputLimit))
        }
        return SubprocessResult(
            terminationStatus: result.terminationStatus,
            stdout: normalisedConsoleText(result.standardOutput ?? ""),
            stderr: normalisedConsoleText(result.standardError ?? ""))
    }

    @Test(
        "AQL computes with the numbers and compares them exactly",
        arguments: [
            ("self.balance + 1", "18446744073709551616"),
            ("self.limits->first() > self.balance", "true"),
        ])
    @MainActor
    func expressionsKeepEveryDigit(expression: String, value: String) async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }

        let result = try await Self.evaluate(expression, in: directory)

        #expect(result.succeeded, "\(result.stderr)")
        #expect(result.stdout == value + "\n", "\(result.stdout)\(result.stderr)")
    }

    @Test("querying and inspecting the model show every digit")
    @MainActor
    func showKeepsEveryDigit() async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        let model = directory.appendingPathComponent("accounts.xmi").path
        let metamodel = directory.appendingPathComponent("ledger.ecore").path

        let query = try await executeSwiftEcore(
            command: "query", arguments: [model, "-m", metamodel, "-q", "find Account"])
        #expect(query.succeeded, "\(query.stderr)")
        Self.expectShownValues(in: query.stdout)

        let inspect = try await executeSwiftEcore(
            command: "inspect", arguments: [model, "-m", metamodel, "--detail", "full"])
        #expect(inspect.succeeded, "\(inspect.stderr)")
        Self.expectShownValues(in: inspect.stdout)

        let report = try await executeSwiftEcore(
            command: "inspect", arguments: [model, "-m", metamodel, "--detail", "full", "--format", "json"])
        #expect(report.succeeded, "\(report.stderr)")
        for number in Self.numbers {
            #expect(report.stdout.contains("\"\(number)\""), "\(number): \(report.stdout)")
        }
    }

    @Test("validating the model against its metamodel accepts every number")
    @MainActor
    func validationAcceptsTheNumbers() async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }

        let result = try await executeSwiftEcore(
            command: "validate",
            arguments: [
                directory.appendingPathComponent("accounts.xmi").path, "-m",
                directory.appendingPathComponent("ledger.ecore").path,
            ])

        #expect(result.succeeded, "\(result.stdout)\(result.stderr)")
        #expect(!result.stderr.contains(ConversionWarningReport.warningPrefix), "\(result.stderr)")
        #expect(!result.stderr.contains(FileDiagnosticReport.errorPrefix), "\(result.stderr)")
    }

    @Test("converting the model from XMI to JSON and back keeps every digit")
    @MainActor
    func conversionKeepsEveryDigit() async throws {
        let directory = try Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        let metamodel = directory.appendingPathComponent("ledger.ecore").path
        let json = directory.appendingPathComponent("accounts.json")
        let back = directory.appendingPathComponent("back.xmi")

        let toJSON = try await executeSwiftEcore(
            command: "convert",
            arguments: [directory.appendingPathComponent("accounts.xmi").path, json.path, "-m", metamodel])
        #expect(toJSON.succeeded, "\(toJSON.stderr)")
        let jsonText = try String(contentsOf: json, encoding: .utf8)
        #expect(jsonText.contains("\"balance\" : \(Self.balance),"), "\(jsonText)")
        #expect(jsonText.contains("\"rate\" : \(Self.rate)\n"), "\(jsonText)")
        #expect(jsonText.contains("\(Self.limit),"), "\(jsonText)")

        let toXMI = try await executeSwiftEcore(command: "convert", arguments: [json.path, back.path, "-m", metamodel])
        #expect(toXMI.succeeded, "\(toXMI.stderr)")
        let xmiText = try String(contentsOf: back, encoding: .utf8)
        #expect(xmiText.contains("balance=\"\(Self.balance)\""), "\(xmiText)")
        #expect(xmiText.contains("rate=\"\(Self.rate)\""), "\(xmiText)")
        #expect(xmiText.contains("<limits>\(Self.limit)</limits>"), "\(xmiText)")
        #expect(xmiText.contains("<limits>\(Self.smallLimit)</limits>"), "\(xmiText)")

        let shown = try await executeSwiftEcore(
            command: "inspect", arguments: [back.path, "-m", metamodel, "--detail", "full"])
        #expect(shown.succeeded, "\(shown.stderr)")
        Self.expectShownValues(in: shown.stdout)
    }
}
