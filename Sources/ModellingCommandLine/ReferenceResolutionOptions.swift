//
// ReferenceResolutionOptions.swift
// ModellingCommandLine
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore

/// A parsed command that takes the options which decide where referenced documents are read.
///
/// A command that includes ``ReferenceResolutionOptions``, directly or through an option group
/// such as ``MetamodelFormatOptions``, conforms and returns them, so that the entry point of a
/// tool finds whether its command line gives `--allow-remote` (see
/// ``RemoteLoadingOptions/allowsRemoteLoading(in:)``). A command that does not conform runs
/// with remote loading disabled, whatever option groups it includes.
///
/// ```swift
/// struct ValidateCommand: AsyncParsableCommand, ReferenceResolvingCommand {
///     @OptionGroup var formatOptions: MetamodelFormatOptions
///
///     var referenceResolution: ReferenceResolutionOptions { formatOptions.resolution }
/// }
/// ```
public protocol ReferenceResolvingCommand: ParsableArguments {
    /// The options of the command line that decide where referenced documents are read.
    ///
    /// They hold the mappings of `--uri-map` and whether `--allow-remote` is given. A command
    /// returns the options that it parsed, such as the ``MetamodelFormatOptions/resolution``
    /// of its metamodel options, or declares them itself with `@OptionGroup`.
    var referenceResolution: ReferenceResolutionOptions { get }
}

/// The command line options that decide where the documents that references name are read.
///
/// The options combine ``URIMapOptions``, which names the files that stand for URIs, such as
/// the namespace URIs by which metamodels refer to each other, and
/// ``RemoteLoadingOptions``, which allows the run to read remote documents. Every command
/// that reads metamodels or models includes them, most of them through
/// ``MetamodelFormatOptions``, so that the two options mean the same in every command.
public struct ReferenceResolutionOptions: ParsableArguments, Sendable {
    /// The files that stand for the URIs to which documents refer.
    ///
    /// The mappings of `--uri-map`, which ``apply(to:)-(EcoreLoadOptions)`` adds to the
    /// options with which metamodels are read.
    @OptionGroup public var uriMap: URIMapOptions

    /// Whether documents that remote URIs name are read.
    ///
    /// It is given by `--allow-remote`, which takes effect for the run of the command (see
    /// ``RemoteLoadingOptions/run(_:through:)``).
    @OptionGroup public var remoteLoading: RemoteLoadingOptions

    /// Creates the options with nothing given.
    ///
    /// No URI is mapped, and only files are read.
    public init() {}

    /// Adds the mappings of `--uri-map` to the options with which metamodels are read.
    ///
    /// A command applies the mappings in this way before it reads its metamodels, so that the
    /// resource set of the load reads the given file in place of each mapped URI. Whether
    /// remote documents are read is not part of the load options: it takes effect for the run
    /// of the command (see ``RemoteLoadingOptions/run(_:through:)``).
    ///
    /// - Parameter options: The options whose `EcoreLoadOptions.uriMap` receives the
    ///   mappings, which replace earlier entries for the same URIs.
    public func apply(to options: inout EcoreLoadOptions) {
        uriMap.apply(to: &options)
    }

    /// Adds the mappings of `--uri-map` to the URI map of a resource set.
    ///
    /// A command that reads documents through a resource set of its own, rather than with
    /// `EcoreLoadOptions`, applies the mappings in this way before it reads them.
    ///
    /// - Parameter resourceSet: The resource set whose URI map receives the mappings.
    public func apply(to resourceSet: ResourceSet) async {
        for (uri, location) in uriMap.uriMap {
            await resourceSet.mapURI(from: uri, to: location)
        }
    }
}
