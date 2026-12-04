//
// ComposeCommand.swift
// swift-ecore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore
import Foundation
import ModellingCommandLine

/// Command for composing several metamodel files into one metamodel.
///
/// A metamodel family is often kept as small packages in separate files. The command loads
/// the files together, so that the references between them resolve, and writes one composed
/// metamodel: a single flat package, one package with the inputs as subpackages, or the
/// inputs as several roots of one file. A trace that relates the classifiers of the inputs to
/// the composed classifiers can be written as well, for the retype command.
///
/// The command takes the options that decide where referenced documents are read
/// (`--uri-map` and `--allow-remote`), as the other commands that read metamodels do.
struct ComposeCommand: AsyncParsableCommand, ReferenceResolvingCommand {
    /// The name, summary and help of the `compose` subcommand.
    ///
    /// The discussion names the options through ``CompositionVocabulary``, so that the help
    /// always matches the options that the command takes.
    static let configuration = CommandConfiguration(
        commandName: "compose",
        abstract: "Compose several metamodel files into one metamodel",
        discussion: """
            Loads two or more metamodels (.ecore or JSON) together, so that the references \
            between them resolve, and writes a composed metamodel. Every reference between the \
            inputs refers to the composed copies; references to other metamodels, such as the \
            data types of Ecore, stay as they are. Composing the same files with the same \
            options always writes the same bytes. The inputs refer to each other by file or by \
            namespace URI in any order; --\(URIMapOptions.optionName) names the file that \
            stands for any other URI. Without --\(RemoteLoadingOptions.optionName), documents \
            are read from the file system only: a reference to a namespace URI that no input \
            defines and that no mapping names stays unresolved and is never fetched from the \
            network. \(CompositionVocabulary.allowUnresolvedEffect)

            --\(CompositionVocabulary.modeOption) \(MetamodelCompositionMode.flatten.rawValue) \
            (the default) writes one package that holds the classifiers of every input and of \
            their subpackages, in input order. --\(CompositionVocabulary.modeOption) \
            \(MetamodelCompositionMode.nest.rawValue) writes one package with a copy of each \
            input as a subpackage. --\(CompositionVocabulary.modeOption) \
            \(MetamodelCompositionMode.multiRoot.rawValue) writes copies of the inputs as \
            several roots of one file. --\(CompositionVocabulary.nameOption), \
            --\(CompositionVocabulary.nsURIOption) and --\(CompositionVocabulary.nsPrefixOption) \
            give the package that the first two modes create.

            Two classifiers of one name in a flattened package, or two subpackages of one name, \
            are an error that lists every clash. --\(CompositionVocabulary.renamesOption) names \
            a JSON rename map that resolves clashes, such as \
            {"classifiers": [{"package": "http://example.org/shapes", "name": "Item", \
            "newName": "ShapeItem"}], "packages": [{"package": "http://example.org/shapes", \
            "name": "geometry"}]}; packages are renamed in the nest and multi-root modes only.

            --\(CompositionVocabulary.classifierOrderOption) names a text file with one composed \
            classifier name per line; a flattened package lists those classifiers first, in \
            that order, and the others after them in their default order. Empty lines and \
            lines that start with \(CompositionVocabulary.commentMarker) are ignored.

            A flattened package carries the annotations of the input packages, such as their \
            documentation, merged in input order. Two inputs that give the same detail \
            different values are an error, unless --\(CompositionVocabulary.annotationsFromOption) \
            names the namespace URI of the package whose values win, or \
            --\(CompositionVocabulary.packageAnnotationsOption) \(PackageAnnotationChoice.drop.rawValue) \
            leaves the annotations out.

            --\(CompositionVocabulary.traceOption) writes a JSON trace from each input \
            classifier to its composed classifier, which the retype command reads. \
            --\(CompositionVocabulary.originAnnotationsOption) records in each composed \
            classifier the namespace URI and name of its origin.

            \(SourceEncodingOptions.discussion(reader: "the metamodels that the command reads"))

            \(OutputEncodingOptions.discussion(writer: "the composed metamodel"))

            \(CompositionVocabulary.configurationDiscussion)
            """
    )

    /// The metamodel files to compose.
    ///
    /// They are loaded together, so their order decides only the order of the composed
    /// classifiers or packages; at least ``CompositionVocabulary/minimumInputs`` are required.
    @Argument(help: "The metamodels to compose (.ecore or .json), in composition order")
    var inputs: [String]

    /// The shape of the composed metamodel.
    ///
    /// One flat package (the default), one package with the inputs as subpackages, or the
    /// inputs as several roots of one file.
    @Option(
        name: .customLong(CompositionVocabulary.modeOption),
        help: "How the packages are composed: \(MetamodelCompositionMode.allCases.map(\.rawValue).joined(separator: ", "))")
    var mode: MetamodelCompositionMode = .flatten

    /// The name of the composed package.
    ///
    /// The flatten and nest modes require it; the multi-root mode creates no package and
    /// ignores it.
    @Option(
        name: .customLong(CompositionVocabulary.nameOption),
        help: "The name of the composed package (flatten and nest)")
    var name: String = ""

