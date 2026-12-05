//
// GenerateCommand.swift
// swift-atl
//
//  Created by Rene Hexel on 6/12/2025.
//  Copyright © 2025 Rene Hexel. All rights reserved.
//
import ArgumentParser
import Foundation
import GenModel
import ModellingCommandLine
import ModellingGenerators

/// Command for generating code from Ecore models and generator models.
///
/// The generate command is the ATL entry to the shared generation pipeline. An Ecore model is
/// first transformed into a generator model (`.genmodel`) by the bundled ATL transformation
/// `Ecore2GenModel.atl`, or by a transformation given with `--transformations`. With the
/// pseudo-language `genmodel` the command stops there; with the name of a template set, such as
/// `java`, the generator model is then turned into source files by the templates of that set.
/// A generator model is generated from directly.
struct GenerateCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "generate",
        abstract: "Generate generator models and code from Ecore models",
        discussion: """
            The input is an Ecore model (.ecore) or a generator model (.genmodel). An Ecore model \
            is transformed into a generator model with the ATL transformation Ecore2GenModel.atl, \
            which --transformations can replace with another file, or with a directory that holds \
            a file of that name.

            --language genmodel stops after creating the generator model, which is written beside \
            the Ecore model unless --output names a directory or a .genmodel file. Any other \
            language names a template set that turns the generator model into source files below \
            the --output directory. Template files in the directories given with --template-path \
            replace the bundled templates of the same name. Existing files are merged with the \
            generated code unless --force-overwrite or --diff says otherwise.

            An Ecore model is imported with the generator model defaults of the headless Eclipse \
            generator. --defaults wizard gives the settings of the interactive Eclipse wizard \
            instead, and --root-extends-class, --operation-reflection and --import-organizing (or \
            their --no- forms) override single settings. They do not apply to a generator model that \
            is generated from directly.

            The Ecore files that an Ecore model refers to, such as base.ecore in \
            base.ecore#//Named, are imported with it, so that the generator model describes their \
            supertypes and types, and their packages become generator packages as well. With \
            --no-\(ReferencedPackagesOptions.optionName), they belong to a second generator model \
            in the same document instead, whose packages the first uses, so that code is generated \
            only for the packages of the given file. The verification languages (alloy, eventb, \
            lean, tla) always generate only the packages of the given file.

            --code-style chooses the layout of the generated text from the styles that the \
            template set offers (\(CodeStyleOptions.bundledStyleList())); the language genmodel \
            has none.

            \(UnsetFeatureOptions.discussion(reader: "the import transformation and the templates"))

            \(LetTypeMismatchOptions.discussion(reader: "the templates"))

            \(MTLSemanticsOptions.discussion(reader: "the templates"))

            \(ATLSemanticsOptions.discussion(reader: "a transformation given with --transformations"))

            \(SiblingRuleConflictOptions.discussion(reader: "the import transformation"))

            \(SubRulePrecedenceOptions.discussion(reader: "the import transformation"))

            \(AbstractRuleMatchingOptions.discussion(reader: "the import transformation"))

            \(AbstractLeafRulesOptions.discussion(reader: "the import transformation"))

            \(SourceEncodingOptions.discussion(reader: "a transformation given with --transformations, the templates and the modules they import"))

            \(OutputEncodingOptions.discussion(writer: "the generator model and of the generated files whose template names no charset"))

            \(SemanticsOptions.discussion())

            Bundled languages: \(availableLanguageList()). Verification targets: \
            \(verificationTargetList()). A directory that holds a template set and is given with \
            --template-path adds its language.

            Examples:
                # Create library.genmodel beside library.ecore
                swift-atl generate library.ecore --language genmodel --base-package org.example

                # Generate source files from an Ecore model
                swift-atl generate library.ecore --language java --base-package org.example \\
                  --output Generated/

                # Generate from an existing generator model with customised templates
                swift-atl generate library.genmodel --language java --template-path my-templates
            """
    )

    /// The Ecore model or generator model to generate from.
    @Argument(
        help: ArgumentHelp("The Ecore model or generator model", valueName: "model.ecore"),
        completion: .file(extensions: ["ecore", "genmodel"]))
    var inputModel: String

    /// A replacement for the bundled Ecore to generator model transformation.
    @Option(
        name: .long,
        help: "An ATL transformation file, or a directory with Ecore2GenModel.atl, that replaces the bundled one"
    )
    var transformations: String?

    /// The target language.
    @Option(
        name: .shortAndLong,
        help: "Target language: genmodel, or the name of a template set (see the discussion)")
    var language: String = TemplateSetConstants.genModelLanguage

    /// The output directory, or the generator model file for the language `genmodel`.
    @Option(
        name: .shortAndLong,
        help: "Output directory (default: Generated, or beside the model for the language genmodel)")
    var output: String?

    /// The base package of the root packages.
    @Option(
        name: .customLong(GenModelDefaultsOptions.OptionName.basePackage),
        help: "The base package of the root packages")
    var basePackage: String?

    /// The prefixes of packages, either `Name` or `package=Name`.
    @Option(
        name: .customLong(GenModelDefaultsOptions.OptionName.prefix),
        help: "A package prefix: Name for the root package, or package=Name for one package")
    var prefix: [String] = []

    /// The name of the model project.
    @Option(help: "The name of the model project")
    var modelProject: String?

    /// The plug-in identifier of the model project.
    @Option(name: .customLong("model-plugin-id"), help: "The plug-in identifier of the model project")
    var modelPluginID: String?

    /// The copyright text.
    @Option(help: "The copyright text")
    var copyright: String?

    /// The compliance level of the generated code.
    @Option(
        name: .customLong(GenModelDefaultsOptions.OptionName.jdkLevel),
        help: "The compliance level of the generated code, such as 17.0")
    var jdkLevel: String?

    /// The preset and the overrides of the generator model defaults.
    @OptionGroup(title: "Generator model defaults")
    var genModelDefaults: GenModelDefaultsOptions

    /// The code style of the generated text.
    @OptionGroup(title: "Code style")
    var codeStyle: CodeStyleOptions

    /// How the import transformation and the templates read features that a model does not set.
    @OptionGroup(title: "Evaluation")
    var unsetFeatureOptions: UnsetFeatureOptions

    /// How a typed let in the templates treats a value that does not conform to its declared type.
    @OptionGroup(title: "Evaluation")
    var letTypeMismatchOptions: LetTypeMismatchOptions

    /// The behaviours of the templates and their expressions.
    @OptionGroup(title: "Evaluation")
    var mtlSemanticsOptions: MTLSemanticsOptions

    /// The behaviours of the ATL source of the import transformation.
    @OptionGroup(title: "Evaluation")
    var atlSemanticsOptions: ATLSemanticsOptions

    /// What a source element that two sub-rules of the same rule of the import transformation
    /// both match gives.
    @OptionGroup(title: "Evaluation")
    var siblingRuleConflictOptions: SiblingRuleConflictOptions

    /// Which rule of the import transformation transforms a source element that a rule and a
    /// rule extending it both match.
    @OptionGroup(title: "Evaluation")
    var subRulePrecedenceOptions: SubRulePrecedenceOptions

    /// What a source element gives that an abstract rule of the import transformation matches but
    /// none of the rules extending it match.
    @OptionGroup(title: "Evaluation")
    var abstractRuleMatchingOptions: AbstractRuleMatchingOptions

    /// What a source element gives that an abstract rule of the import transformation matches when
    /// no rule extends it.
    @OptionGroup(title: "Evaluation")
    var abstractLeafRulesOptions: AbstractLeafRulesOptions

    /// The preset of the behaviours, standard or that of version 0.6.
    @OptionGroup(title: "Evaluation")
    var semanticsOptions: SemanticsOptions

    /// The character encoding of a transformation given with `--transformations`, of the
    /// templates and of the modules they import.
    @OptionGroup var encodingOptions: SourceEncodingOptions

    /// The character encoding of the generator model and of the generated files whose
    /// template names no charset.
    @OptionGroup var outputEncodingOptions: OutputEncodingOptions

    /// The files that stand for URIs, and whether documents that remote URIs name are read.
    @OptionGroup var referenceOptions: ReferenceResolutionOptions

    /// Whether code is generated for the packages of the Ecore files that the model refers to.
    @OptionGroup var referencedPackages: ReferencedPackagesOptions

    /// Directories whose template files replace the bundled templates.
    @Option(
        name: .customLong("template-path"),
        help: "A directory with template files that replace bundled templates (can be repeated)")
    var templatePaths: [String] = []

    /// Whether existing files are replaced.
    @Flag(name: .customLong("force-overwrite"), help: "Replace existing files without merging")
    var forceOverwrite: Bool = false

    /// Whether the generated text of existing files is written beside them.
    @Flag(help: "Write the generated text of existing files beside them as .<name>.new")
    var diff: Bool = false

    /// Whether the model directory of the generator model is part of the output location.
    @Flag(
        name: .customLong("model-directory"),
        help: "Write below the model directory of the generator model, such as <output>/project/src")
    var useModelDirectory: Bool = false

    /// Enable verbose output.
    @Flag(name: .shortAndLong, help: "Enable verbose output")
    var verbose: Bool = false

    /// The default output directory of the template languages.
    static let defaultOutputDirectory = "Generated"

    /// The code languages that are available without extra template paths, as text for the help.
    static func availableLanguageList(templatePaths: [URL] = []) -> String {
        languages(templatePaths: templatePaths).filter { !VerificationTarget.isTarget($0) }.joined(separator: ", ")
    }

    /// The verification targets that are available, as text for the help.
    static func verificationTargetList(templatePaths: [URL] = []) -> String {
        languages(templatePaths: templatePaths).filter(VerificationTarget.isTarget).joined(separator: ", ")
    }

    /// The languages that the command accepts.
    ///
    /// - Parameter templatePaths: The template directories to search in addition to the bundled ones.
    /// - Returns: The pseudo-language `genmodel` followed by the names of the template sets of
    ///   code languages, and then the names of the template sets of verification targets.
    static func languages(templatePaths: [URL] = []) -> [String] {
        let sets = TemplateSet.availableLanguages(templatePaths: templatePaths)
        return [TemplateSetConstants.genModelLanguage] + sets.filter { !VerificationTarget.isTarget($0) }
            + sets.filter(VerificationTarget.isTarget)
    }

    /// Executes the generate command.
    ///
    /// - Throws: ``ValidationError`` for unusable arguments, and `ExitCode.failure` after reporting
    ///   a failed generation.
    @MainActor
    func run() async throws {
        let settings = try semanticsOptions.settings()
        let inputURL = URL(fileURLWithPath: inputModel)
        let templateURLs = templatePaths.map { URL(fileURLWithPath: $0) }
        let available = Self.languages(templatePaths: templateURLs)
        guard available.contains(language) else {
            throw ValidationError(
                "Unsupported target language: \(language); available languages: "
                    + available.joined(separator: ", "))
        }
        guard FileManager.default.fileExists(atPath: inputModel) else {
            throw ValidationError("The model '\(inputModel)' does not exist")
        }
        if codeStyle.isGiven && language == TemplateSetConstants.genModelLanguage {
            throw ValidationError(
                "--code-style only applies to a language with a template set, not to \(language)")
        }
        if genModelDefaults.isGiven
            && inputURL.pathExtension.lowercased() != TemplateSetConstants.metamodelFileExtension
        {
            throw ValidationError(
                "The generator model defaults only apply to an Ecore model, but '\(inputModel)' is not one")
        }
        let bar = GenerationProgressBar(verbose: verbose)
        defer { bar.finish() }
        do {
            if language == TemplateSetConstants.genModelLanguage {
                try await createGenModel(from: inputURL, settings: settings, bar: bar)
            } else {
                try await generateCode(from: inputURL, templateURLs: templateURLs, settings: settings, bar: bar)
            }
        } catch let error as ValidationError {
            throw error
        } catch {
            bar.finish()
            StandardStreams.writeToStandardError("Code generation failed: \(error)\n")
            throw ExitCode.failure
        }
    }

    /// The options that the command line and the settings of a run give the import of an Ecore model.
    ///
    /// - Parameter settings: The preset, configuration file and container scope of the run.
    /// - Returns: The import options.
    /// - Throws: ``ValidationError`` if the transformation location does not exist.
    func importOptions(settings: SemanticsSettings) throws -> GenModelImportOptions {
        var atlOptions = atlSemanticsOptions.atlOptions(settings: settings)
        siblingRuleConflictOptions.apply(to: &atlOptions, settings: settings)
        subRulePrecedenceOptions.apply(to: &atlOptions, settings: settings)
        abstractRuleMatchingOptions.apply(to: &atlOptions, settings: settings)
        abstractLeafRulesOptions.apply(to: &atlOptions, settings: settings)
        var options = GenModelImportOptions(atlOptions: atlOptions)
        GenModelDefaultsOptions.applyProjectSettings(
            basePackage: basePackage, prefixes: prefix, complianceLevel: jdkLevel, settings: settings, to: &options)
        options.modelProject = modelProject
        options.modelPluginID = modelPluginID
        options.copyright = copyright
        genModelDefaults.apply(to: &options, settings: settings)
        unsetFeatureOptions.apply(to: &options, settings: settings)
        settings.apply(to: &options)
        if let transformations {
            guard FileManager.default.fileExists(atPath: transformations) else {
                throw ValidationError("The transformation '\(transformations)' does not exist")
            }
            options.transformation = URL(fileURLWithPath: transformations)
        }
        options.transformationEncoding = encodingOptions.encoding(settings: settings)
        options.outputEncoding = outputEncodingOptions.encoding(settings: settings)
        options.uriMap = referenceOptions.uriMap.uriMap
        referencedPackages.apply(to: &options)
        return options
    }

    /// Creates a generator model from an Ecore model.
    ///
    /// - Parameters:
    ///   - inputURL: The Ecore model.
    ///   - settings: The preset, configuration file and container scope of the run.
    ///   - bar: The progress bar that reports the import.
    private func createGenModel(from inputURL: URL, settings: SemanticsSettings, bar: GenerationProgressBar)
        async throws
    {
        guard inputURL.pathExtension.lowercased() == TemplateSetConstants.metamodelFileExtension else {
            throw ValidationError(
                "The language \(language) needs an Ecore model, but '\(inputModel)' is not one")
        }
        var options = try importOptions(settings: settings)
        options.output = output.map(genModelOutput(for:))
        let reporter = bar.reporter
        let result = try await GenerationPipeline.ecoreToGenModel(
            ecoreURLs: [inputURL], options: options,
            progress: { reporter(GenerationProgressUpdate(message: $0)) })
        bar.finish()
        FileDiagnosticReport.write(result.decodingWarnings)
        if verbose {
            print(
                "Packages: \(result.packageCount), classes: \(result.classCount), "
                    + "enumerations: \(result.enumCount), data types: \(result.dataTypeCount), "
                    + "features: \(result.featureCount), operations: \(result.operationCount)")
        }
        print("Wrote \(result.url.path)")
    }

    /// The generator model file that an output argument names.
    ///
    /// - Parameter path: A `.genmodel` file, or a directory that receives a file named after the model.
    /// - Returns: The file to write.
    private func genModelOutput(for path: String) -> URL {
        let url = URL(fileURLWithPath: path)
        if url.pathExtension.lowercased() == GenModelConstants.genModelFileExtension { return url }
        return url.appendingPathComponent(
            GenerationPipeline.defaultOutput(for: URL(fileURLWithPath: inputModel)).lastPathComponent)
    }

    /// Generates source files with a template set.
    ///
    /// - Parameters:
    ///   - inputURL: The generator model or Ecore model.
    ///   - templateURLs: The directories whose template files replace the bundled templates.
    ///   - settings: The preset, configuration file and container scope of the run.
    ///   - bar: The progress bar that reports the generation.
    private func generateCode(
        from inputURL: URL, templateURLs: [URL], settings: SemanticsSettings, bar: GenerationProgressBar
    ) async throws {
        var options = GenerationOptions(
            templatePaths: templateURLs, forceOverwrite: forceOverwrite, diff: diff,
            mtlOptions: settings.preset.mtlOptions)
        if useModelDirectory { options.includeSourceRoot = true }
        codeStyle.apply(to: &options, settings: settings)
        mtlSemanticsOptions.apply(to: &options, settings: settings)
        unsetFeatureOptions.apply(to: &options, settings: settings)
        letTypeMismatchOptions.apply(to: &options, settings: settings)
        settings.apply(to: &options)
        options.templateEncoding = encodingOptions.encoding(settings: settings)
        options.outputEncoding = outputEncodingOptions.encoding(settings: settings)
        let directory = URL(fileURLWithPath: output ?? Self.defaultOutputDirectory)
        if verbose {
            print("Generating \(language) code from: \(inputURL.path)")
            print("Output directory: \(directory.path)")
        }
        let result = try await GenerationPipeline.generate(
            inputURL: inputURL, language: language, outputDirectory: directory,
            importOptions: try importOptions(settings: settings), options: options, progress: bar.reporter)
        bar.finish()
        FileDiagnosticReport.write(result.decodingWarnings)
        GenerationWarningReport.write(result.warnings)
        let noun = result.files.count == 1 ? "file" : "files"
        print("Generated \(result.files.count) \(noun) in: \(result.outputDirectory.path)")
    }
}

extension GenerateCommand: ReferenceResolvingCommand {
    /// The options that decide where the documents that references name are read.
    ///
    /// They are the reference resolution options that the command declares, which give
    /// `--uri-map` and `--allow-remote`, so that the entry point of the tool runs the command
    /// with remote loading if its command line allows it.
    var referenceResolution: ReferenceResolutionOptions { referenceOptions }
}
