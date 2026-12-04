//
// CompositionVocabulary.swift
// swift-ecore
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore
import EMFBase
import Foundation
import ModellingCommandLine

// MARK: - Vocabulary

/// The option names, values and messages of the compose and retype commands.
enum CompositionVocabulary {
    /// The long name of the option that chooses the composition mode.
    static let modeOption = "mode"

    /// The long name of the option that names the composed package.
    static let nameOption = "name"

    /// The long name of the option that gives the namespace URI of the composed package.
    static let nsURIOption = "ns-uri"

    /// The long name of the option that gives the namespace prefix of the composed package.
    static let nsPrefixOption = "ns-prefix"

    /// The long name of the option that names the rename map.
    static let renamesOption = "renames"

    /// The long name of the option that names the classifier order file.
    static let classifierOrderOption = "classifier-order"

    /// The long name of the option that chooses what happens to package annotations.
    static let packageAnnotationsOption = "package-annotations"

    /// The long name of the option that names the package whose annotations win a clash.
    static let annotationsFromOption = "annotations-from"

    /// The long name of the option that names the trace file.
    static let traceOption = "trace"

    /// The long name of the flag that adds origin annotations.
    static let originAnnotationsOption = "origin-annotations"

    /// The long name of the option that chooses the direction of a retyping.
    static let directionOption = "direction"

    /// The long name of the option that names a metamodel of the model that is retyped.
    static let sourceMetamodelOption = "source-metamodel"

    /// The long name of the option that names a metamodel of the retyped model.
    static let targetMetamodelOption = "target-metamodel"

    /// The long name of the flag that accepts input metamodels with unresolved references.
    static let allowUnresolvedOption = "allow-unresolved"

    /// Which unresolved references stop a command and which are only reported, as sentences
    /// for the help.
    static let allowUnresolvedEffect = """
        The warnings of reading the input metamodels, and of every file that they refer to, \
        are written to standard error as lines that start with "warning: " and the file. A \
        reference of an input metamodel to a file, such as \
        missing.ecore#//Gone, or to the namespace URI of another input, such as \
        http://example.org/base#//Missing while the metamodel of that namespace is an input, \
        that cannot be resolved is an error that names every such reference, unless \
        --\(allowUnresolvedOption) is given. A reference to any other URI, such as the \
        namespace URI of a metamodel that is not among the inputs and that no mapping names, \
        or a remote document that is not read, is only reported as a warning, as are the \
        unresolved references of the files that the inputs refer to.
        """

    /// The least number of metamodel files that a composition takes.
    static let minimumInputs = 2

    /// The text that marks a comment line of a classifier order file.
    static let commentMarker = "#"

    /// What a rename map file holds, for the error of a file that cannot be read.
    static let renameMapKind = "a rename map"

    /// What a classifier order file holds, for the error of a file that cannot be read.
    static let classifierOrderKind = "a classifier order"

    /// What a trace file holds, for the error of a file that cannot be read.
    static let traceKind = "a composition trace"

    /// The words before the path of a file that a command has written.
    static let writtenConfirmation = "Written: "

    /// The keys of the configuration file that the compose and retype commands honour.
    static let configurationKeys = [SourceEncodingOptions.optionName, OutputEncodingOptions.optionName]

    /// The paragraph on the configuration file of the compose and retype commands.
    static let configurationDiscussion = ConfigurationFileOptions.discussion(keys: configurationKeys)
}

// MARK: - Option values

extension MetamodelCompositionMode: @retroactive ExpressibleByArgument {}

extension RetypingDirection: @retroactive ExpressibleByArgument {}

/// What a flattened composition does with the annotations of the input packages, as named
/// on the command line.
enum PackageAnnotationChoice: String, CaseIterable, ExpressibleByArgument, Sendable {
    /// Merges the annotations; a clash is an error unless a package is preferred.
    case merge

    /// Leaves the annotations of the input packages out.
    case drop
}

// MARK: - Errors

/// Errors of the compose and retype commands.
enum CompositionCommandError: Error, LocalizedError, Equatable {
    /// An input file was not found.
    ///
    /// The associated value is the path as given. The files are checked before any is read.
    case fileNotFound(String)

    /// The output file already exists.
    ///
    /// The associated value is the path as given; `--force` replaces the file instead.
    case outputExists(String)

