//
// GenModelCommand.swift
// swift-ecore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import Foundation
import ModellingCommandLine
import ModellingGenerators

/// Command for creating a generator model from Ecore models.
///
/// The genmodel command imports one or more Ecore models into a `.genmodel` file with the
/// settings that the Eclipse Ecore importer gives a freshly imported model. An existing
/// generator model can be reloaded, which keeps its settings while the structure follows the
/// current Ecore models. The defaults of operation reflection, the root class and import
/// organising follow the headless Eclipse generator unless ``GenModelDefaultsOptions`` say otherwise.
struct GenModelCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "genmodel",
        abstract: "Create a generator model (.genmodel) from Ecore models",
        discussion: """
            The generator model is written beside the first Ecore model, named after it, unless \
            --output says otherwise. The model project is the --model-project option if given; \
            otherwise it is the parent directory of an Ecore model that lives in a directory \
            named 'model' (the Eclipse layout <project>/model/<name>.ecore), and the name of the \
            root package in any other case.

            Use --prefix Name to set the prefix of the root package, or --prefix package=Name to \
            set the prefix of one package; the option can be repeated.

            With --reload, the settings of the existing generator model are kept. Options that are \
            given explicitly override the existing settings. Elements are matched by name.

            Operation reflection, the root class and import organising are left at the defaults of \
            the generator metamodel, as the headless Eclipse generator does. --defaults wizard \
            gives the settings of the interactive Eclipse wizard instead (operation reflection and \
            import organising on, and a root class with a container), and --root-extends-class, \
            --operation-reflection and --import-organizing (or their --no- forms) override single \
            settings of either preset.

            \(UnsetFeatureOptions.discussion(reader: "the rules of the import transformation"))

            \(OutputEncodingOptions.discussion(writer: OutputEncodingVocabulary.genModel))

            \(SemanticsOptions.discussion())

            \(ConfigurationFileOptions.discussion(keys: ConfigurationVocabulary.genModelKeys))
            """
    )

    /// The Ecore models to import.
    @Argument(
        help: ArgumentHelp(
            "The Ecore models to import; the first one names the output", valueName: "model.ecore"),
        completion: .file(extensions: ["ecore"]))
    var models: [String]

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

    /// The source directory of the model project.
    @Option(help: "The source directory of the model project, such as /project/src")
    var modelDirectory: String?

    /// The copyright text.
    @Option(help: "The copyright text")
    var copyright: String?

    /// The compliance level of the generated code.
    @Option(
        name: .customLong(GenModelDefaultsOptions.OptionName.jdkLevel),
        help: "The compliance level of the generated code, such as 17.0")
    var jdkLevel: String?

    /// The existing generator model whose settings are kept.
    @Option(help: "An existing generator model whose settings are kept")
    var reload: String?

    /// The generator model to write.
    @Option(name: .shortAndLong, help: "The generator model to write")
    var output: String?

    /// The preset and the overrides of the generator model defaults.
    @OptionGroup(title: "Generator model defaults")
    var genModelDefaults: GenModelDefaultsOptions

    /// How the rules of the import transformation read features that a model does not set.
    @OptionGroup(title: "Evaluation")
    var unsetFeatureOptions: UnsetFeatureOptions

    /// The preset of the behaviours, standard or that of version 0.6, the container scope and
    /// the configuration file.
    @OptionGroup(title: "Evaluation")
    var semanticsOptions: SemanticsOptions

    /// The character encoding of the generator model.
    @OptionGroup var outputEncodingOptions: OutputEncodingOptions

    /// The files that stand for URIs, and whether documents that remote URIs name are read.
    @OptionGroup var referenceOptions: ReferenceResolutionOptions

    /// Enable verbose output.
    @Flag(name: .shortAndLong, help: "Enable verbose output")
    var verbose: Bool = false

    /// Executes the genmodel command.
    ///
    /// - Throws: ``GenerationError`` if a model is missing or unreadable, the import fails,
    ///   or the output cannot be written.
    ///   Also ``ModellingConfigurationError`` if the configuration file cannot be read or is not valid,
    ///   and `ModellingSemanticsError` if the environment variable names no preset.
    @MainActor
    func run() async throws {
        let options = importOptions(settings: try semanticsOptions.settings())
        let result: GenModelResult
        if verbose {
            result = try await GenerationPipeline.ecoreToGenModel(
                ecoreURLs: models.map { URL(fileURLWithPath: $0) }, options: options,
                progress: { print($0) })
        } else {
            result = try await GenerationPipeline.ecoreToGenModel(
                ecoreURLs: models.map { URL(fileURLWithPath: $0) }, options: options)
        }
        if verbose {
            print(
                "Packages: \(result.packageCount), classes: \(result.classCount), "
                    + "enumerations: \(result.enumCount), data types: \(result.dataTypeCount), "
                    + "features: \(result.featureCount), operations: \(result.operationCount)")
        }
        print("Wrote \(result.url.path)")
    }

    /// Converts the command line to import options.
    ///
    /// An option that the command line leaves open takes the value of its key in the
    /// configuration file of the settings, else its default. The preset of the settings gives
    /// the behaviours of the import transformation, and the settings its container scope.
    ///
    /// - Parameter settings: The settings of the run, whose configuration file is consulted
    ///   (default: none).
    /// - Returns: The options that the command line and the configuration file describe.
    func importOptions(settings: SemanticsSettings = SemanticsSettings()) -> GenModelImportOptions {
        var options = GenModelImportOptions(atlOptions: settings.preset.atlOptions)
        GenModelDefaultsOptions.applyProjectSettings(
            basePackage: basePackage, prefixes: prefix, complianceLevel: jdkLevel, settings: settings, to: &options)
        options.modelProject = modelProject
        options.modelPluginID = modelPluginID
        options.modelDirectory = modelDirectory
        options.copyright = copyright
        options.reload = reload.map { URL(fileURLWithPath: $0) }
        options.output = output.map { URL(fileURLWithPath: $0) }
        genModelDefaults.apply(to: &options, settings: settings)
        unsetFeatureOptions.apply(to: &options, settings: settings)
        options.outputEncoding = outputEncodingOptions.encoding(settings: settings)
        options.uriMap = referenceOptions.uriMap.uriMap
        settings.apply(to: &options)
        return options
    }
}

extension GenModelCommand: ReferenceResolvingCommand {
    /// The options that decide where the documents that references name are read.
    ///
    /// They are the reference resolution options that the command declares, which give
    /// `--uri-map` and `--allow-remote`, so that the entry point of the tool runs the command
    /// with remote loading if its command line allows it.
    var referenceResolution: ReferenceResolutionOptions { referenceOptions }
}
