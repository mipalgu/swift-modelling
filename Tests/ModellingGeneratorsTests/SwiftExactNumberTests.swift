//
// SwiftExactNumberTests.swift
// ModellingGeneratorsTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import Testing

@testable import ModellingGenerators

/// A model whose attributes have the arbitrary precision types of Ecore, with a program that sets them reflectively.
///
/// Readers give an attribute of such a type the type that represents its value faithfully, such as an `Int`
/// or a `Double`, rather than the type of the attribute; the generated reflective setter must accept every
/// one of these representations.
enum ExactNumberModel {
    /// The file name of the document of the model.
    static let main = "exact.ecore"

    /// The path of the generated file of the class that holds the attributes, relative to the output folder.
    static let classPath = "exact/Amounts.swift"

    /// A metamodel with one class whose attributes are arbitrary precision integers and decimal numbers.
    ///
    /// `Amounts` has single-valued attributes with and without a default, many-valued attributes, an attribute
    /// of the data type `Amount`, whose instances are decimal numbers, and a string attribute for comparison.
    static let documents: [String: String] = [
        main: CrossPackageModel.document(name: "exact", body: """
              <eClassifiers xsi:type="ecore:EDataType" name="Amount" instanceClassName="java.math.BigDecimal"/>
              <eClassifiers xsi:type="ecore:EClass" name="Amounts">
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="whole"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EBigInteger"/>
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="limit"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EBigInteger"
                    defaultValueLiteral="10"/>
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="wholes" upperBound="-1"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EBigInteger"/>
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="price"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EBigDecimal"/>
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="rate"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EBigDecimal"
                    defaultValueLiteral="1.5"/>
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="prices" upperBound="-1"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EBigDecimal"/>
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="total" eType="#//Amount"/>
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="label"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
              </eClassifiers>
            """)
    ]

    /// The conversion of a value to an arbitrary precision integer in the generated code.
    static let integerConversion = "EcoreNumber.bigInteger($0)"

    /// The conversion of a value to a decimal number in the generated code, which accepts a `Double` as well.
    static let decimalConversion =
        "EcoreNumber.bigDecimal($0) ?? ($0 as? Double).flatMap { EcoreNumber.bigDecimal(parsing: $0.description) }"

    /// The reflective assignment that the generated setter writes for each attribute of `Amounts`, by name.
    static let assignments: [(name: String, statement: String)] = [
        ("whole", "self.whole = value.flatMap { \(integerConversion) }"),
        ("limit", "self.limit = value.flatMap { \(integerConversion) }"),
        ("wholes", "self.wholes = (value as? EcoreValueArray)?.values.compactMap { \(integerConversion) } ?? []"),
        ("price", "self.price = value.flatMap { \(decimalConversion) }"),
        ("rate", "self.rate = value.flatMap { \(decimalConversion) }"),
        ("prices", "self.prices = (value as? EcoreValueArray)?.values.compactMap { \(decimalConversion) } ?? []"),
        ("total", "self.total = value.flatMap { \(decimalConversion) }"),
        ("label", "self.label = value as? String"),
    ]

