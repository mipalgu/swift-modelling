//
// URIMapOptions.swift
// ModellingCommandLine
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore
import EMFBase
import Foundation

/// The command line option that names the files which stand for URIs in metamodels.
///
/// A metamodel may refer to a class of another metamodel by the namespace URI of its package,
/// as in `http://example.org/base#//Named`, instead of by the location of its file. Such a
/// reference resolves against the metamodel file of the command whose package has that
/// namespace URI, whatever the order in which the files are given, and otherwise against the
/// file that this option maps the URI to: `--uri-map http://example.org/base=metamodels/base.ecore`.
/// A URI that ends with `/` maps every URI that starts with it to the documents below the
/// target, which then ends with `/` as well; any other URI maps only itself. The option can
/// be repeated, and a later mapping of a URI replaces an earlier one.
///
/// Commands include the option through ``ReferenceResolutionOptions``, most of them through
/// ``MetamodelFormatOptions``, which adds the mappings to the `EcoreLoadOptions` with which
/// metamodels are read.
public struct URIMapOptions: ParsableArguments, Sendable {
    /// The long name of the option.
    ///
    /// The option is given as `--uri-map`, once for each mapping.
    public static let optionName = "uri-map"

    /// The word that stands for the URI of a mapping in the usage and in messages.
    ///
    /// It is the key of a `uri=path` pair.
    public static let uriPlaceholder = "uri"

    /// The word that stands for the file of a mapping in the usage.
    ///
    /// It is the value of a `uri=path` pair.
    public static let pathPlaceholder = "path"

    /// The form of a mapping in the usage of a command, such as `uri=path`.
    ///
    /// The help of every command that takes the option shows its value in this form.
    public static let valueName = uriPlaceholder + String(KeyValueOptionSyntax.separator) + pathPlaceholder

    /// The text with which the URI of a mapping ends when it maps a prefix.
    static let prefixTerminator = "/"

    /// What the option does, as a paragraph for the help of the option and of a command.
    ///
    /// The help of every command that takes the option shows it.
    public static let effect = """
        A metamodel may refer to another metamodel by the namespace URI of its package, such as \
        http://example.org/base#//Named. Such a reference resolves against the metamodel file \
        of the command whose package has that namespace URI, whatever the order of the files, \
        if that file is an Ecore file in XMI or a metamodel in JSON; a metamodel in another \
        format, such as KM3 or Emfatic, must be given before the files that refer to it by its \
        namespace URI. Otherwise the reference resolves against the file that \
        --\(optionName) \(valueName) gives for it. A URI that ends with / maps every URI that \
        starts with it to the documents below a directory; any other URI maps only itself, and \
        file: URIs are compared after removing . and .. segments. A mapping may lead to a URI \
        that another mapping maps in turn; mappings that lead back to a URI of the chain are \
        reported as a loop. A target with a scheme, such as file: or urn:, is a URI; any \
        other target is a path. A reference to a file, such as base.ecore#//Named, loads that \
        file as well. A reference that still cannot be resolved is reported as a warning, one \
        for each document that cannot be read; verbose output lists each reference.
        """

    /// The mappings given on the command line, in command line order.
    ///
    /// Each is read from a `uri=path` pair, whose path is turned into the URI of the file
    /// (see ``location(of:)``).
    @Option(
        name: .customLong(URIMapOptions.optionName),
        help: ArgumentHelp(
            "Read the metamodel that a URI names from a file (can be specified multiple times)",
            discussion: URIMapOptions.effect,
            valueName: URIMapOptions.valueName),
        transform: URIMapOptions.mapping(from:))
    public var mappings: [URIMapping] = []

    /// Creates the option with no mappings.
    ///
    /// References by namespace URI then resolve only against the metamodel files of the
    /// command.
    public init() {}

    /// The physical URI of the document that stands for each logical URI.
    ///
    /// A later mapping of a URI replaces an earlier one.
    public var uriMap: [String: String] {
        Dictionary(mappings.map { ($0.uri, $0.location) }, uniquingKeysWith: { _, later in later })
    }

