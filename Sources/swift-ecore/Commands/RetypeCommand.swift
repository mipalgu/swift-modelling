//
// RetypeCommand.swift
// swift-ecore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore
import Foundation
import ModellingCommandLine

/// Command for converting a model between the modular and the composed form of a metamodel.
///
/// A model whose objects conform to the packages of a metamodel family does not conform to
/// the metamodel that the compose command made from them, and the other way round. The
/// command follows the trace of the composition to give each object the corresponding class
/// of the other form, keeping containment, references, order, values and identifiers.
///
/// The command takes the options that decide where referenced documents are read
/// (`--uri-map` and `--allow-remote`), as the other commands that read metamodels do.
struct RetypeCommand: AsyncParsableCommand, ReferenceResolvingCommand {
    /// The name, summary and help of the `retype` subcommand.
    ///
    /// The discussion names the options through ``CompositionVocabulary``, so that the help
    /// always matches the options that the command takes.
    static let configuration = CommandConfiguration(
        commandName: "retype",
        abstract: "Convert a model between the modular and the composed form of a metamodel",
        discussion: """
            Reads a model with the metamodels given with \
            --\(CompositionVocabulary.sourceMetamodelOption) and writes an equivalent model \
            whose objects are instances of the metamodels given with \
            --\(CompositionVocabulary.targetMetamodelOption). --\(CompositionVocabulary.traceOption) \
            names the trace that the compose command wrote, and \
            --\(CompositionVocabulary.directionOption) \(RetypingDirection.toComposed.rawValue) \
            converts a model of the input metamodels of the composition into a model of the \
            composed metamodel, while \(RetypingDirection.toModular.rawValue) converts back. \
            Each metamodel option can be given several times; the metamodels of one side are \
            loaded together, in any order, so that the references between them resolve, and \
            --\(URIMapOptions.optionName) names the file that stands for any other URI to which \
            they refer. \(CompositionVocabulary.allowUnresolvedEffect)

            Features are matched by name, and enumeration literals by name. Containment, \
            cross-references, the order of objects and values, attribute values and \
            identifiers are kept, so converting a model to the composed form and back gives an \
            equal model. An object of a class that the trace does not cover is an error that \
            names the object and its class.

            The formats of the model and of the output follow from their extensions and \
            contents. Without --\(RemoteLoadingOptions.optionName), documents are read from the \
            file system only, never from the network.

            \(SourceEncodingOptions.discussion(reader: "the model and metamodels that the command reads"))

            \(OutputEncodingOptions.discussion(writer: "the retyped model"))

            \(CompositionVocabulary.configurationDiscussion)
            """
    )

    /// The model to retype.
    ///
    /// It is read with the metamodels of ``sourceMetamodels``.
    @Argument(help: "The model to retype (.xmi or .json)")
    var modelPath: String

    /// The trace of the composition.
    ///
    /// The JSON file that the compose command wrote with `--trace`.
    @Option(
        name: .customLong(CompositionVocabulary.traceOption),
        help: ArgumentHelp("The JSON trace that the compose command wrote", valueName: "file"))
    var trace: String

    /// The direction of the conversion.
    ///
    /// It decides whether each class is looked up as a source or as a composed classifier of
    /// the trace.
    @Option(
        name: .customLong(CompositionVocabulary.directionOption),
        help: "The form to convert to: \(RetypingDirection.allCases.map(\.rawValue).joined(separator: " or "))")
    var direction: RetypingDirection

    /// The metamodels of the model.
    ///
    /// They are loaded together into one resource set, whatever their order.
    @Option(
        name: .customLong(CompositionVocabulary.sourceMetamodelOption),
        help: ArgumentHelp(
            "A metamodel of the model that is read (can be specified multiple times)", valueName: "file"))
    var sourceMetamodels: [String] = []

    /// The metamodels of the retyped model.
    ///
    /// They are loaded together into a resource set of their own, which receives the
    /// retyped model.
    @Option(
        name: .customLong(CompositionVocabulary.targetMetamodelOption),
        help: ArgumentHelp(
            "A metamodel of the model that is written (can be specified multiple times)", valueName: "file"))
    var targetMetamodels: [String] = []

    /// The file to write the retyped model to.
    ///
    /// Its extension chooses the format, and the retyped model takes its URI.
    @Option(name: .shortAndLong, help: "The model file to write (.xmi or .json)")
    var output: String

    /// Whether an existing file is replaced.
    ///
    /// Without it, an existing output file stops the command before anything is read.
    @Flag(help: "Overwrite output file if it exists")
    var force = false