    /// The output file has an extension that names no metamodel format that can be written.
    ///
    /// The associated values are the path and the formats that can be written.
    case unsupportedMetamodelOutput(String, [String])

    /// A file that the command reads is not well formed.
    ///
    /// The associated values are the path, what the file should hold and the reason.
    case unreadableFile(String, kind: String, reason: String)

    /// The input files hold no package.
    ///
    /// The associated value is the list of paths.
    case noPackages([String])

    /// A side of a retyping has no metamodel.
    ///
    /// The associated value is the option that names the metamodels of the side.
    case missingMetamodels(String)

    /// Input metamodels hold references to files, or to the namespace URIs of other inputs,
    /// that cannot be resolved.
    ///
    /// The associated value lists the targets of the references, in the order of the inputs.
    case unresolvedReferences([String])

    /// A localised description of the error.
    ///
    /// The tool prints it after `Error: ` when the error stops a command.
    var errorDescription: String? {
        switch self {
        case .fileNotFound(let path):
            return "File not found: \(path)"
        case .outputExists(let path):
            return "Output file already exists: \(path) (use --force to overwrite)"
        case .unsupportedMetamodelOutput(let path, let formats):
            return "Cannot write a metamodel to \(path): use the extension of one of " + formats.joined(separator: ", ")
        case .unreadableFile(let path, let kind, let reason):
            return "Cannot read \(path) as \(kind): \(reason)"
        case .noPackages(let paths):
            return "No package found in " + paths.joined(separator: ", ")
        case .missingMetamodels(let option):
            return "Give at least one metamodel with --\(option)"
        case .unresolvedReferences(let targets):
            return "The input metamodels refer to what cannot be resolved: "
                + DocumentLocation.redactingUserInformation(in: targets.joined(separator: ", "))
                + " (give --\(CompositionVocabulary.allowUnresolvedOption) to accept it)"
        }
    }
}

// MARK: - Shared steps

/// The steps that the compose and retype commands share.
enum CompositionFiles {
    /// Checks that input files exist.
    ///
    /// - Parameter paths: The paths of the input files.
    /// - Throws: ``CompositionCommandError/fileNotFound(_:)`` for the first missing file.
    static func checkInputs(_ paths: [String]) throws {
        if let missing = paths.first(where: { !FileManager.default.fileExists(atPath: $0) }) {
            throw CompositionCommandError.fileNotFound(missing)
        }
    }

    /// Checks that an output file may be written.
    ///
    /// - Parameters:
    ///   - path: The path of the output file.
    ///   - force: Whether an existing file is replaced.
    /// - Throws: ``CompositionCommandError/outputExists(_:)`` if the file exists and `force`
    ///   is not set.
    static func checkOutput(_ path: String?, force: Bool) throws {
        guard let path, !force, FileManager.default.fileExists(atPath: path) else { return }
        throw CompositionCommandError.outputExists(path)
    }