    /// The namespace URI of the composed package.
    ///
    /// The flatten mode requires it; the multi-root mode ignores it.
    @Option(
        name: .customLong(CompositionVocabulary.nsURIOption),
        help: ArgumentHelp("The namespace URI of the composed package (flatten and nest)", valueName: "uri"))
    var nsURI: String = ""

    /// The namespace prefix of the composed package.
    ///
    /// Without it, the prefix is the ``name`` of the package.
    @Option(
        name: .customLong(CompositionVocabulary.nsPrefixOption),
        help: ArgumentHelp(
            "The namespace prefix of the composed package (default: its name)", valueName: "prefix"))
    var nsPrefix: String?

    /// The file to write the composed metamodel to.
    ///
    /// Its extension chooses the format, one of ``outputFormats``.
    @Option(name: .shortAndLong, help: "The composed metamodel file to write (.ecore or .json)")
    var output: String

    /// The rename map.
    ///
    /// A JSON document in the form of `CompositionRenames`, which resolves name clashes.
    @Option(
        name: .customLong(CompositionVocabulary.renamesOption),
        help: ArgumentHelp("A JSON file of new names for classifiers and packages", valueName: "file"))
    var renames: String?

    /// The classifier order file.
    ///
    /// A text file with one composed classifier name per line (see ``classifierNames(at:)``).
    @Option(
        name: .customLong(CompositionVocabulary.classifierOrderOption),
        help: ArgumentHelp(
            "A text file with one composed classifier name per line, giving the order of a flattened package",
            valueName: "file"))
    var classifierOrder: String?

    /// What happens to the annotations of the input packages.
    ///
    /// Only a flattened composition merges or drops them.
    @Option(
        name: .customLong(CompositionVocabulary.packageAnnotationsOption),
        help: ArgumentHelp(
            "What a flattened package does with the annotations of the inputs: "
                + PackageAnnotationChoice.allCases.map(\.rawValue).joined(separator: " or ")))
    var packageAnnotations: PackageAnnotationChoice = .merge

    /// The package whose annotations win a clash.
    ///
    /// It is the namespace URI of an input package; it cannot be combined with dropping the
    /// annotations.
    @Option(
        name: .customLong(CompositionVocabulary.annotationsFromOption),
        help: ArgumentHelp(
            "The namespace URI of the input package whose annotation values win a clash", valueName: "uri"))
    var annotationsFrom: String?

    /// The trace file.
    ///
    /// The JSON form of the trace of the composition, which the retype command reads.
    @Option(
        name: .customLong(CompositionVocabulary.traceOption),
        help: ArgumentHelp("A JSON file to write the trace from input to composed classifiers to", valueName: "file"))
    var trace: String?

    /// Whether composed classifiers record their origin.
    ///
    /// Each composed classifier then carries an annotation with the namespace URI and name of
    /// the classifier it was copied from.
    @Flag(
        name: .customLong(CompositionVocabulary.originAnnotationsOption),
        help: "Record the namespace URI and name of its origin in each composed classifier")
    var originAnnotations = false

    /// Whether existing files are replaced.
    ///
    /// Without it, an existing output or trace file stops the command before anything is read.
    @Flag(help: "Overwrite the output and trace files if they exist")
    var force = false

    /// Whether unresolved references of the inputs to files or to other inputs are accepted.
    ///
    /// They are reported as warnings either way (see
    /// ``CompositionVocabulary/allowUnresolvedEffect``).
    @Flag(
        name: .customLong(CompositionVocabulary.allowUnresolvedOption),
        help: "Compose inputs whose references to files or to other inputs cannot all be resolved")
    var allowUnresolved = false

    /// Enable verbose output.
    ///
    /// The command then reports the number of packages and classifiers that it composes.
    @Flag(name: .shortAndLong, help: "Enable verbose output")
    var verbose = false

    /// The character encoding of the metamodels in text formats.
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

    /// The files that stand for URIs to which the inputs refer, and whether remote documents
    /// are read.
    ///
    /// The mappings of `--uri-map` are applied when the inputs are loaded; `--allow-remote`
    /// takes effect for the run of the command.
    @OptionGroup var referenceResolution: ReferenceResolutionOptions

    /// Checks that enough inputs are given and that the annotation options agree.
    ///
    /// The argument parser calls it before ``run()``, so nothing is read when it fails.
    ///
    /// - Throws: A validation error of the argument parser if fewer than two inputs are given,
    ///   or annotations are both dropped and preferred.
    func validate() throws {
        guard inputs.count >= CompositionVocabulary.minimumInputs else {
            throw ArgumentParser.ValidationError(
                "Give at least \(CompositionVocabulary.minimumInputs) metamodel files to compose")
        }
        if packageAnnotations == .drop, annotationsFrom != nil {
            throw ArgumentParser.ValidationError(
                "--\(CompositionVocabulary.annotationsFromOption) cannot be combined with "
                    + "--\(CompositionVocabulary.packageAnnotationsOption) \(PackageAnnotationChoice.drop.rawValue)")
        }
    }

