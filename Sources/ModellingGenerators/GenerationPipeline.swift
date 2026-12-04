//
// GenerationPipeline.swift
// ModellingGenerators
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ATL
import ECore
import EMFBase
import Foundation
import GenModel

/// A receiver of progress messages from the generation pipeline.
public typealias GenerationProgress = @Sendable (String) -> Void

/// The pipeline that turns Ecore models into generator models.
///
/// The pipeline loads the Ecore models, runs the bundled Ecore to generator model
/// transformation with the settings that the Eclipse Ecore importer gives a freshly
/// imported model, optionally keeps the settings of an existing generator model, and
/// writes the result in the layout that the Eclipse Modeling Framework uses.
///
/// ## Example
///
/// ```swift
/// var options = GenModelImportOptions(atlOptions: .standard)
/// options.basePackage = "org.example"
/// let result = try await GenerationPipeline.ecoreToGenModel(
///     ecoreURLs: [URL(fileURLWithPath: "model/library.ecore")], options: options)
/// print(result.url.path)
/// ```
public enum GenerationPipeline {
    /// Imports Ecore models into a generator model and writes it.
    ///
    /// Each source model contributes its root packages as generator packages of one
    /// generator model. The generator model refers to the source models by relative
    /// locations, so the files should stay where they are relative to the output.
    ///
    /// An Ecore model that refers to another, such as a class that extends `Named` of
    /// `base.ecore#//Named`, loads that model as well, and every model loaded in this way
    /// contributes its packages after the source models, so that the generator model describes
    /// the supertypes and types of the source models. The Ecore metamodel itself is never
    /// imported in this way. With ``GenModelImportOptions/includesReferencedPackages`` turned
    /// off, the packages of the referenced models belong to a second generator model in the
    /// same document instead, which the first lists as its used generator packages, after any
    /// that the transformation lists already. A
    /// reference by namespace URI between the source models resolves whatever their order, and
    /// ``GenModelImportOptions/uriMap`` names the documents that stand for other URIs.
    ///
    /// The model project is the option ``GenModelImportOptions/modelProject`` if given,
    /// otherwise the parent directory of the first source model when that lives in a
    /// directory named `model`, otherwise the name of the first root package.
    ///
    /// - Parameters:
    ///   - ecoreURLs: The locations of the Ecore models, the first of which names the output.
    ///   - options: The settings of the import; without them, a transformation that replaces
    ///     the bundled one is read as in version 0.6.
    ///   - progress: A receiver of progress messages; messages are dropped by default.
    /// - Returns: A description of the generator model that was written.
    /// - Throws: ``GenerationError`` if a model is missing or unreadable, the transformation
    ///   fails, or the output cannot be written.
    @MainActor
    public static func ecoreToGenModel(
        ecoreURLs: [URL], options: GenModelImportOptions = GenModelImportOptions(atlOptions: .legacy),
        progress: GenerationProgress = { _ in }
    ) async throws -> GenModelResult {
        guard let first = ecoreURLs.first else { throw GenerationError.noSourceModels }
        for url in ecoreURLs where !FileManager.default.fileExists(atPath: url.path) {
            throw GenerationError.sourceModelNotFound(url.path)
        }
        let sources = ecoreURLs.map(FileLocations.canonical)
        let output = FileLocations.canonical(options.output ?? defaultOutput(for: first))

        let resourceSet = ResourceSet(defaultContainerLookupScope: options.containerLookupScope)
        let generatorMetamodel: EPackage
        do {
            generatorMetamodel = try await GenModelPackage.load()
        } catch {
            throw GenerationError.transformationUnavailable(String(describing: error))
        }
        await resourceSet.registerMetamodel(generatorMetamodel, uri: GenModelConstants.nsURI)
        await GenModelFragments.register(in: resourceSet)

        if let level = options.complianceLevel {
            let supported = complianceLevels(of: generatorMetamodel)
            guard supported.contains(level) else {
                throw GenerationError.unsupportedComplianceLevel(level, supported)
            }
        }

        progress("Loading the transformation")
        let transformation = try await GenModelTransformation.load(
            generatorMetamodel: generatorMetamodel, replacement: options.transformation,
            atlOptions: options.atlOptions, encoding: options.transformationEncoding)

        for (uri, location) in options.uriMap { await resourceSet.mapURI(from: uri, to: location) }
        await resourceSet.mapNamespaceURIs(ofMetamodelsAt: sources)
        var loaded: [(url: URL, resource: Resource, package: EPackage)] = []
        for url in sources {
            progress("Loading \(url.lastPathComponent)")
            loaded.append(try await loadSource(url, into: resourceSet))
        }
        let referenced = await referencedSources(of: loaded.map(\.resource), in: resourceSet)
        let groups = (options.includesReferencedPackages ? [loaded + referenced] : [loaded, referenced])
            .filter { !$0.isEmpty }

        let target = await resourceSet.createResource(uri: output.absoluteString)
        let total = loaded.count + referenced.count
        var transformed = 0
        var models: [[DynamicEObject]] = []
        for group in groups {
            let parameters = GenModelTransformation.parameters(
                options: options,
                modelProject: modelProject(for: first, options: options),
                modelName: modelName(forOutput: output),
                foreignModels: group.map { URIReference.relativise($0.url.absoluteString, against: output.absoluteString) })
            let before = await genModels(in: target).count
            for source in group {
                transformed += 1
                progress("Transforming \(source.url.lastPathComponent) (\(transformed) of \(total))")
                try await transformation.run(
                    source: source.resource, target: target, parameters: parameters,
                    unsetFeatureReads: options.unsetFeatureReads)
            }
            models.append(Array(await genModels(in: target).dropFirst(before)))
        }
        var merged: [DynamicEObject] = []
        for group in models { merged.append(try await mergeGenModels(group, in: target)) }
        if merged.count > 1 {
            let feature = GenModelConstants.FeatureName.usedGenPackages
            let existing = await target.eGet(objectId: merged[0].id, feature: feature).map(identifiers(in:)) ?? []
            let used = await target.eGet(objectId: merged[1].id, feature: GenModelConstants.FeatureName.genPackages)
            let added = (used.map(identifiers(in:)) ?? []).filter { !existing.contains($0) }
            _ = await target.eSet(objectId: merged[0].id, feature: feature, value: existing + added)
        }

        progress("Completing the generator model")
        var complianceLevel = options.complianceLevel
        if complianceLevel == nil && options.reload == nil {
            complianceLevel = GenModelImportConstants.defaultComplianceLevel
        }
        await GenModelFinaliser.finalise(
            target, in: resourceSet, complianceLevel: complianceLevel)

        var reloaded = false
        if let reload = options.reload {
            progress("Reconciling with \(reload.lastPathComponent)")
            try await GenModelReconciler.reconcile(
                target, in: resourceSet, with: FileLocations.canonical(reload), overriding: options)
            reloaded = true
        }

        progress("Writing \(output.lastPathComponent)")
        do {
            try FileManager.default.createDirectory(
                at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await save(target, to: output, encoding: options.outputEncoding)
        } catch {
            throw GenerationError.outputFailed(output.path, String(describing: error))
        }
        var result = await summary(of: target, resourceSet: resourceSet, url: output, reloaded: reloaded)
        result.decodingWarnings = transformation.decodingWarnings
        return result
    }

    /// Writes a generator model in an encoding.
    ///
    /// UTF-8 writes the generator model as `GenModelResource.save(_:to:rootLayout:)` does. Any
    /// other encoding names itself in the XML declaration and refers to a character that it
    /// cannot hold by number; the document is encoded completely before the file is written.
    ///
    /// - Parameters:
    ///   - resource: The resource holding the generator model.
    ///   - url: The file to write.
    ///   - encoding: The encoding of the file.
    /// - Throws: `TextEncodingError` if a character that the encoding cannot hold stands where
    ///   XML allows no character reference, or the error of the serialiser or the file system.
    private static func save(_ resource: Resource, to url: URL, encoding: TextEncoding) async throws {
        guard encoding != .utf8 else { return try await GenModelResource.save(resource, to: url) }
        let text = try await GenModelResource.serialised(resource, for: url)
        let data = try encoding.encode(xmlDocument: text)
        #if os(WASI)
        try data.write(to: url)
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }

    /// The compliance levels that generator models support.
    ///
    /// - Returns: The levels as written in generator models, such as `17.0`, in ascending order.
    /// - Throws: ``GenerationError/transformationUnavailable(_:)`` if the generator metamodel
    ///   cannot be loaded.
    public static func supportedComplianceLevels() async throws -> [String] {
        do {
            return complianceLevels(of: try await GenModelPackage.load())
        } catch {
            throw GenerationError.transformationUnavailable(String(describing: error))
        }
    }

    private static func complianceLevels(of generatorMetamodel: EPackage) -> [String] {
        guard let levels = generatorMetamodel.getClassifier(GenModelConstants.EnumName.genJDKLevel) as? EEnum
        else { return [] }
        return levels.literals.map { $0.literal ?? $0.name }
    }

    /// The location of the generator model written for a source model when no output is given.
    ///
    /// - Parameter ecoreURL: The location of the source model.
    /// - Returns: A file beside the source model, named after it, with the generator model extension.
    public static func defaultOutput(for ecoreURL: URL) -> URL {
        ecoreURL.deletingPathExtension().appendingPathExtension(GenModelConstants.genModelFileExtension)
    }

    /// The name of the model project for a source model.
    ///
    /// - Parameters:
    ///   - ecoreURL: The location of the first source model.
    ///   - options: The import options.
    /// - Returns: The explicit project name, otherwise the name of the parent directory when the
    ///   source model lives in a directory named `model`, otherwise empty text, which lets the
    ///   transformation use the name of the root package.
    static func modelProject(for ecoreURL: URL, options: GenModelImportOptions) -> String {
        if let project = options.modelProject, !project.isEmpty { return project }
        let directory = FileLocations.canonical(ecoreURL).deletingLastPathComponent()
        guard directory.lastPathComponent == GenModelImportConstants.modelFolderName else { return "" }
        return directory.deletingLastPathComponent().lastPathComponent
    }

    /// The name of a generator model, derived from the file it is written to.
    ///
    /// - Parameter output: The generator model file.
    /// - Returns: The file name without its extensions, with its first letter in upper case.
    static func modelName(forOutput output: URL) -> String {
        var name = output.deletingPathExtension().lastPathComponent
        if let dot = name.lastIndex(of: ".") { name = String(name[..<dot]) }
        return GenModelNaming.capName(name)
    }

    private static func loadSource(_ url: URL, into resourceSet: ResourceSet) async throws
        -> (url: URL, resource: Resource, package: EPackage)
    {
        do {
            let resource = try await resourceSet.loadEcoreResource(uri: url.absoluteString)
            guard let package = await resource.getRootObjects().first as? EPackage else {
                throw GenerationError.noRootPackage(url.path)
            }
            return (url, resource, package)
        } catch let error as GenerationError {
            throw error
        } catch {
            throw GenerationError.sourceModelUnreadable(url.path, String(describing: error))
        }
    }

    /// The Ecore models that the source models refer to and that were loaded with them.
    ///
    /// A model is one of them if its resource holds a package as its first root object and is
    /// not a source model. Models of the Ecore metamodel itself and of the generator metamodel
    /// are left out, as their generator packages are those of the frameworks.
    ///
    /// - Parameters:
    ///   - sources: The resources of the source models.
    ///   - resourceSet: The resource set into which the source models were loaded.
    /// - Returns: The referenced models, in the order in which they were loaded.
    private static func referencedSources(of sources: [Resource], in resourceSet: ResourceSet) async
        -> [(url: URL, resource: Resource, package: EPackage)]
    {
        let given = Set(sources.map(ObjectIdentifier.init))
        let frameworks: Set<String> = [EcorePackage.nsURI, GenModelConstants.nsURI]
        var referenced: [(url: URL, resource: Resource, package: EPackage)] = []
        for resource in await resourceSet.getResources() where !given.contains(ObjectIdentifier(resource)) {
            guard let package = await resource.getRootObjects().first as? EPackage,
                !frameworks.contains(package.nsURI), let url = URL(string: resource.uri), url.isFileURL
            else { continue }
            referenced.append((url, resource, package))
        }
        return referenced
    }

    /// The generator models among the root objects of a resource, in order.
    ///
    /// - Parameter target: The resource that the transformation writes to.
    /// - Returns: The root objects that are generator models.
    private static func genModels(in target: Resource) async -> [DynamicEObject] {
        await target.getRootObjects().compactMap { $0 as? DynamicEObject }
            .filter { $0.eClass.name == GenModelConstants.ClassName.genModel }
    }

    /// Moves the packages of every further generator model of a group into the first and
    /// discards the rest.
    ///
    /// - Parameters:
    ///   - models: The generator models that the transformation wrote for a group of source
    ///     models, in order.
    ///   - target: The resource that holds them.
    /// - Returns: The first generator model, which holds the packages of all of them.
    /// - Throws: ``GenerationError/transformationFailed(_:)`` if the group has no generator model.
    @discardableResult
    private static func mergeGenModels(_ models: [DynamicEObject], in target: Resource) async throws -> DynamicEObject {
        guard let primary = models.first else {
            throw GenerationError.transformationFailed("the transformation produced no generator model")
        }
        let feature = GenModelConstants.FeatureName.genPackages
        var packages = await target.eGet(objectId: primary.id, feature: feature).map(identifiers(in:)) ?? []
        for extra in models.dropFirst() {
            if let more = await target.eGet(objectId: extra.id, feature: feature) {
                packages += identifiers(in: more)
            }
            _ = await target.remove(id: extra.id)
        }
        if models.count > 1 {
            _ = await target.eSet(objectId: primary.id, feature: feature, value: packages)
        }
        return primary
    }

    private static func identifiers(in value: any EcoreValue) -> [EUUID] {
        switch value {
        case let id as EUUID: return [id]
        case let ids as [EUUID]: return ids
        default: return []
        }
    }

    private static func summary(
        of target: Resource, resourceSet: ResourceSet, url: URL, reloaded: Bool
    ) async -> GenModelResult {
        var counts: [String: Int] = [:]
        for case let object as DynamicEObject in await target.getAllObjects() {
            counts[object.eClass.name, default: 0] += 1
        }
        typealias Name = GenModelConstants.ClassName
        return GenModelResult(
            url: url, resourceSet: resourceSet, resource: target,
            packageCount: counts[Name.genPackage] ?? 0, classCount: counts[Name.genClass] ?? 0,
            enumCount: counts[Name.genEnum] ?? 0, dataTypeCount: counts[Name.genDataType] ?? 0,
            featureCount: counts[Name.genFeature] ?? 0,
            operationCount: counts[Name.genOperation] ?? 0, reloaded: reloaded)
    }
}