    /// Loads metamodel files into one resource set, so that references between them resolve.
    ///
    /// The files are loaded together whatever their order: a reference by namespace URI from
    /// one file to another resolves (see `ModelIO.registerMetamodels(at:in:options:registry:)`),
    /// and the `EcoreLoadOptions/uriMap` of the options names the documents of other URIs.
    /// Unless remote loading is in effect for the run, the resource set reads files only, so a
    /// reference to a namespace URI that no file defines is never fetched from the network.
    ///
    /// The diagnostics of reading every document of the resource set, such as a reference that
    /// cannot be resolved, are written as the other commands write them: first those of the
    /// files, in order, each named by its path as given, then those of the documents that the
    /// files pulled in, in the order in which they were loaded, each named by the path or URI
    /// from which it was read.
    /// A reference of one of the files to a document in the file system, or to the namespace
    /// URI of a package of the files, that cannot be resolved is an error unless
    /// `allowsUnresolvedReferences` is set; a reference to any other URI, and every
    /// unresolved reference of a document that the files pulled in, is only reported.
    ///
    /// - Parameters:
    ///   - paths: The paths of the metamodel files, in order.
    ///   - resourceSet: The resource set that receives the metamodels.
    ///   - options: The options with which the files are read.
    ///   - allowsUnresolvedReferences: Whether a reference to a file or to another input that
    ///     cannot be resolved is accepted.
    ///   - diagnosticOutput: The writer that receives the report of the diagnostics of reading
    ///     the files (standard error by default).
    /// - Returns: The root packages of the files, in order.
    /// - Throws: ``CompositionCommandError/noPackages(_:)`` if the files hold no package,
    ///   ``CompositionCommandError/unresolvedReferences(_:)`` for references that cannot be
    ///   resolved and are not accepted, or the error of the loader.
    static func loadMetamodels(
        _ paths: [String], into resourceSet: ResourceSet, options: EcoreLoadOptions,
        allowsUnresolvedReferences: Bool,
        diagnosticOutput: (String) -> Void = FileDiagnosticReport.writeToStandardError
    ) async throws -> [EPackage] {
        let urls = paths.map { URL(fileURLWithPath: $0) }
        let packages = try await ModelIO.registerMetamodels(at: urls, in: resourceSet, options: options)
        guard !packages.isEmpty else { throw CompositionCommandError.noPackages(paths) }
        let namespaces = Set(packages.flatMap(\.allPackages).map(\.nsURI).filter { !$0.isEmpty })
        var unresolved: [String] = []
        var reported: Set<ObjectIdentifier> = []
        for (path, url) in zip(paths, urls) {
            guard let resource = await resourceSet.getResource(uri: URIReference.canonicalise(url.absoluteString)),
                reported.insert(ObjectIdentifier(resource)).inserted
            else { continue }
            FileDiagnosticReport.write(await resource.loadDiagnostics, file: path, to: diagnosticOutput)
            for package in await resource.getRootObjects().compactMap({ $0 as? EPackage }) {
                unresolved += blockingReferences(of: package, inputNamespaces: namespaces)
            }
        }
        for resource in await resourceSet.getResources() where reported.insert(ObjectIdentifier(resource)).inserted {
            FileDiagnosticReport.write(
                await resource.loadDiagnostics, file: displayName(of: await resourceSet.convertURI(resource.uri)),
                to: diagnosticOutput)
        }
        var seen: Set<String> = []
        let distinct = unresolved.filter { seen.insert($0).inserted }
        guard allowsUnresolvedReferences || distinct.isEmpty else {
            throw CompositionCommandError.unresolvedReferences(distinct)
        }
        return packages
    }

    /// The name under which the diagnostics of a document that the files pulled in are shown.
    ///
    /// A document that a URI mapping stands for, such as the file that `--uri-map` names for a
    /// namespace URI, is shown by the location from which it was read.
    ///
    /// - Parameter uri: The physical URI of the document.
    /// - Returns: The path of a `file:` URI, or the URI itself without its user information.
    static func displayName(of uri: String) -> String {
        guard let url = URL(string: uri), url.isFileURL else { return DocumentLocation.redactingUserInformation(in: uri) }
        return url.path
    }

    /// The references of a package that cannot be resolved and that name a file or an input.
    ///
    /// The types, supertypes, exceptions and other classifier references that the package
    /// could not resolve count if they name a document in the file system or the namespace URI
    /// of a package of the inputs. Opposites in other documents are always kept as references
    /// and do not count.
    ///
    /// - Parameters:
    ///   - package: A root package of an input.
    ///   - inputNamespaces: The namespace URIs of the packages of the inputs.
    /// - Returns: The target of each such reference, as its URI with its fragment.
    static func blockingReferences(of package: EPackage, inputNamespaces: Set<String>) -> [String] {
        guard let origin = package.origin else { return [] }
        let proxies = Array(origin.unresolvedTypes.values)
            + origin.unresolvedReferences.values.flatMap { references in
                references.filter { $0.key != .eOpposite }.values.flatMap { $0 }
            }
        return proxies
            .filter { DocumentLocation.isLocal($0.uri) || inputNamespaces.contains($0.uri) }
            .map { $0.uri + String(CrossReferenceSyntax.fragmentSeparator) + $0.fragment }
            .sorted()
    }

    /// Reads a JSON document of a file.
    ///
    /// - Parameters:
    ///   - type: The type of the value that the document holds.
    ///   - path: The path of the file.
    ///   - kind: What the file should hold, for the error.
    /// - Returns: The value.
    /// - Throws: ``CompositionCommandError`` if the file is missing or does not hold the value.
    static func decode<Value: Decodable>(_ type: Value.Type, from path: String, kind: String) throws -> Value {
        try checkInputs([path])
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: URL(fileURLWithPath: path)))
        } catch {
            throw CompositionCommandError.unreadableFile(path, kind: kind, reason: error.localizedDescription)
        }
    }
}
