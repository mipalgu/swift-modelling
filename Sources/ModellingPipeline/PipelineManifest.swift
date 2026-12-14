import ECore
import EMFBase
import Foundation
import ModellingGenerators

/// A manifest problem identified by the offending file, model or package.
///
/// A comparison failure stops the pipeline before any following save step.
public enum PipelineManifestError: Error, Equatable, Sendable, CustomStringConvertible {
    /// A malformed manifest or an invalid relative file name.
    case invalid(String)
    /// A namespace is absent or occurs more than once.
    case package(String)
    /// A model failed one or more structural checks.
    case validation(String, [String])
    /// The two named models have different normalised XMI representations.
    case differentModels(String, String)

    /// A description suitable for presenting to the caller.
    public var description: String {
        switch self {
        case .invalid(let reason): "Invalid pipeline manifest: " + reason
        case .package(let uri): "Unknown or duplicate package: " + uri
        case .validation(let model, let issues): "Invalid model " + model + ": " + issues.joined(separator: "\n")
        case .differentModels(let left, let right): "Models differ: " + left + " and " + right
        }
    }
}

/// The file names, package registrations and ordered actions in one manifest.
private struct PipelineManifest: Decodable {
    /// Paths of the Ecore documents to register before composition.
    let metamodels: [String]?
    /// Compositions in dependency order.
    let compositions: [Composition]?
    /// The instructions to execute after registration.
    let steps: [Instruction]

    /// A flattened package registered for subsequent loads and transformations.
    struct Composition: Decodable {
        /// The package name used in ATL.
        let name: String
        /// The namespace URI of the composed package.
        let namespace: String
        /// The optional prefix of the composed package.
        let prefix: String?
        /// Source namespaces in classifier order.
        let components: [String]
    }

    /// An action with named arguments, decoded from a single-key object.
    enum Instruction: Decodable {
        /// Load an input document.
        case load(name: String, path: String)
        /// Check the declared packages and the model structure.
        case validate(model: String, packages: [String])
        /// Run an ATL module with its declared model aliases.
        case transform(path: String, packages: [String])
        /// Compare two named models at this point in the workflow.
        case compare(model: String, against: String)
        /// Write an output document.
        case save(name: String, path: String)
    }
}

extension ModelPipeline {
    /// Runs a JSON manifest relative to the directory that contains it.
    ///
    /// The manifest registers metamodel documents, composes packages and runs
    /// ordered load, validate, transform, compare and save steps. Package lists
    /// use namespace URIs. Transformations use their ATL model aliases.
    /// Compare checks the UTF-8 bytes of EMF-style XMI after serialising both
    /// models with absolute external references. A difference stops the remaining steps.
    /// Run only trusted manifests and transformation modules.
    ///
    /// - Parameters:
    ///   - manifest: The local file containing the JSON manifest.
    ///   - progress: The receiver of progress reports.
    /// - Returns: The models and diagnostics of the completed workflow.
    /// - Throws: A manifest diagnostic, a file error or the error of a failed step.
    @MainActor
    public static func run(
        manifest: URL, progress: @escaping GenerationProgressReporter = { _ in }
    ) async throws -> Result {
        guard manifest.isFileURL else { throw PipelineManifestError.invalid(manifest.lastPathComponent) }
        let data = try Data(contentsOf: manifest)
        let spec: PipelineManifest
        do { spec = try JSONDecoder().decode(PipelineManifest.self, from: data) }
        catch { throw PipelineManifestError.invalid(String(describing: error)) }
        let directory = manifest.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
        func location(_ path: String) throws -> URL {
            guard !path.isEmpty, !path.hasPrefix("/"), !path.contains("\\"), !path.contains(":"),
                !path.contains("\0"), !path.split(separator: "/").contains("..")
            else { throw PipelineManifestError.invalid(path) }
            var file = directory
            for segment in path.split(separator: "/") where segment != "." {
                file.appendPathComponent(String(segment))
                if (try? FileManager.default.destinationOfSymbolicLink(atPath: file.path)) != nil {
                    throw PipelineManifestError.invalid(path)
                }
            }
            file = file.standardizedFileURL.resolvingSymlinksInPath()
            guard file.pathComponents.starts(with: directory.pathComponents),
                file.pathComponents.count > directory.pathComponents.count
            else { throw PipelineManifestError.invalid(path) }
            return file
        }
        let resources = ResourceSet()
        var registered: [String: EPackage] = [:]
        func register(_ package: EPackage) throws {
            guard registered.updateValue(package, forKey: package.nsURI) == nil else {
                throw PipelineManifestError.package(package.nsURI)
            }
        }
        func resolve(_ names: [String]) throws -> [EPackage] {
            guard !names.isEmpty else { throw PipelineManifestError.invalid("Empty package list") }
            return try names.map { uri in
                guard let package = registered[uri] else { throw PipelineManifestError.package(uri) }
                return package
            }
        }
        let inputs = try (spec.metamodels ?? []).map(location)
        for package in try await ModelIO.registerMetamodels(at: inputs, in: resources) { try register(package) }
        for item in spec.compositions ?? [] {
            progress(GenerationProgressUpdate(message: "Composing " + item.name))
            let composition = try MetamodelComposer.compose(resolve(item.components),
                options: .init(mode: .flatten, name: item.name, nsURI: item.namespace, nsPrefix: item.prefix))
            for package in composition.packages {
                try register(package)
                await resources.registerMetamodel(package)
            }
        }
        let steps = try spec.steps.map { instruction -> Step in
            switch instruction {
            case .load(let name, let path): return .load(name: name, url: try location(path))
            case .validate(let name, let packages): return .validate(name: name, packages: try resolve(packages))
            case .transform(let path, let packages):
                return .transform(TransformationStep(moduleURL: try location(path),
                    metamodels: try resolve(packages), atlOptions: .standard))
            case .compare(let model, let reference): return .compare(name: model, against: reference)
            case .save(let name, let path): return .save(name: name, url: try location(path))
            }
        }
        return try await ModelPipeline(steps: steps).run(in: resources, progress: progress)
    }
}