    /// Executes the compose command.
    ///
    /// Loads the inputs into one resource set, composes them and writes the composed
    /// metamodel and, if asked for, the trace.
    ///
    /// - Throws: ``CompositionCommandError`` if a file is missing, cannot be read or would be
    ///   overwritten, the output format cannot hold a metamodel, or an input refers to what
    ///   cannot be resolved without `--allow-unresolved`; `MetamodelCompositionError`
    ///   if the inputs cannot be composed; ``ModellingConfigurationError`` if the configuration
    ///   file cannot be read or is not valid; `OutputFileError` if the encoding of the output
    ///   cannot hold one of its characters; or the error of the loader or the file system.
    func run() async throws {
        try CompositionFiles.checkInputs(inputs)
        try CompositionFiles.checkOutput(output, force: force)
        try CompositionFiles.checkOutput(trace, force: force)
        let outputURL = URL(fileURLWithPath: output)
        let format = try Self.metamodelFormat(of: outputURL)
        let settings = try configurationOptions.settings()
        let options = try compositionOptions()

        var loadOptions = EcoreLoadOptions(textEncoding: encodingOptions.encoding(settings: settings))
        referenceResolution.apply(to: &loadOptions)
        let resourceSet = ResourceSet()
        let packages = try await CompositionFiles.loadMetamodels(
            inputs, into: resourceSet, options: loadOptions, allowsUnresolvedReferences: allowUnresolved)
        if verbose { print("Composing \(packages.count) package(s) in \(mode.rawValue) mode") }
        let composition = try MetamodelComposer.compose(packages, options: options)
        withExtendedLifetime(resourceSet) {}

        let encoding = outputEncodingOptions.encoding(settings: settings)
        let text = format == .json
            ? JSONSerializer().serialize(composition.packages, relativeTo: outputURL)
            : XMISerializer().serialize(composition.packages, relativeTo: outputURL)
        try OutputFile.write(text, to: output, encoding: encoding, kind: format == .json ? .json : .xml)
        print(CompositionVocabulary.writtenConfirmation + output)
        if let trace {
            try composition.trace.encoded().write(to: URL(fileURLWithPath: trace))
            print(CompositionVocabulary.writtenConfirmation + trace)
        }
        if verbose {
            print("Composed \(composition.trace.entries.count) classifier(s) into \(composition.packages.count) root package(s)")
        }
    }

    /// The options of the composition, from the command line and the files it names.
    ///
    /// `--annotations-from` takes precedence over `--package-annotations`, which
    /// ``validate()`` makes sure cannot drop the annotations at the same time.
    ///
    /// - Returns: The options.
    /// - Throws: ``CompositionCommandError`` if the rename map or the classifier order file is
    ///   missing or cannot be read.
    private func compositionOptions() throws -> MetamodelCompositionOptions {
        let policy: PackageAnnotationPolicy
        if let annotationsFrom {
            policy = .prefer(annotationsFrom)
        } else {
            policy = packageAnnotations == .drop ? .drop : .merge
        }
        return MetamodelCompositionOptions(
            mode: mode, name: name, nsURI: nsURI, nsPrefix: nsPrefix ?? name,
            renames: try renames.map {
                try CompositionFiles.decode(CompositionRenames.self, from: $0, kind: CompositionVocabulary.renameMapKind)
            } ?? CompositionRenames(),
            addsOriginAnnotations: originAnnotations,
            classifierOrder: try classifierOrder.map(Self.classifierNames(at:)) ?? [],
            packageAnnotations: policy)
    }

    /// Reads the classifier names of a classifier order file.
    ///
    /// The file is read as UTF-8. Surrounding white space is removed from each line, and
    /// empty lines and lines that start with ``CompositionVocabulary/commentMarker`` are left
    /// out.
    ///
    /// - Parameter path: The path of the file.
    /// - Returns: The names, one for each line that is neither empty nor a comment.
    /// - Throws: ``CompositionCommandError`` if the file is missing or is not text.
    static func classifierNames(at path: String) throws -> [String] {
        try CompositionFiles.checkInputs([path])
        let text: String
        do {
            text = try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            throw CompositionCommandError.unreadableFile(
                path, kind: CompositionVocabulary.classifierOrderKind, reason: error.localizedDescription)
        }
        return text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix(CompositionVocabulary.commentMarker) }
    }

    /// The metamodel formats in which the composed metamodel can be written.
    ///
    /// The extension of the output file must name one of them.
    static let outputFormats: [ModelFormat] = [.ecore, .json]

    /// The format of the composed metamodel, from the extension of the output file.
    ///
    /// The extension is compared without regard to case.
    ///
    /// - Parameter url: The location of the output file.
    /// - Returns: ``ModelFormat/ecore`` or ``ModelFormat/json``.
    /// - Throws: ``CompositionCommandError/unsupportedMetamodelOutput(_:_:)`` for any other
    ///   extension.
    static func metamodelFormat(of url: URL) throws -> ModelFormat {
        guard let format = ModelFormat(fileExtension: url.pathExtension.lowercased()), outputFormats.contains(format)
        else {
            throw CompositionCommandError.unsupportedMetamodelOutput(url.path, outputFormats.map(\.rawValue))
        }
        return format
    }
}