    /// The program that sets every arbitrary precision attribute reflectively with each representation that a
    /// reader gives its values, and checks that the generated properties hold them exactly.
    static let check = """
        import ECore
        import EMFBase
        import Foundation
        import Model

        @main
        struct Check {
            static func feature(_ name: String) -> any EStructuralFeature {
                guard let feature = ExactPackage.shared.eAmounts.getStructuralFeature(name: name) else {
                    preconditionFailure("the metaclass of Amounts has no feature \\(name)")
                }
                return feature
            }

            static func integer(_ text: String) -> EBigInteger {
                guard let integer = EcoreNumber.bigInteger(parsing: text) else { preconditionFailure(text) }
                return integer
            }

            static func decimal(_ text: String) -> EBigDecimal {
                guard let decimal = EcoreNumber.bigDecimal(parsing: text) else { preconditionFailure(text) }
                return decimal
            }

            static func main() {
                let object = Amounts()
                let huge = integer("123456789012345678901234567890")
                let precise = decimal("0.1000000000000000000000000001")

                object.eSet(feature("whole"), 42)
                precondition(object.whole == integer("42"), "an Int did not arrive in whole")
                object.eSet(feature("whole"), huge)
                precondition(object.whole == huge, "an EBigInteger did not arrive in whole")
                object.eSet(feature("limit"), 7)
                precondition(object.limit == integer("7"), "an Int did not arrive in limit")
                object.eSet(feature("wholes"), EcoreValueArray([3, huge]))
                precondition(object.wholes == [integer("3"), huge], "the integers did not arrive in wholes")

                object.eSet(feature("price"), 1.5)
                precondition(object.price == decimal("1.5"), "a Double did not arrive in price")
                object.eSet(feature("price"), 3)
                precondition(object.price == decimal("3"), "an Int did not arrive in price")
                object.eSet(feature("price"), precise)
                precondition(object.price == precise, "a Decimal did not arrive in price")
                object.eSet(feature("rate"), 0.25)
                precondition(object.rate == decimal("0.25"), "a Double did not arrive in rate")
                object.eSet(feature("prices"), EcoreValueArray([2, 0.1, precise]))
                precondition(
                    object.prices == [decimal("2"), decimal("0.1"), precise], "the numbers did not arrive in prices")
                object.eSet(feature("total"), 2.5)
                precondition(object.total == decimal("2.5"), "a Double did not arrive in total")

                object.eSet(feature("price"), "1.5")
                precondition(object.price == nil, "a string became a decimal number")
                object.eUnset(feature("whole"))
                precondition(object.whole == nil, "whole was not unset")
                print("\(CrossPackageCompileCase.passed)")
            }
        }

        """
}

/// Tests that generated classes accept every representation that readers give arbitrary precision values.
@Suite("Swift arbitrary precision attributes", .serialized)
struct SwiftExactNumberTests {
    @Test("The reflective setter converts arbitrary precision values exactly rather than casting them")
    @MainActor
    func reflectiveAssignments() async throws {
        let model = try CrossPackageModel(ExactNumberModel.documents, main: ExactNumberModel.main)
        defer { model.remove() }
        try await model.generate()

        let text = try model.text(ExactNumberModel.classPath)
        for (name, statement) in ExactNumberModel.assignments {
            #expect(text.contains("        case \"\(name)\": \(statement)\n"), "\(name):\n\(text)")
        }
        #expect(!text.contains("as? EBigInteger"), "\(text)")
        #expect(!text.contains("as? Decimal"), "\(text)")
    }

    @Test(
        "Generated classes keep small and large arbitrary precision values that are set reflectively",
        .enabled(if: SwiftCompileTests.swift != nil, "No swift found on the search path; skipping the compile test"),
        .enabled(if: SwiftCompileTests.environment != nil, "No swift-ecore checkout found; skipping the compile test")
    )
    @MainActor
    func compilesAndRuns() async throws {
        let compileCase = CrossPackageCompileCase(
            name: "exactnumbers", documents: ExactNumberModel.documents, main: ExactNumberModel.main,
            check: ExactNumberModel.check)
        let swift = try #require(SwiftCompileTests.swift)
        let environment = try #require(SwiftCompileTests.environment)
        let model = try CrossPackageModel(compileCase.documents, main: compileCase.main)
        defer { model.remove() }
        try await model.generate()

        let package = environment.scratch.appendingPathComponent("compile-\(compileCase.name)-package")
        let scratch = environment.scratch.appendingPathComponent("compile-\(compileCase.name)")
        try SwiftCrossPackageCompileTests.writePackage(
            compileCase, model: model, to: package, ecore: environment.package)
        let build = try SwiftCompileTests.run(swift, ["build", "--scratch-path", scratch.path], in: package)
        #expect(build.status == 0, "swift build failed:\n\(build.output.suffix(4000))")
        guard build.status == 0 else { return }

        let check = try SwiftCompileTests.run(
            swift, ["run", "--scratch-path", scratch.path, SwiftCompileTests.checkName], in: package)
        #expect(check.status == 0, "the check of the generated model failed:\n\(check.output.suffix(4000))")
        #expect(check.output.contains(CrossPackageCompileCase.passed), "\(check.output.suffix(4000))")
    }
}
