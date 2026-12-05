//
// BigParameterArgumentsTests.swift
// swift-henshin-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import Henshin
import ModellingCommandLine
import Testing

@testable import swift_henshin

/// Tests that `--param` values of the arbitrary precision Ecore types keep every digit.
///
/// An integer within the range of `Int` is read as that `Int`, and a decimal number as the
/// `Double` whose shortest decimal form denotes it; any other number is read as an
/// `EBigInteger` or an `EBigDecimal` with every digit.
@Suite("Parameter arguments of arbitrary precision")
struct BigParameterArgumentsTests {
    /// Integers beyond the range of `Int`.
    static let bigIntegers = ["18446744073709551615", "340282366920938463463374607431768211456", "-9223372036854775809"]

    /// A decimal number with more significant digits than a `Double` holds.
    static let longDecimal = "1234567890.12345678901234567891"

    @Test("an EBigInteger value within the range of Int is an Int", arguments: ["0", "42", "-7", "9223372036854775807"])
    func smallBigInteger(text: String) throws {
        let value = try ParameterArguments.value(text, of: .eBigInteger)

        #expect(value as? Int == Int(text))
    }

    @Test("an EBigInteger value beyond the range of Int keeps every digit", arguments: Self.bigIntegers)
    func bigInteger(text: String) throws {
        let value = try ParameterArguments.value(text, of: .eBigInteger)

        #expect(EcoreNumber.kind(of: value) == .integer)
        #expect(EcoreNumber.bigInteger(value)?.description == text)
    }

    @Test("an EBigInteger value that is no integer is refused", arguments: ["1.5", "many", ""])
    func notAnInteger(text: String) {
        #expect(throws: ParameterTypeMismatch.self) { try ParameterArguments.value(text, of: .eBigInteger) }
    }

    @Test("an EBigDecimal value that a Double holds is a Double", arguments: ["0.5", "2", "-1.25", "1e3", "0.1"])
    func shortDecimal(text: String) throws {
        let value = try ParameterArguments.value(text, of: .eBigDecimal)

        #expect(value as? Double == Double(text))
    }

    @Test("an EBigDecimal value that a Double does not hold keeps every digit")
    func longDecimalValue() throws {
        let value = try ParameterArguments.value(Self.longDecimal, of: .eBigDecimal)

        #expect(EcoreNumber.kind(of: value) == .real)
        #expect(EcoreNumber.bigDecimal(value)?.description == Self.longDecimal)
    }

    @Test("an EBigDecimal value that is no number is refused", arguments: ["many", "1.2.3", ""])
    func notADecimal(text: String) {
        #expect(throws: ParameterTypeMismatch.self) { try ParameterArguments.value(text, of: .eBigDecimal) }
    }

    @Test("an untyped integer beyond the range of Int keeps every digit", arguments: Self.bigIntegers)
    func untypedBigInteger(text: String) {
        let value = ParameterArguments.inferred(text)

        #expect(EcoreNumber.kind(of: value) == .integer)
        #expect(EcoreNumber.bigInteger(value)?.description == text)
    }

    @Test("a parameter declared as EBigInteger takes a value beyond the range of Int")
    func optionTakesBigInteger() throws {
        let parameter = UnitParameter(name: "amount", kind: .in, typeName: EcoreDataType.eBigInteger.rawValue)
        let family = ParameterArguments.family(for: [parameter], classNames: [])

        let values = try family.values(from: ["amount=\(Self.bigIntegers[1])"])

        guard case .value(let amount) = values["amount"] else {
            Issue.record("Unexpected arguments: \(values)")
            return
        }
        #expect(EcoreNumber.bigInteger(amount)?.description == Self.bigIntegers[1])
    }
}
