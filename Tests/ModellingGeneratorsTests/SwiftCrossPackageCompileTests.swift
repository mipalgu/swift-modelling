//
// SwiftCrossPackageCompileTests.swift
// ModellingGeneratorsTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import Testing

@testable import ModellingGenerators

/// A model whose packages extend classes of each other, with a program that checks its generated metaclasses.
struct CrossPackageCompileCase: Sendable, CustomTestStringConvertible {
    /// The name of the case, which also names its package and build directories.
    let name: String

    /// The documents of the model, by file name.
    let documents: [String: String]

    /// The file name of the document that the generation starts from.
    let main: String

    /// The source of the program that checks the generated model and prints that the checks passed.
    let check: String

    var testDescription: String { name }

    /// The text that a check prints when all of its checks pass.
    static let passed = "checks passed"

    /// Every case.
    static let all: [CrossPackageCompileCase] = [
        CrossPackageCompileCase(
            name: "crosspackage", documents: CrossPackageModel.twoFiles, main: "shapes.ecore",
            check: """
                import ECore
                import Model

                @main
                struct Check {
                    static func main() {
                        let named = BasePackage.shared.eNamed
                        let shape = ShapesPackage.shared.eShape
                        let circle = ShapesPackage.shared.eCircle
                        precondition(shape.eSuperTypes.map(\\.id) == [named.id], "Shape does not extend Named")
                        precondition(shape.eSuperTypes.allSatisfy(\\.isAbstract), "the supertype is not abstract")
                        precondition(circle.conforms(to: named), "Circle does not conform to Named")
                        precondition(named.isSuperTypeOf(circle), "Named is not a supertype of Circle")
                        precondition(
                            circle.eAllStructuralFeatures.map(\\.name) == ["name", "tags"],
                            "Circle lacks inherited features")
                        guard let feature = circle.getStructuralFeature(name: "name") else {
                            preconditionFailure("the metaclass of Circle has no name feature")
                        }
                        let object = Circle()
                        object.eSet(feature, "round")
                        precondition(object.eGet(feature) as? String == "round", "name was not set reflectively")
                        let instance: any Named = object
                        precondition(instance.name == "round", "the object is not usable as Named")
                        precondition(object.eClass.conforms(to: named), "the metaclass of the object is not Named")
                        print("\(passed)")
                    }
                }

                """),
        CrossPackageCompileCase(
            name: "subpackage", documents: CrossPackageModel.nestedFile, main: "outer.ecore",
            check: """
                import ECore
                import Model

                @main
                struct Check {
                    static func main() {
                        let part = InnerPackage.shared.ePart
                        let box = OuterPackage.shared.eBox
                        precondition(box.conforms(to: part), "Box does not conform to Part")
                        precondition(box.eAllStructuralFeatures.map(\\.name) == ["weight"], "Box lacks weight")
                        let object = Box()
                        let instance: any Part = object
                        instance.weight = 3
                        precondition(object.eGet(box.eAllStructuralFeatures[0]) as? Int == 3, "weight was not read")
                        print("\(passed)")
                    }
                }

                """),
        CrossPackageCompileCase(
            name: "mutualpackages", documents: CrossPackageModel.mutualFiles, main: "alpha.ecore",
            check: """
                import ECore
                import Model

                @main
                struct Check {
                    static func main() {
                        precondition(AlphaPackage.shared.eLeaf.eSuperTypes.map(\\.name) == ["Middle"])
                        precondition(BetaPackage.shared.eMiddle.eSuperTypes.map(\\.name) == ["Root"])
                        precondition(Leaf().eClass.name == "Leaf")
                        print("\(passed)")
                    }
                }

                """),
    ]
}

/// Compiles and runs the Swift code generated for models whose classes extend classes of another package.
///
/// The tests follow ``SwiftCompileTests``: they run only when `swift` and a checkout of swift-ecore can be
/// found, and build below the same scratch directory.
@Suite("Compiling Swift with supertypes from other packages", .serialized)
struct SwiftCrossPackageCompileTests {
    /// Writes the package that holds the generated files of a case and its check.
    ///
    /// - Parameters:
    ///   - compileCase: The case.
    ///   - model: The model whose generated files the package holds.
    ///   - package: The directory to write the package to.
    ///   - ecore: The location of the swift-ecore package.
    /// - Throws: Any error writing the package.
    static func writePackage(
        _ compileCase: CrossPackageCompileCase, model: CrossPackageModel, to package: URL, ecore: URL
    ) throws {
        let manager = FileManager.default
        try? manager.removeItem(at: package)
        let sources = package.appendingPathComponent("Sources/\(SwiftCompileTests.moduleName)")
        for path in model.generatedPaths() {
            let target = sources.appendingPathComponent(path)
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try manager.copyItem(at: model.output.appendingPathComponent(path), to: target)
        }
        let check = package.appendingPathComponent("Sources/\(SwiftCompileTests.checkName)")
        try manager.createDirectory(at: check, withIntermediateDirectories: true)
        try compileCase.check.write(
            to: check.appendingPathComponent("\(SwiftCompileTests.checkName).swift"), atomically: true,
            encoding: .utf8)
        try SwiftCompileTests.manifest(name: compileCase.name, ecore: ecore, hasCheck: true).write(
            to: package.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
    }

    @Test(
        "Generated packages that extend classes of other packages compile and keep the inherited features",
        .enabled(if: SwiftCompileTests.swift != nil, "No swift found on the search path; skipping the compile test"),
        .enabled(if: SwiftCompileTests.environment != nil, "No swift-ecore checkout found; skipping the compile test"),
        arguments: CrossPackageCompileCase.all
    )
    @MainActor
    func compilesAndRuns(_ compileCase: CrossPackageCompileCase) async throws {
        let swift = try #require(SwiftCompileTests.swift)
        let environment = try #require(SwiftCompileTests.environment)
        let model = try CrossPackageModel(compileCase.documents, main: compileCase.main)
        defer { model.remove() }
        try await model.generate()

        let package = environment.scratch.appendingPathComponent("compile-\(compileCase.name)-package")
        let scratch = environment.scratch.appendingPathComponent("compile-\(compileCase.name)")
        try Self.writePackage(compileCase, model: model, to: package, ecore: environment.package)
        let build = try SwiftCompileTests.run(swift, ["build", "--scratch-path", scratch.path], in: package)
        #expect(build.status == 0, "swift build failed:\n\(build.output.suffix(4000))")
        guard build.status == 0 else { return }

        let check = try SwiftCompileTests.run(
            swift, ["run", "--scratch-path", scratch.path, SwiftCompileTests.checkName], in: package)
        #expect(check.status == 0, "the check of the generated model failed:\n\(check.output.suffix(4000))")
        #expect(check.output.contains(CrossPackageCompileCase.passed), "\(check.output.suffix(4000))")
    }
}