    /// Whether unresolved references of the metamodels to files or to other metamodels are accepted.
    ///
    /// They are reported as warnings either way (see
    /// ``CompositionVocabulary/allowUnresolvedEffect``).
    @Flag(
        name: .customLong(CompositionVocabulary.allowUnresolvedOption),
        help: "Retype with metamodels whose references to files or to each other cannot all be resolved")
    var allowUnresolved = false

    /// Enable verbose output.
    ///
    /// The command then reports the direction and the number of objects that it retypes.
    @Flag(name: .shortAndLong, help: "Enable verbose output")
    var verbose = false

    /// The character encoding of the documents in text formats.
    ///
    /// Without it, the encoding is taken from the configuration file, or else detected.
    @OptionGroup var encodingOptions: SourceEncodingOptions

    /// The configuration file whose keys give the options that the command line leaves open.
    ///
    /// The command honours the keys of ``CompositionVocabulary/configurationKeys``.
    @OptionGroup var configurationOptions: ConfigurationFileOptions

    /// The character encoding of the files that the command writes.
    ///
    /// Without it, the encoding is taken from the configuration file, or else is the default
    /// of the tools.
    @OptionGroup var outputEncodingOptions: OutputEncodingOptions

    /// The files that stand for URIs to which the metamodels and the model refer, and whether
    /// remote documents are read.
    ///
    /// The mappings of `--uri-map` are applied when the metamodels and the model are loaded;
    /// `--allow-remote` takes effect for the run of the command.
    @OptionGroup var referenceResolution: ReferenceResolutionOptions

    /// Checks that the metamodels of both sides are given.
    ///
    /// The argument parser calls it before ``run()``, so nothing is read when it fails.
    ///
    /// - Throws: A validation error of the argument parser if a side has no metamodel.
    func validate() throws {
        for (metamodels, option) in [
            (sourceMetamodels, CompositionVocabulary.sourceMetamodelOption),
            (targetMetamodels, CompositionVocabulary.targetMetamodelOption),
        ] where metamodels.isEmpty {
            throw ArgumentParser.ValidationError(CompositionCommandError.missingMetamodels(option).errorDescription ?? option)
        }
    }

    /// Executes the retype command.
    ///
    /// Loads the metamodels of both sides, the model and the trace, retypes the model and
    /// writes it.
    ///
    /// - Throws: ``CompositionCommandError`` if a file is missing, cannot be read or would be
    ///   overwritten, or a metamodel refers to what cannot be resolved without
    ///   `--allow-unresolved`; `ModelRetypingError` if an object cannot be retyped;
    ///   ``ModellingConfigurationError`` if the configuration file cannot be read or is not
    ///   valid; `OutputFileError` if the encoding of the output cannot hold one of its
    ///   characters; or the error of the loader, the serialiser or the file system.
    func run() async throws {
        try CompositionFiles.checkInputs([modelPath] + sourceMetamodels + targetMetamodels)
        try CompositionFiles.checkOutput(output, force: force)
        let settings = try configurationOptions.settings()
        var loadOptions = EcoreLoadOptions(textEncoding: encodingOptions.encoding(settings: settings))
        referenceResolution.apply(to: &loadOptions)
        let composition = try CompositionFiles.decode(
            CompositionTrace.self, from: trace, kind: CompositionVocabulary.traceKind)

        let sourceSet = ResourceSet()
        let sources = try await CompositionFiles.loadMetamodels(
            sourceMetamodels, into: sourceSet, options: loadOptions, allowsUnresolvedReferences: allowUnresolved)
        let targetSet = ResourceSet()
        let targets = try await CompositionFiles.loadMetamodels(
            targetMetamodels, into: targetSet, options: loadOptions, allowsUnresolvedReferences: allowUnresolved)
        let loaded = try await ModelIO.load(
            url: URL(fileURLWithPath: modelPath), resourceSet: sourceSet,
            options: ModelIO.LoadOptions(ecoreLoadOptions: loadOptions))
        try DocumentError.report(await loaded.resource.loadDiagnostics, file: modelPath)
        if verbose { print("Retyping \(modelPath) \(direction.rawValue)") }

        let outputURL = URL(fileURLWithPath: output)
        let retyped = try await ModelRetyper.retype(
            loaded.resource, using: composition, direction: direction, from: sources, to: targets, in: targetSet,
            uri: outputURL.absoluteString)
        let diagnostics = try await OutputFile.save(
            retyped, to: outputURL, encoding: outputEncodingOptions.encoding(settings: settings))
        withExtendedLifetime((sourceSet, targetSet)) {}
        ConversionWarningReport.write(diagnostics, metamodelGiven: true)
        if verbose { print("Retyped \(await retyped.getAllObjects().count) object(s)") }
        print(CompositionVocabulary.writtenConfirmation + output)
    }
}
