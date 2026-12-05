//
// GenerationPipeline+Input.swift
// ModellingGenerators
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ATL
import Foundation
import GenModel
import MTL

extension GenerationPipeline {
    /// Generates code from a generator model or an Ecore model.
    ///
    /// A generator model (`.genmodel`) is generated from directly, as
    /// ``generate(genModelURL:language:outputDirectory:options:progress:)`` does. An Ecore model
    /// (`.ecore`) is imported into a temporary generator model first, as
    /// ``ecoreToGenModel(ecoreURLs:options:progress:)`` does, and the temporary model is removed
    /// afterwards. The temporary model is written in UTF-8, whatever
    /// ``GenModelImportOptions/outputEncoding`` says; the generated files follow
    /// ``GenerationOptions/outputEncoding``. Code is generated for the packages of the Ecore
    /// models that the model refers to only if ``GenModelImportOptions/includesReferencedPackages``
    /// asks for it and the template set of the language generates them (see
    /// ``TemplateSetDescriptor/generatesReferencedPackages``).
    ///
    /// - Parameters:
    ///   - inputURL: The location of the `.genmodel` or `.ecore` file.
    ///   - language: The language, which names the template set.
    ///   - outputDirectory: The directory to write below; it is created if necessary.
    ///   - importOptions: The settings of the import of an Ecore model; ignored for a generator model.
    ///     Without them, a transformation that replaces the bundled one is read as in version 0.6.
    ///   - options: The settings of the generation; without them, the templates behave as in
    ///     version 0.6.
    ///   - progress: A closure that receives progress reports.
    /// - Returns: The files that were written.
    /// - Throws: ``GenerationError/unsupportedInput(_:)`` for any other kind of file, and the errors
    ///   of the import and of the generation.
    @MainActor
    public static func generate(
        inputURL: URL, language: String, outputDirectory: URL,
        importOptions: GenModelImportOptions = GenModelImportOptions(atlOptions: .legacy),
        options: GenerationOptions = GenerationOptions(mtlOptions: .legacy),
        progress: @escaping GenerationProgressReporter = { _ in }
    ) async throws -> GenerationResult {
        let kind = inputURL.pathExtension.lowercased()
        if kind == GenModelConstants.genModelFileExtension {
            return try await generate(
                genModelURL: inputURL, language: language, outputDirectory: outputDirectory,
                options: options, progress: progress)
        }
        guard kind == TemplateSetConstants.metamodelFileExtension else {
            throw GenerationError.unsupportedInput(inputURL.path)
        }
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent(TemplateSetConstants.scratchDirectoryPrefix)
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let templateSet = try TemplateSet.assemble(language: language, templatePaths: options.templatePaths)
        let generatesReferencedPackages = templateSet.descriptor.generatesReferencedPackages
        templateSet.remove()
        var importing = importOptions
        importing.includesReferencedPackages = importOptions.includesReferencedPackages && generatesReferencedPackages
        importing.reload = nil
        importing.outputEncoding = .utf8
        importing.output = scratch.appendingPathComponent(defaultOutput(for: inputURL).lastPathComponent)
        let imported = try await ecoreToGenModel(
            ecoreURLs: [inputURL], options: importing,
            progress: { progress(GenerationProgressUpdate(message: $0)) })
        var result = try await generate(
            genModelURL: imported.url, language: language, outputDirectory: outputDirectory,
            options: options, progress: progress)
        result.decodingWarnings = imported.decodingWarnings + result.decodingWarnings
        return result
    }
}
