//
// MultiRootMetamodelModelTests.swift
// swift-xtend-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import Testing

/// Tests for a metamodel file with several root packages given to `swift-xtend run` as a model.
///
/// The resource that a program receives for such a file holds its first root package; the
/// further root packages are registered but are not contents of the resource.
@Suite("swift-xtend - metamodel file with several root packages as a model", .serialized)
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

    /// A program that lists the names of the root objects of a resource.
    static let program = """
        import org.eclipse.emf.ecore.resource.Resource

        class Packages {
            def roots(Resource resource) {
                resource.contents.map[it.name].join(',')
            }
        }

        """

    @Test("the resource of the file holds its first root package only")
    func resourceHoldsFirstRootPackage() async throws {
        let directory = try Fixture.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try Self.orchard.write(to: directory.appendingPathComponent("orchard.ecore"), atomically: true, encoding: .utf8)
        try Self.program.write(to: directory.appendingPathComponent("Packages.xtend"), atomically: true, encoding: .utf8)

        let run = try await runSwiftXtend(
            ["run", "Packages.xtend", "--model", "orchard.ecore", "--method", "roots"], in: directory)

        #expect(run.status == 0, "\(run.error)")
        #expect(run.output == "core\n")
        #expect(run.error.isEmpty, "\(run.error)")
    }
}
