//
// GenModelOwnPackageCommandTests.swift
// swift-ecore-tests
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import Foundation
import GenModel
import ModellingCommandLine
import Testing

/// Tests of the commands of `swift-ecore` with a generator model that lists its own package among the packages
/// that it uses.
@Suite("swift-ecore - a generator model that uses its own package", .serialized)
struct GenModelOwnPackageCommandTests {
    /// The name of the package of the model.
    static let packageName = "parts"

    /// The Ecore model, a package with two classes.
    static let ecore = """
        <?xml version="1.0" encoding="UTF-8"?>
        <ecore:EPackage xmi:version="2.0" xmlns:xmi="http://www.omg.org/XMI"
            xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
            xmlns:ecore="http://www.eclipse.org/emf/2002/Ecore" name="parts"
            nsURI="http://example.org/ownpackage/parts" nsPrefix="parts">
          <eClassifiers xsi:type="ecore:EClass" name="Part">
            <eStructuralFeatures xsi:type="ecore:EAttribute" name="label"
                eType="ecore:EDataType http://www.eclipse.org/emf/2002/Ecore#//EString"/>
          </eClassifiers>
          <eClassifiers xsi:type="ecore:EClass" name="Assembly" eSuperTypes="#//Part"/>
        </ecore:EPackage>

        """

    /// The reference of the generator model to its own package.
    static var ownPackage: String { "#//\(packageName)" }

    /// Writes the Ecore model and a generator model for it that lists its own package as used.
    ///
    /// - Returns: The directory that holds `parts.ecore`, the generator model `parts.genmodel` that the
    ///   `genmodel` command wrote, and its copy `own.genmodel` that uses its own package.
    /// - Throws: Any error writing the files, or an error if the `genmodel` command fails.
    @MainActor
    static func writeDocuments() async throws -> URL {
        let directory = try createTemporaryDirectory()
        let ecoreURL = directory.appendingPathComponent("\(packageName).ecore")
        try ecore.write(to: ecoreURL, atomically: true, encoding: .utf8)
        let genModel = directory.appendingPathComponent("\(packageName).genmodel")
        let result = try await executeSwiftEcore(
            command: "genmodel", arguments: [ecoreURL.path, "-o", genModel.path])
        try #require(result.succeeded, "\(result.stderr)")
        let text = try String(contentsOf: genModel, encoding: .utf8)
        let marker = " \(GenModelConstants.FeatureName.modelName)="
        try #require(text.contains(marker), "\(text)")
        let own = text.replacingOccurrences(
            of: marker, with: " \(GenModelConstants.FeatureName.usedGenPackages)=\"\(ownPackage)\"\(marker)")
        try own.write(to: directory.appendingPathComponent("own.genmodel"), atomically: true, encoding: .utf8)
        return directory
    }

    /// The paths of the files below a directory, relative to it and sorted.
    ///
    /// - Parameter directory: The directory.
    /// - Returns: The relative paths of the regular files.
    static func files(below directory: URL) -> [String] {
        let base = directory.standardizedFileURL.path
        guard let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        return enumerator.compactMap { ($0 as? URL)?.standardizedFileURL.path }
            .filter { !FileManager.default.directoryExists(atPath: $0) }
            .map { String($0.dropFirst(base.count + 1)) }
            .sorted()
    }

    @Test("the generator model generates the same files as one that uses no package", arguments: ["swift", "java"])
    @MainActor
    func generatesLikeTheOriginal(language: String) async throws {
        let directory = try await Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        var outputs: [[String]] = []
        for name in ["\(Self.packageName).genmodel", "own.genmodel"] {
            let output = directory.appendingPathComponent("\(language)-\(name)")
            let result = try await executeSwiftEcore(
                command: "generate",
                arguments: [directory.appendingPathComponent(name).path, "--language", language, "-o", output.path])
            #expect(result.succeeded, "\(name): \(result.stderr)")
            outputs.append(Self.files(below: output))
        }

        #expect(!outputs[0].isEmpty)
        #expect(outputs[1] == outputs[0])
    }

    @Test("reloading the generator model keeps its own package among the used packages")
    @MainActor
    func reloadKeepsOwnPackage() async throws {
        let directory = try await Self.writeDocuments()
        defer { cleanupTemporaryDirectory(directory) }
        let reloaded = directory.appendingPathComponent("reloaded.genmodel")

        let result = try await executeSwiftEcore(
            command: "genmodel",
            arguments: [
                directory.appendingPathComponent("\(Self.packageName).ecore").path,
                "--reload", directory.appendingPathComponent("own.genmodel").path, "-o", reloaded.path,
            ])

        #expect(result.succeeded, "\(result.stderr)")
        let text = try String(contentsOf: reloaded, encoding: .utf8)
        #expect(text.contains("\(GenModelConstants.FeatureName.usedGenPackages)=\"\(Self.ownPackage)\""), "\(text)")
    }
}

extension FileManager {
    /// Whether a directory exists at a path.
    ///
    /// - Parameter path: The path to check.
    /// - Returns: `true` if the path names an existing directory.
    fileprivate func directoryExists(atPath path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }
}
