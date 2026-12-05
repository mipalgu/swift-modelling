//
// MultiRootMetamodelModelTests.swift
// swift-aql-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import Testing

/// Tests for a metamodel file with several root packages given to `swift-aql` as a model.
///
/// The model of such a file is its first root package; the further root packages are
/// registered, so that expressions and other models refer to them by name or by position, but
/// they are not instances that the expressions enumerate.
@Suite("swift-aql - metamodel file with several root packages as a model", .serialized)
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

    /// A metamodel whose reference names a class of the second root package by its position.
    static let cider = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="cider" nsURI="http://example.org/orchard/cider" nsPrefix="cider">
          <eClassifiers xsi:type="ecore:EClass" name="Press">
            <eStructuralFeatures xsi:type="ecore:EReference" name="source" eType="ecore:EClass orchard.ecore#/1/Apple"/>
          </eClassifiers>
        </ecore:EPackage>

        """

    /// A model of the third root package, whose apples are of a class of the second.
    static let crate = """
        <?xml version="1.0" encoding="UTF-8"?>
        <basket:Basket xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:basket="http://example.org/orchard/basket" name="crate">
          <apples name="Cox"/>
          <apples name="Gala"/>
        </basket:Basket>

        """

    /// Runs the tool in a fresh directory that holds the documents.
    ///
    /// - Parameter arguments: The arguments, which name the documents relative to the directory.
    /// - Returns: The result of the run.
    /// - Throws: An error if the documents cannot be written or the tool cannot be started.
    private func run(_ arguments: [String]) async throws -> ToolRun {
        let directory = try Fixture.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        for (name, text) in [("orchard.ecore", Self.orchard), ("cider.ecore", Self.cider), ("crate.xmi", Self.crate)] {
            try text.write(to: directory.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
        return try await runSwiftAQL(arguments, in: directory)
    }

    @Test("the packages that an expression enumerates are the first root packages of the files", arguments: [
        (["--model", "orchard.ecore"], "[\"core\"]\n"),
        (["--model", "orchard.ecore", "--model", "cider.ecore"], "[\"core\", \"cider\"]\n"),
    ])
    func enumeratedPackages(models: [String], expected: String) async throws {
        let run = try await run(
            ["evaluate"] + models + ["--expression", "ecore::EPackage.allInstances()->collect(p | p.name)"])
        #expect(run.status == 0, "\(run.error)")
        #expect(run.output == expected)
        #expect(run.error.isEmpty, "\(run.error)")
    }

    @Test("the classes of a metamodel file are not instances that an expression enumerates")
    func enumeratedClasses() async throws {
        let run = try await run(
            ["evaluate", "--model", "orchard.ecore", "--expression", "ecore::EClass.allInstances()->collect(c | c.name)"])
        #expect(run.status == 0, "\(run.error)")
        #expect(run.output == "[]\n")
        #expect(run.error.isEmpty, "\(run.error)")
    }

    @Test("the context of an expression is the first root package", arguments: [
        (["query", "orchard.ecore", "self.name"], "\"core\"\n"),
        (["evaluate", "--model", "orchard.ecore", "--expression", "self.eClassifiers->collect(c | c.name)"], "[\"Item\"]\n"),
    ])
    func contextIsFirstRootPackage(arguments: [String], expected: String) async throws {
        let run = try await run(arguments)
        #expect(run.status == 0, "\(run.error)")
        #expect(run.output == expected)
        #expect(run.error.isEmpty, "\(run.error)")
    }

    @Test("a further root package resolves by name and by position")
    func furtherRootPackageResolves() async throws {
        let byName = try await run([
            "evaluate", "--model", "orchard.ecore", "--model", "crate.xmi",
            "--expression", "fruit::Apple.allInstances()->collect(a | a.name)",
        ])
        #expect(byName.status == 0, "\(byName.error)")
        #expect(byName.output == "[\"Cox\", \"Gala\"]\n")

        let byPosition = try await run([
            "evaluate", "--model", "cider.ecore", "--model", "orchard.ecore",
            "--expression", "self.eClassifiers->collect(c | c.eStructuralFeatures->collect(f | f.eType.name))",
        ])
        #expect(byPosition.status == 0, "\(byPosition.error)")
        #expect(byPosition.output == "[\"Apple\"]\n")
    }
}
