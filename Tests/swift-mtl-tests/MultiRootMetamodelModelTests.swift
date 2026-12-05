//
// MultiRootMetamodelModelTests.swift
// swift-mtl-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import Testing

/// Tests for a metamodel file with several root packages given to `swift-mtl generate` as a model.
///
/// The template receives the first root package of such a file as its argument; the further
/// root packages are registered but are not arguments of the main template.
@Suite("swift-mtl - metamodel file with several root packages as a model")
struct MultiRootMetamodelModelTests {
    /// A metamodel document with three root packages, the later of which use the earlier.
    static let orchard = """
        <?xml version="1.0" encoding="UTF-8"?>
        <xmi:XMI xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore">
          <ecore:EPackage name="core" nsURI="http://example.org/orchard/core" nsPrefix="core">
            <eClassifiers xsi:type="ecore:EClass" name="Item" abstract="true">
              <eStructuralFeatures xsi:type="ecore:EAttribute" name="name"
                  eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
            </eClassifiers>
          </ecore:EPackage>
          <ecore:EPackage name="fruit" nsURI="http://example.org/orchard/fruit" nsPrefix="fruit">
            <eClassifiers xsi:type="ecore:EClass" name="Apple" eSuperTypes="#/0/Item"/>
            <eClassifiers xsi:type="ecore:EClass" name="Pear" eSuperTypes="#/0/Item"/>
          </ecore:EPackage>
          <ecore:EPackage name="basket" nsURI="http://example.org/orchard/basket" nsPrefix="basket">
            <eClassifiers xsi:type="ecore:EClass" name="Basket" eSuperTypes="#/0/Item">
              <eStructuralFeatures xsi:type="ecore:EReference" name="apples" upperBound="-1"
                  eType="#/1/Apple" containment="true"/>
            </eClassifiers>
          </ecore:EPackage>
        </xmi:XMI>

        """

    /// A template whose main template takes one package and writes a file that describes it.
    static let template = """
        [module Packages('http://www.eclipse.org/emf/2002/Ecore')]

        [template main(pkg : EPackage)]
        [file (pkg.name + '.txt', 'overwrite', 'UTF-8')]
        package [pkg.name/] ([pkg.nsURI/])
        [for (cls : EClass | pkg.eClassifiers->filter(EClass))]
          class [cls.name/]
        [/for]
        [/file]
        [/template]

        """

    @Test("the main template receives the first root package only and generates one file")
    @MainActor
    func firstRootPackageIsTheArgument() async throws {
        let directory = try createTemporaryDirectory()
        defer { cleanupTemporaryDirectory(directory) }
        let metamodel = directory.appendingPathComponent("orchard.ecore")
        let module = directory.appendingPathComponent("Packages.mtl")
        let output = directory.appendingPathComponent("out")
        try Self.orchard.write(to: metamodel, atomically: true, encoding: .utf8)
        try Self.template.write(to: module, atomically: true, encoding: .utf8)

        let result = try await executeSwiftMTL(
            command: "generate", arguments: [module.path, "--model", metamodel.path, "--output", output.path])

        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "✓ Generation complete\n")
        #expect(result.stderr.isEmpty, "\(result.stderr)")
        let generated = try FileManager.default.contentsOfDirectory(atPath: output.path).sorted()
        #expect(generated == ["core.txt"])
        let text = try String(contentsOf: output.appendingPathComponent("core.txt"), encoding: .utf8)
        #expect(text == "package core (http://example.org/orchard/core)\n  class Item\n")
    }
}
