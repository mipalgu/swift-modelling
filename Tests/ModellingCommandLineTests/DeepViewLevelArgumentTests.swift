//
// DeepViewLevelArgumentTests.swift
// ModellingCommandLineTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import AQLMultiLevel
import ATL
import ECore
import EMFBase
import Foundation
import ModellingCommandLine
import MultiLevel
import Testing

/// Tests that the ATL helpers of deep views take a level as an integer of any integer type.
///
/// A level that a model holds may be of any Ecore integer type, such as an `ELong` or an
/// `EBigInteger`, and is taken as long as it is an integer within the range of `Int`.
@Suite("Deep view helpers with levels of any integer type")
struct DeepViewLevelArgumentTests {
    /// The level 1 as a value of each Ecore integer type.
    static let levelOne: [any EcoreValue] = [
        EInt(1), ELong(1), EShort(1), EByte(1), EcoreTypeConverter.fromString("1", as: EBigInteger.self)!,
    ]

    /// The level 0 as a value of each Ecore integer type.
    static let levelZero: [any EcoreValue] = [
        EInt(0), ELong(0), EShort(0), EByte(0), EcoreTypeConverter.fromString("0", as: EBigInteger.self)!,
    ]

    /// The type whose instances the tests list.
    static let productType = "Bookshop!ProductType"

    /// Values that are no level: an integer beyond the range of `Int` and real numbers.
    static let noLevels: [any EcoreValue] = [
        EcoreTypeConverter.fromString("18446744073709551616", as: EBigInteger.self)!, EDouble(1), EFloat(1),
        EcoreTypeConverter.fromString("1", as: EBigDecimal.self)!,
    ]

    /// Reads the deep views of the product catalogue and gives the helpers on them.
    ///
    /// - Parameter body: The checks, given the views and the helpers.
    /// - Throws: Any error reading the catalogue or of the checks.
    @MainActor
    static func withHelpers(_ body: (DeepModelViews, [ATLNativeHelper]) async throws -> Void) async throws {
        let url = try DeepViewSupportTests.write(DeepViewSupportTests.products, as: "shop.mdepth")
        defer { DeepViewSupportTests.remove(url) }
        let loaded = try await MultiLevelSupport.views(ofFileAt: url, level: 0, in: ResourceSet())
        let views = try #require(loaded)
        try await body(views, ATLDeepViewHelpers.helpers(for: [views]))
    }

    @Test("the type at a level takes the level as an integer of any integer type")
    @MainActor
    func typeAtLevelTakesAnyInteger() async throws {
        try await Self.withHelpers { views, helpers in
            let objects = await views.view.resource.getRootObjects()
            let manual = try #require(objects.first { views.clabject(of: $0)?.name == "manual" })
            for level in Self.levelOne {
                let book = try await DeepViewSupportTests.call(
                    AQLMultiLevelServiceName.typeAtLevel, in: helpers, on: manual, with: [level])
                #expect(views.clabject(of: book)?.name == "Book", "\(type(of: level))")
            }
            for level in Self.noLevels {
                await #expect(throws: (any Error).self, "\(type(of: level))") {
                    _ = try await DeepViewSupportTests.call(
                        AQLMultiLevelServiceName.typeAtLevel, in: helpers, on: manual, with: [level])
                }
            }
        }
    }

    @Test("the instances at a level take the level as an integer of any integer type")
    @MainActor
    func instancesAtLevelTakeAnyInteger() async throws {
        try await Self.withHelpers { views, helpers in
            for level in Self.levelZero {
                let bottom = try await DeepViewSupportTests.call(
                    AQLMultiLevelServiceName.instancesAtLevel, in: helpers, on: Self.productType, with: [level])
                let names = DeepViewSupportTests.clabjectNames(bottom, in: views)
                #expect(names == ["manual", "monthly"], "\(type(of: level))")
            }
            for level in Self.noLevels {
                await #expect(throws: (any Error).self, "\(type(of: level))") {
                    _ = try await DeepViewSupportTests.call(
                        AQLMultiLevelServiceName.instancesAtLevel, in: helpers, on: Self.productType, with: [level])
                }
            }
        }
    }
}
