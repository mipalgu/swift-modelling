//
//  FootprintNumberLiteralTests.swift
//  ModelTypingTests
//
//  Copyright (c) 2026 Rene Hexel. All rights reserved.
//

import AQL
import EMFBase
import Testing

@testable import ModelTyping

/// Tests of the static types of number literals in footprints.
@Suite("Footprint number literals")
struct FootprintNumberLiteralTests {
    /// The static type of values of a canonical data type.
    ///
    /// - Parameter type: The canonical data type.
    /// - Returns: The static type of its values.
    static func data(_ type: CanonicalDataType) -> StaticType { .dataValue(type.rawValue) }

    @Test("an integer and a floating point literal keep their types")
    func fixedWidthLiterals() {
        #expect(AQLTypeWalker.literalType(42) == Self.data(.integer32))
        #expect(AQLTypeWalker.literalType(2.5) == Self.data(.real64))
    }

    @Test("an integer beyond the range of Int is an integer of arbitrary size")
    func bigIntegerLiteral() throws {
        let big = try #require(EcoreNumber.bigInteger(parsing: "340282366920938463463374607431768211456"))

        #expect(AQLTypeWalker.literalType(big) == Self.data(.bigInteger))
    }

    @Test("a decimal number that a Double does not hold is a decimal number of arbitrary precision")
    func bigDecimalLiteral() throws {
        let decimal = try #require(EcoreNumber.bigDecimal(parsing: "1234567890.12345678901234567891"))

        #expect(AQLTypeWalker.literalType(decimal) == Self.data(.decimal))
    }

    @Test("a parsed integer literal is a 32-bit integer and a parsed real literal a 64-bit real")
    func parsedLiterals() throws {
        for (source, type) in [("42", CanonicalDataType.integer32), ("2.5", .real64)] {
            let literal = try #require(AQLParser().parse(source).expression as? AQLLiteralExpression)
            #expect(AQLTypeWalker.literalType(literal.value) == Self.data(type), "\(source)")
        }
    }
}
