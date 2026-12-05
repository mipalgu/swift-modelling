//
// SwiftCrossPackageSupertypeTests.swift
// ModellingGeneratorsTests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import Testing

@testable import ModellingGenerators

/// Ecore models whose classes extend classes of another package, generated with the Swift template set.
///
/// Each model is written into a fresh directory, imported into a generator model and generated into the
/// `swift` folder beside the `model` folder.
struct CrossPackageModel {
    /// The documents of the model, by file name.
    let documents: [String: String]

    /// The file name of the document that the generation starts from.
    let main: String

    /// The directory that holds the `model` folder with the documents and the generated `swift` folder.
    let root: URL

    /// The folder that the Swift code is generated into.
    var output: URL { root.appendingPathComponent(Self.language) }

    /// The language of the template set that the model is generated with.
    static let language = "swift"

    /// The text that starts the namespace URI of every package of the models, before the name of the package.
    static let namespacePrefix = "http://example.org/crosspackage/"

    /// The text of a metamodel document with one root package.
    ///
    /// - Parameters:
    ///   - name: The name of the root package, which is also its namespace prefix.
    ///   - body: The classifiers and subpackages of the package.
    /// - Returns: The document text.
    static func document(name: String, body: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore"
            name="\(name)" nsURI="\(namespacePrefix)\(name)" nsPrefix="\(name)">
        \(body)
        </ecore:EPackage>
        """
    }

    /// A metamodel over two documents: `Shape` of `shapes.ecore` extends the abstract `Named` of `base.ecore`.
    ///
    /// `Named` declares the attribute `name`, which `Shape` and its subclass `Circle` inherit, and `Shape`
    /// contains the `Tag` objects of `base.ecore`.
    static let twoFiles: [String: String] = [
        "base.ecore": CrossPackageModel.document(name: "base", body: """
              <eClassifiers xsi:type="ecore:EClass" name="Named" abstract="true">
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="name"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
              </eClassifiers>
              <eClassifiers xsi:type="ecore:EClass" name="Tag" eSuperTypes="#//Named"/>
            """),
        "shapes.ecore": CrossPackageModel.document(name: "shapes", body: """
              <eClassifiers xsi:type="ecore:EClass" name="Shape" abstract="true">
                <eSuperTypes href="base.ecore#//Named"/>
                <eStructuralFeatures xsi:type="ecore:EReference" name="tags" upperBound="-1"
                    eType="ecore:EClass base.ecore#//Tag" containment="true"/>
              </eClassifiers>
              <eClassifiers xsi:type="ecore:EClass" name="Circle" eSuperTypes="#//Shape"/>
            """),
    ]

    /// A metamodel over two documents whose packages extend classes of each other.
    ///
    /// `Leaf` of `alpha.ecore` extends `Middle` of `beta.ecore`, which extends `Root` of `alpha.ecore`.
    static let mutualFiles: [String: String] = [
        "alpha.ecore": CrossPackageModel.document(name: "alpha", body: """
              <eClassifiers xsi:type="ecore:EClass" name="Root" abstract="true">
                <eStructuralFeatures xsi:type="ecore:EAttribute" name="label"
                    eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
              </eClassifiers>
              <eClassifiers xsi:type="ecore:EClass" name="Leaf">
                <eSuperTypes href="beta.ecore#//Middle"/>
              </eClassifiers>
            """),
        "beta.ecore": CrossPackageModel.document(name: "beta", body: """
              <eClassifiers xsi:type="ecore:EClass" name="Middle" abstract="true">
                <eSuperTypes href="alpha.ecore#//Root"/>
              </eClassifiers>
            """),
    ]

    /// A metamodel over three documents whose packages extend classes of each other in a ring.
    ///
    /// `Top` of `north.ecore` extends `Fork` of `east.ecore`, which extends `Hub` of `south.ecore`, which
    /// extends `Base` of `north.ecore`. `Spur` of `south.ecore` extends `Sink` of `west.ecore`, which is outside
    /// the ring.
    static let ringFiles: [String: String] = [
        "north.ecore": CrossPackageModel.document(name: "north", body: """
              <eClassifiers xsi:type="ecore:EClass" name="Base" abstract="true"/>
              <eClassifiers xsi:type="ecore:EClass" name="Top">
                <eSuperTypes href="east.ecore#//Fork"/>
              </eClassifiers>
            """),
        "east.ecore": CrossPackageModel.document(name: "east", body: """
              <eClassifiers xsi:type="ecore:EClass" name="Fork" abstract="true">
                <eSuperTypes href="south.ecore#//Hub"/>
              </eClassifiers>
            """),
        "south.ecore": CrossPackageModel.document(name: "south", body: """
              <eClassifiers xsi:type="ecore:EClass" name="Hub" abstract="true">
                <eSuperTypes href="north.ecore#//Base"/>
              </eClassifiers>
              <eClassifiers xsi:type="ecore:EClass" name="Spur">
                <eSuperTypes href="west.ecore#//Sink"/>
              </eClassifiers>
            """),
        "west.ecore": CrossPackageModel.document(name: "west", body: """
              <eClassifiers xsi:type="ecore:EClass" name="Sink" abstract="true"/>
            """),
    ]

    /// A metamodel in one document whose root package has a class that extends a class of its subpackage.
    static let nestedFile: [String: String] = [
        "outer.ecore": CrossPackageModel.document(name: "outer", body: """
              <eClassifiers xsi:type="ecore:EClass" name="Box" eSuperTypes="#//inner/Part"/>
              <eSubpackages name="inner" nsURI="\(CrossPackageModel.namespacePrefix)inner" nsPrefix="inner">
                <eClassifiers xsi:type="ecore:EClass" name="Part">
                  <eStructuralFeatures xsi:type="ecore:EAttribute" name="weight"
                      eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EInt"/>
                </eClassifiers>
              </eSubpackages>
            """),
    ]

    /// Writes the documents of a model into a fresh directory.
    ///
    /// - Parameters:
    ///   - documents: The documents of the model, by file name.
    ///   - main: The file name of the document that the generation starts from.
    /// - Throws: Any error writing the documents.
    init(_ documents: [String: String], main: String) throws {
        self.documents = documents
        self.main = main
        let mainURL = try writeEcore(try #require(documents[main]), path: "model/\(main)")
        let model = mainURL.deletingLastPathComponent()
        for (name, text) in documents where name != main {
            try text.write(to: model.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        root = model.deletingLastPathComponent()
    }

    /// Imports the model into a generator model and generates its Swift code.
    ///
    /// - Parameter options: The import options.
    /// - Throws: Any error of the import or the generation.
    @MainActor
    func generate(options: GenModelImportOptions = GenModelImportOptions(atlOptions: .legacy)) async throws {
        let mainURL = root.appendingPathComponent("model").appendingPathComponent(main)
        let result = try await GenerationPipeline.ecoreToGenModel(ecoreURLs: [mainURL], options: options)
        _ = try await GenerationPipeline.generate(
            genModelURL: result.url, language: Self.language, outputDirectory: output,
            options: GenerationOptions(mtlOptions: .legacy))
    }

    /// Reads a generated file.
    ///
    /// - Parameter path: The path of the file, relative to the output folder.
    /// - Returns: The text of the file.
    /// - Throws: An error if the file cannot be read.
    func text(_ path: String) throws -> String {
        try String(contentsOf: output.appendingPathComponent(path), encoding: .utf8)
    }

    /// The paths of the generated Swift files, relative to the output folder and sorted.
    func generatedPaths() -> [String] {
        let base = output.standardizedFileURL.path
        guard let enumerator = FileManager.default.enumerator(at: output, includingPropertiesForKeys: nil) else {
            return []
        }
        return enumerator.compactMap { ($0 as? URL)?.standardizedFileURL.path }
            .filter { $0.hasSuffix(".swift") }
            .map { String($0.dropFirst(base.count + 1)) }
            .sorted()
    }

    /// Removes the directory of the model and of the generated code.
    func remove() {
        try? FileManager.default.removeItem(at: root)
    }

    /// The supertypes argument of the metaclass of a class in a generated package file.
    ///
    /// - Parameters:
    ///   - className: The name of the class.
    ///   - text: The text of the generated package file.
    /// - Returns: The line that lists the supertypes of the class, without its indentation, or `nil` if the
    ///   file does not build the metaclass.
    static func superTypesLine(of className: String, in text: String) -> String? {
        let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let start = lines.firstIndex(of: "id: classID_\(className), name: \"\(className)\",") else {
            return nil
        }
        return lines[start...].first { $0.hasPrefix("eSuperTypes:") }
    }
}

/// Tests that the metaclass of a class whose supertype belongs to another package extends the metaclass of
/// that package.
@Suite("Swift supertypes from other packages")
struct SwiftCrossPackageSupertypeTests {
    @Test("a supertype from another file is the metaclass of its generated package")
    @MainActor
    func supertypeFromOtherFile() async throws {
        let model = try CrossPackageModel(CrossPackageModel.twoFiles, main: "shapes.ecore")
        defer { model.remove() }
        try await model.generate()

        let shapes = try model.text("shapes/ShapesPackage.swift")
        #expect(
            CrossPackageModel.superTypesLine(of: "Shape", in: shapes) == "eSuperTypes: [BasePackage.shared.eNamed],",
            "\(shapes)")
        #expect(CrossPackageModel.superTypesLine(of: "Circle", in: shapes) == "eSuperTypes: [class_Shape],")
        #expect(!shapes.contains(#"EClass(name: "Named")"#), "\(shapes)")
        let base = try model.text("base/BasePackage.swift")
        #expect(CrossPackageModel.superTypesLine(of: "Tag", in: base) == "eSuperTypes: [class_Named],")
    }

    @Test("a supertype of a used package is the metaclass of that package")
    @MainActor
    func supertypeFromUsedPackage() async throws {
        let model = try CrossPackageModel(CrossPackageModel.twoFiles, main: "shapes.ecore")
        defer { model.remove() }
        var options = GenModelImportOptions(atlOptions: .legacy)
        options.includesReferencedPackages = false
        try await model.generate(options: options)

        #expect(model.generatedPaths().allSatisfy { $0.hasPrefix("shapes/") }, "\(model.generatedPaths())")
        let shapes = try model.text("shapes/ShapesPackage.swift")
        #expect(
            CrossPackageModel.superTypesLine(of: "Shape", in: shapes) == "eSuperTypes: [BasePackage.shared.eNamed],",
            "\(shapes)")
    }

    @Test("a supertype from a subpackage of the same file is the metaclass of the subpackage")
    @MainActor
    func supertypeFromSubpackage() async throws {
        let model = try CrossPackageModel(CrossPackageModel.nestedFile, main: "outer.ecore")
        defer { model.remove() }
        try await model.generate()

        let outer = try model.text("outer/OuterPackage.swift")
        #expect(
            CrossPackageModel.superTypesLine(of: "Box", in: outer) == "eSuperTypes: [InnerPackage.shared.ePart],",
            "\(outer)")
    }

    @Test("packages that extend classes of each other keep a named supertype, so that neither waits for the other")
    @MainActor
    func mutualPackagesKeepNamedSupertypes() async throws {
        let model = try CrossPackageModel(CrossPackageModel.mutualFiles, main: "alpha.ecore")
        defer { model.remove() }
        try await model.generate()

        let alpha = try model.text("alpha/AlphaPackage.swift")
        let beta = try model.text("beta/BetaPackage.swift")
        #expect(
            CrossPackageModel.superTypesLine(of: "Leaf", in: alpha) == #"eSuperTypes: [EClass(name: "Middle")],"#,
            "\(alpha)")
        #expect(
            CrossPackageModel.superTypesLine(of: "Middle", in: beta) == #"eSuperTypes: [EClass(name: "Root")],"#,
            "\(beta)")
    }

    @Test("packages in a ring keep named supertypes within the ring and use the metaclasses of packages outside it")
    @MainActor
    func ringOfPackages() async throws {
        let model = try CrossPackageModel(CrossPackageModel.ringFiles, main: "north.ecore")
        defer { model.remove() }
        try await model.generate()

        let north = try model.text("north/NorthPackage.swift")
        let east = try model.text("east/EastPackage.swift")
        let south = try model.text("south/SouthPackage.swift")
        #expect(
            CrossPackageModel.superTypesLine(of: "Top", in: north) == #"eSuperTypes: [EClass(name: "Fork")],"#,
            "\(north)")
        #expect(
            CrossPackageModel.superTypesLine(of: "Fork", in: east) == #"eSuperTypes: [EClass(name: "Hub")],"#,
            "\(east)")
        #expect(
            CrossPackageModel.superTypesLine(of: "Hub", in: south) == #"eSuperTypes: [EClass(name: "Base")],"#,
            "\(south)")
        #expect(
            CrossPackageModel.superTypesLine(of: "Spur", in: south) == "eSuperTypes: [WestPackage.shared.eSink],",
            "\(south)")
    }
}
