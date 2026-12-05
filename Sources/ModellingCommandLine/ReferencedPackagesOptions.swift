//
// ReferencedPackagesOptions.swift
// ModellingCommandLine
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ModellingGenerators

/// The command line option that chooses whether the packages that an Ecore model refers to
/// are generated.
///
/// An Ecore model that refers to another Ecore file, such as a class that extends `Named` of
/// `base.ecore#//Named`, is imported together with that file, so that the generator model
/// describes the supertypes and types of the model. With `--referenced-packages`, the default,
/// the packages of the referenced files become generator packages of the generator model, and
/// code is generated for them as well. With `--no-referenced-packages`, they belong to a
/// second generator model, which the first lists as its used generator packages: the code of
/// the given model still refers to their classes and data types, but none is generated for
/// them.
///
/// Commands that import an Ecore model include the option with `@OptionGroup` and apply it to
/// their import options with ``apply(to:)``.
public struct ReferencedPackagesOptions: ParsableArguments, Sendable {
    /// The long name of the option, whose inverted form starts with `no-`.
    ///
    /// The option is given as `--referenced-packages` or `--no-referenced-packages`, and help
    /// texts that describe it name it so.
    public static let optionName = "referenced-packages"

    /// What the inverted option does, as a sentence for the help of the option.
    ///
    /// The help of every command that takes the option shows it.
    public static let effect =
        "With --no-\(optionName), only the packages of the given file are generated; their code still "
        + "refers to the others."

    /// Whether the packages of the Ecore files that an Ecore model refers to are generated.
    ///
    /// It is `true` unless the command line gives `--no-referenced-packages`, and ``apply(to:)``
    /// passes it on as ``GenModelImportOptions/includesReferencedPackages``.
    @Flag(
        name: .customLong(ReferencedPackagesOptions.optionName), inversion: .prefixedNo,
        help: ArgumentHelp(
            "Generate the packages of the Ecore files that an Ecore model refers to as well (the default)",
            discussion: ReferencedPackagesOptions.effect))
    public var includesReferencedPackages = true

    /// Creates the option with nothing given, which generates the referenced packages.
    ///
    /// The import options that it is applied to then generate code for the packages of the
    /// referenced Ecore files as well.
    public init() {}

    /// Passes the choice of the command line on to the options of an import.
    ///
    /// The import then either generates the packages of the referenced Ecore files or uses
    /// them from a second generator model (see
    /// ``GenModelImportOptions/includesReferencedPackages``). The other options of the import
    /// stay as they are.
    ///
    /// - Parameter options: The options of the import, whose
    ///   ``GenModelImportOptions/includesReferencedPackages`` receives the choice.
    public func apply(to options: inout GenModelImportOptions) {
        options.includesReferencedPackages = includesReferencedPackages
    }
}
