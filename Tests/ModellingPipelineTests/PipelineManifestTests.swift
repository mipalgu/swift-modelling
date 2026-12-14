import ECore
import Foundation
import ModellingPipeline
import Testing

/// A portable workflow over source and target packages.
@Suite("Pipeline manifests")
@MainActor
struct PipelineManifestTests {
    /// Composes the source, transforms it and compares the result before saving.
    @Test("The same manifest runs in a relocated directory")
    func replay() async throws {
        let fixture = try PipelineFixture.make()
        defer { fixture.remove() }
        try fixture.write(PipelineFixture.people2Contacts
            .replacingOccurrences(of: "People!Group", with: "Directory!Group")
            .replacingOccurrences(of: "People!Person", with: "Directory!Person")
            .replacingOccurrences(of: "IN : People", with: "IN : Directory")
            .replacingOccurrences(of: "thisModule.greeting + ' ' + shout(p.name)", with: "p.name"), to: fixture.transformation)
        try fixture.write(PipelineFixture.group.replacingOccurrences(of: "http://example.org/people",
            with: "http://example.org/directory"), to: fixture.peopleModel)
        let reference = fixture.directory.appendingPathComponent("expected.xmi")
        let expected = """
            <contacts:Book xmlns:contacts="http://example.org/contacts">
              <entries fullName="Ada"/><entries fullName="Alan"/>
            </contacts:Book>
            """
        try fixture.write(expected, to: reference)
        let manifest = fixture.directory.appendingPathComponent("pipeline.json")
        try fixture.write("""
            {"metamodels":["People.ecore","Contacts.ecore"],
             "compositions":[{"name":"Directory","namespace":"http://example.org/directory","prefix":"people",
                              "components":["http://example.org/people","http://example.org/contacts"]}],
             "steps":[
               {"load":{"name":"IN","path":"people.xmi"}},
               {"validate":{"model":"IN","packages":["http://example.org/directory"]}},
               {"transform":{"path":"People2Contacts.atl","packages":["http://example.org/directory","http://example.org/contacts"]}},
               {"validate":{"model":"OUT","packages":["http://example.org/contacts"]}},
               {"load":{"name":"expected","path":"expected.xmi"}},
               {"compare":{"model":"OUT","against":"expected"}},
               {"save":{"name":"OUT","path":"output.xmi"}}
             ]}
            """, to: manifest)
        let result = try await ModelPipeline.run(manifest: manifest)
        #expect(result.models.count == 3)
        let output = fixture.directory.appendingPathComponent("output.xmi")
        #expect(try fixture.text(of: output).contains("Alan"))
        try FileManager.default.removeItem(at: output)
        try fixture.write(expected.replacingOccurrences(of: "Ada", with: "Grace"), to: reference)
        await #expect(throws: PipelineManifestError.differentModels("OUT", "expected")) {
            try await ModelPipeline.run(manifest: manifest)
        }
        #expect(!FileManager.default.fileExists(atPath: output.path))
    }

    /// Missing bindings and malformed actions must fail before output.
    @Test("Reject invalid manifests", arguments: [
        #"{"steps":[{"unknown":{}}]}"#,
        #"{"steps":[{"validate":{"model":"a","packages":["missing"]}}]}"#,
        #"{"steps":[{"save":{"name":"a","path":"../escape.xmi"}}]}"#,
        #"{"steps":[{"load":{"name":"a","path":"https://example.invalid/a"}}]}"#,
    ])
    func invalid(_ document: String) async throws {
        let fixture = try PipelineFixture.make()
        defer { fixture.remove() }
        let manifest = fixture.directory.appendingPathComponent("pipeline.json")
        try fixture.write(document, to: manifest)
        await #expect(throws: PipelineManifestError.self) { try await ModelPipeline.run(manifest: manifest) }
    }
}

extension PipelineManifestTests {
    /// A model cannot pass validation by supplying the classes of a different package.
    @Test("Model validation checks package ownership")
    func unrelatedPackage() async throws {
        let fixture = try PipelineFixture.make()
        defer { fixture.remove() }
        let manifest = fixture.directory.appendingPathComponent("pipeline.json")
        try fixture.write("""
            {"metamodels":["People.ecore","Contacts.ecore"],"steps":[
              {"load":{"name":"data","path":"people.xmi"}},
              {"validate":{"model":"data","packages":["http://example.org/contacts"]}}]}
            """, to: manifest)
        do {
            _ = try await ModelPipeline.run(manifest: manifest)
            Issue.record("Expected validation to reject an unrelated package")
        } catch PipelineManifestError.validation(let model, let issues) {
            #expect(model == "data")
            #expect(!issues.isEmpty)
        }
    }

    /// Resolving a missing leaf must not hide a symbolic link to an outside directory.
    @Test("A symbolic link to a foreign output directory cannot redirect a save")
    func symbolicParent() async throws {
        let fixture = try PipelineFixture.make()
        let other = try PipelineFixture.make()
        defer { fixture.remove(); other.remove() }
        let link = fixture.directory.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other.directory)
        let manifest = fixture.directory.appendingPathComponent("pipeline.json")
        try fixture.write("""
            {"metamodels":["People.ecore"],"steps":[
              {"load":{"name":"data","path":"people.xmi"}},
              {"save":{"name":"data","path":"link/new/out.xmi"}}]}
            """, to: manifest)
        await #expect(throws: PipelineManifestError.self) { try await ModelPipeline.run(manifest: manifest) }
        #expect(!FileManager.default.fileExists(atPath: other.directory.appendingPathComponent("new/out.xmi").path))
    }
}
