//
// ModellingNamespace.swift
// ModellingGenerators
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//

/// The single authoritative source of the namespace URIs of the metamodels that this library provides.
///
/// The namespace URI of every metamodel of this library starts with ``prefix``, such as the
/// namespace of the type mapping metamodel, ``typeMapping``, that the type tables of the bundled
/// template sets are instances of. A type table or a type mapping metamodel of a template set
/// that names the same path under ``earlierPrefix`` is still read.
public enum ModellingNamespace {
    /// The prefix of the namespace URIs of the metamodels of this library.
    public static let prefix = "http://mipalgu.github.io/swift-modelling/"

    /// The earlier prefix of the namespace URIs of the metamodels of this library, still
    /// accepted when reading.
    ///
    /// A namespace URI under this prefix stands for the namespace URI with the same path under
    /// ``prefix``.
    public static let earlierPrefix = "http://swift-modelling.org/"

    /// The path of the namespace URI of the type mapping metamodel below a prefix.
    public static let typeMappingPath = "typemapping/1.0"

    /// The namespace URI of the type mapping metamodel of the bundled template sets.
    ///
    /// The metamodel describes the type tables of the bundled template sets: the mappings of
    /// model types to the types of a language and the reserved words of that language.
    public static let typeMapping = prefix + typeMappingPath

    /// The namespace URIs under which a metamodel with a namespace URI is found when reading.
    ///
    /// A namespace URI under ``prefix`` or ``earlierPrefix`` is accepted with either prefix in
    /// front of the same path. Any other namespace URI is accepted as it is.
    ///
    /// Pass this function to `MTLModule.binding(to:accepting:)` to bind a module whose header
    /// names a metamodel of this library under either prefix to the package of that metamodel.
    ///
    /// ```swift
    /// let bound = module.binding(to: packages, accepting: ModellingNamespace.acceptedURIs(for:))
    /// ```
    ///
    /// - Parameter uri: The namespace URI of a metamodel.
    /// - Returns: The namespace URI itself, followed by the same path under the other prefix if
    ///   the URI starts with one of them.
    public static func acceptedURIs(for uri: String) -> [String] {
        for (own, other) in [(prefix, earlierPrefix), (earlierPrefix, prefix)] where uri.hasPrefix(own) {
            return [uri, other + uri.dropFirst(own.count)]
        }
        return [uri]
    }
}