    /// Adds the mappings to the options with which metamodels are read.
    ///
    /// - Parameter options: The options whose `EcoreLoadOptions.uriMap` receives the mappings,
    ///   which replace earlier entries for the same URIs.
    public func apply(to options: inout EcoreLoadOptions) {
        options.uriMap.merge(uriMap) { _, given in given }
    }

    /// Reads a mapping as given on the command line.
    ///
    /// - Parameter text: The mapping, such as `http://example.org/base=base.ecore`.
    /// - Returns: The mapping, whose location is the URI of the file.
    /// - Throws: `KeyValueOptionError` if the text has no URI, no separator or no path.
    static func mapping(from text: String) throws -> URIMapping {
        let option = KeyValueOption<String>(noun: mappingNoun, keyPlaceholder: uriPlaceholder)
        let (uri, path) = try option.pair(text)
        guard !path.isEmpty else { throw KeyValueOptionError.missingSeparator(noun: mappingNoun, text: text, usage: valueName) }
        return URIMapping(uri: uri, location: location(of: path))
    }

    /// The words that name a mapping in messages.
    static let mappingNoun = "URI mapping"

    /// The URI of the document that the target of a mapping names.
    ///
    /// A target with a scheme (see `DocumentLocation.scheme(of:)`), such as
    /// `file:/models/base.ecore` or `urn:example:base`, is a URI; a `file:` URI is written in
    /// the form that the tools give the files they read, `file:///models/base.ecore`, and any
    /// other URI is kept. Any other target, including a path that starts with the letter of a
    /// drive, is a path, relative to the current directory or absolute. A target that ends
    /// with a separator names a directory, whose URI ends with `/` whether or not the directory
    /// exists; any other target names a file, even an existing directory.
    ///
    /// - Parameter target: A file path or a URI with a scheme.
    /// - Returns: The URI in canonical form.
    static func location(of target: String) -> String {
        let isDirectory = target.hasSuffix(prefixTerminator) || target.hasSuffix(Self.platformSeparator)
        let path: String
        switch DocumentLocation.scheme(of: target) {
        case nil:
            path = target
        case DocumentLocation.fileScheme?:
            guard let url = URL(string: target), !url.path.isEmpty else { return URIReference.canonicalise(target) }
            path = url.path
        default:
            return URIReference.canonicalise(target)
        }
        let url = URL(fileURLWithPath: path, isDirectory: isDirectory).standardizedFileURL
        var uri = URIReference.canonicalise(url.absoluteString)
        if isDirectory, !uri.hasSuffix(prefixTerminator) { uri += prefixTerminator }
        if !isDirectory, uri.hasSuffix(prefixTerminator) { uri.removeLast() }
        return uri
    }

    /// The character that separates the parts of a path on this platform.
    #if os(Windows)
    static let platformSeparator = "\\"
    #else
    static let platformSeparator = "/"
    #endif
}

/// A URI that a metamodel refers to, and the location of the document that stands for it.
///
/// Each `--uri-map uri=path` pair of the command line gives one mapping, whose location is the
/// URI of the file that the path names.
public struct URIMapping: Sendable, Hashable {
    /// The URI as metamodels write it, such as the namespace URI of a package.
    ///
    /// A URI that ends with `/` maps every URI that starts with it; any other URI maps only
    /// itself.
    public let uri: String

    /// The URI of the document that is read in its place, such as a `file:` URI.
    ///
    /// For a URI that ends with `/`, it is the URI of a directory, which ends with `/` as well.
    public let location: String

    /// Creates a mapping.
    ///
    /// The values are kept as they are given; ``URIMapOptions`` gives the URI of the file that
    /// a path on the command line names as the location.
    ///
    /// - Parameters:
    ///   - uri: The URI as metamodels write it.
    ///   - location: The URI of the document that is read in its place.
    public init(uri: String, location: String) {
        self.uri = uri
        self.location = location
    }
}
