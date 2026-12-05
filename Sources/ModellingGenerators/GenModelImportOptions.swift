//
// GenModelImportOptions.swift
// ModellingGenerators
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ATL
import ECore
import EMFBase
import Foundation

/// The settings of an import of Ecore models into a generator model.
///
/// The options mirror the settings of the Eclipse Ecore importer application. Every
/// option is optional: an option that is `nil` takes the importer's default, which is
/// described on the individual property. The settings that the Eclipse tools write
/// differently for headless and interactive use come from a preset, ``defaults``, which
/// ``operationReflection``, ``rootExtendsClass`` and ``importOrganizing`` override.
///
/// When an existing generator model is reloaded, the settings of that model are kept
/// unless an option is given explicitly, in which case the option wins.
///
/// ## Example
///
/// ```swift
/// var options = GenModelImportOptions(atlOptions: .standard)
/// options.basePackage = "org.example"
/// options.complianceLevel = "17.0"
/// let result = try await GenerationPipeline.ecoreToGenModel(ecoreURLs: [libraryURL], options: options)
/// ```
public struct GenModelImportOptions: Sendable, Equatable {
    /// The base package of the root packages; none by default.
    public var basePackage: String?

    /// The prefix of the root packages.
    ///
    /// By default the prefix is the package name with its first letter in upper case.
    public var prefix: String?

    /// The prefixes of individual packages, by package name.
    ///
    /// An entry here takes precedence over ``prefix``.
    public var packagePrefixes: [String: String]

    /// The name of the model project.
    ///
    /// By default the project is the parent directory of a source model that lives in a
    /// directory named `model`, and the name of the root package otherwise.
    public var modelProject: String?

    /// The plug-in identifier of the model project; the project name made valid by default.
    public var modelPluginID: String?

    /// The source directory of the model project; `/<project>/src` by default.
    public var modelDirectory: String?

    /// The copyright text; none by default.
    public var copyright: String?

    /// The compliance level of the generated code, such as `17.0`.
    ///
    /// New generator models use ``GenModelImportConstants/defaultComplianceLevel`` unless this is set;
    /// a reloaded generator model keeps its level unless this is set.
    public var complianceLevel: String?

    /// The existing generator model whose settings are kept; none by default.
    public var reload: URL?

    /// The generator model file to write.
    ///
    /// By default the file is named after the first source model, with the extension `genmodel`,
    /// and written beside it.
    public var output: URL?

    /// A transformation that replaces the bundled one; the bundled transformation by default.
    ///
    /// The location is either a transformation file, or a directory that holds a file named
    /// `Ecore2GenModel.atl`. The replacement receives the same parameters as the bundled
    /// transformation.
    public var transformation: URL?

    /// The preset of the settings that the Eclipse tools write differently for headless and interactive use.
    ///
    /// A new generator model uses ``GenModelDefaults/headless`` if this is `nil`. A reloaded generator
    /// model keeps its own values of those settings if this is `nil`; a preset given explicitly
    /// replaces them, and the individual overrides replace the preset.
    public var defaults: GenModelDefaults?

    /// Whether generated models include operation reflection; `nil` takes the value of the preset.
    public var operationReflection: Bool?

    /// The class that generated root objects extend; `nil` takes the value of the preset.
    public var rootExtendsClass: String?

    /// Whether the generated code organises its imports; `nil` takes the value of the preset.
    public var importOrganizing: Bool?

    /// How the transformation reads structural features that a source model does not set.
    ///
    /// With [`UnsetFeatureReads.defaults`](https://mipalgu.github.io/swift-ecore/documentation/ecore/unsetfeaturereads/defaults/),
    /// the default, an unset attribute reads as its declared default or the default of its
    /// data type, and an unset many-valued feature as an empty collection, as in the Eclipse
    /// Modeling Framework. With [`UnsetFeatureReads.undefined`](https://mipalgu.github.io/swift-ecore/documentation/ecore/unsetfeaturereads/undefined/)
    /// every unset feature reads as undefined.
    public var unsetFeatureReads: UnsetFeatureReads

    /// The behaviours of the ATL language in which the transformation is written.
    ///
    /// The options decide which syntax a transformation that replaces the bundled one, given
    /// with ``transformation``, may use. Options created with
    /// ``init(basePackage:prefix:packagePrefixes:modelProject:modelPluginID:modelDirectory:copyright:complianceLevel:reload:output:transformation:defaults:operationReflection:rootExtendsClass:importOrganizing:unsetFeatureReads:atlOptions:)``
    /// carry the value given there, such as `ATLOptions.standard` for the behaviour documented
    /// for this release. Options created with the initialiser of version 0.6 carry
    /// `ATLOptions.legacy`, as that version did.
    public var atlOptions: ATLOptions

    /// The objects whose containers a model answers for during the transformation, if configured.
    ///
    /// The import creates the resource set into which it loads the Ecore models and writes the
    /// generator model with this scope as its default. With `nil`, the default, the resource set
    /// configures no scope and its resources keep the behaviour of a resource set without one.
    public var containerLookupScope: ContainerLookupScope? = nil

    /// The character encoding in which a transformation given with ``transformation`` is read,
    /// if one is chosen.
    ///
    /// With `nil`, the default, the transformation is read as UTF-8, and a transformation that
    /// is not valid UTF-8 is read as ISO-8859-1 instead, which accepts every byte, with a
    /// warning in ``GenModelResult/decodingWarnings``. With an encoding, the transformation is
    /// read in that encoding alone, without a warning, and a transformation that is not valid
    /// in it stops the import with ``GenerationError/transformationUnavailable(_:)``. The
    /// bundled transformation is always read as UTF-8.
    public var transformationEncoding: TextEncoding? = nil

    /// The character encoding in which the generator model is written.
    ///
    /// UTF-8 is the default. With another encoding, the XML declaration names it, and a
    /// character that the encoding cannot hold is written as a numeric character reference,
    /// such as `&#x20AC;`. A character that XML cannot refer to by number, such as one in an
    /// element name, stops the import with ``GenerationError/outputFailed(_:_:)``, which names
    /// the line and column of the character, and no file is written.
    public var outputEncoding: TextEncoding = .utf8

    /// The documents that stand for URIs to which the Ecore models refer, by URI.
    ///
    /// Each entry maps a logical URI, such as the namespace URI `http://example.org/base`, to
    /// the URI of the document that is read in its place, such as the `file:` URI of
    /// `base.ecore`, as `ResourceSet.mapURI(from:to:)` maps it; a logical URI that ends with
    /// `/` maps every URI that starts with it. The entries are added to the resource set of
    /// the import before the Ecore models are loaded. Empty by default.
    public var uriMap: [String: String] = [:]

    /// Whether the Ecore models that the source models refer to contribute generator packages.
    ///
    /// A source model that refers to another, such as a class that extends `Named` of
    /// `base.ecore#//Named`, loads that model as well. With `true`, the default, its packages
    /// become generator packages of the generator model, after those of the source models, so
    /// that code is generated for them too. With `false`, they become the generator packages
    /// of a second generator model in the same document, which the first lists as its used
    /// generator packages, as EMF lists the packages of another generator model: the code of
    /// the source models still refers to their classes and data types, but no code is
    /// generated for them.
    public var includesReferencedPackages = true

    /// Creates options with the importer's defaults and the ATL behaviour of version 0.6.
    ///
    /// The options carry `ATLOptions.legacy`.
    ///
    /// - Parameters:
    ///   - basePackage: The base package of the root packages.
    ///   - prefix: The prefix of the root packages.
    ///   - packagePrefixes: The prefixes of individual packages, by package name.
    ///   - modelProject: The name of the model project.
    ///   - modelPluginID: The plug-in identifier of the model project.
    ///   - modelDirectory: The source directory of the model project.
    ///   - copyright: The copyright text.
    ///   - complianceLevel: The compliance level of the generated code.
    ///   - reload: The existing generator model whose settings are kept.
    ///   - output: The generator model file to write.
    ///   - transformation: A transformation file or directory that replaces the bundled transformation.
    ///   - defaults: The preset of the settings that differ between headless and interactive use.
    ///   - operationReflection: Whether generated models include operation reflection, overriding the preset.
    ///   - rootExtendsClass: The class that generated root objects extend, overriding the preset.
    ///   - importOrganizing: Whether the generated code organises its imports, overriding the preset.
    ///   - unsetFeatureReads: How the transformation reads features that a source model does not set.
    @available(
        *, deprecated,
        message: "Use init(basePackage:prefix:packagePrefixes:modelProject:modelPluginID:modelDirectory:copyright:complianceLevel:reload:output:transformation:defaults:operationReflection:rootExtendsClass:importOrganizing:unsetFeatureReads:atlOptions:); pass atlOptions: .legacy to keep the behaviour of version 0.6"
    )
    public init(
        basePackage: String? = nil,
        prefix: String? = nil,
        packagePrefixes: [String: String] = [:],
        modelProject: String? = nil,
        modelPluginID: String? = nil,
        modelDirectory: String? = nil,
        copyright: String? = nil,
        complianceLevel: String? = nil,
        reload: URL? = nil,
        output: URL? = nil,
        transformation: URL? = nil,
        defaults: GenModelDefaults? = nil,
        operationReflection: Bool? = nil,
        rootExtendsClass: String? = nil,
        importOrganizing: Bool? = nil,
        unsetFeatureReads: UnsetFeatureReads = .defaults
    ) {
        self.init(
            basePackage: basePackage, prefix: prefix, packagePrefixes: packagePrefixes,
            modelProject: modelProject, modelPluginID: modelPluginID, modelDirectory: modelDirectory,
            copyright: copyright, complianceLevel: complianceLevel, reload: reload, output: output,
            transformation: transformation, defaults: defaults, operationReflection: operationReflection,
            rootExtendsClass: rootExtendsClass, importOrganizing: importOrganizing,
            unsetFeatureReads: unsetFeatureReads, atlOptions: .legacy)
    }

    /// Creates options with the importer's defaults and the given ATL behaviours.
    ///
    /// Pass `ATLOptions.standard` for the behaviour documented for this release, or
    /// `ATLOptions.legacy` for that of version 0.6.
    ///
    /// - Parameters:
    ///   - basePackage: The base package of the root packages.
    ///   - prefix: The prefix of the root packages.
    ///   - packagePrefixes: The prefixes of individual packages, by package name.
    ///   - modelProject: The name of the model project.
    ///   - modelPluginID: The plug-in identifier of the model project.
    ///   - modelDirectory: The source directory of the model project.
    ///   - copyright: The copyright text.
    ///   - complianceLevel: The compliance level of the generated code.
    ///   - reload: The existing generator model whose settings are kept.
    ///   - output: The generator model file to write.
    ///   - transformation: A transformation file or directory that replaces the bundled transformation.
    ///   - defaults: The preset of the settings that differ between headless and interactive use.
    ///   - operationReflection: Whether generated models include operation reflection, overriding the preset.
    ///   - rootExtendsClass: The class that generated root objects extend, overriding the preset.
    ///   - importOrganizing: Whether the generated code organises its imports, overriding the preset.
    ///   - unsetFeatureReads: How the transformation reads features that a source model does not set.
    ///   - atlOptions: The behaviours of the ATL language in which the transformation is written.
    public init(
        basePackage: String? = nil,
        prefix: String? = nil,
        packagePrefixes: [String: String] = [:],
        modelProject: String? = nil,
        modelPluginID: String? = nil,
        modelDirectory: String? = nil,
        copyright: String? = nil,
        complianceLevel: String? = nil,
        reload: URL? = nil,
        output: URL? = nil,
        transformation: URL? = nil,
        defaults: GenModelDefaults? = nil,
        operationReflection: Bool? = nil,
        rootExtendsClass: String? = nil,
        importOrganizing: Bool? = nil,
        unsetFeatureReads: UnsetFeatureReads = .defaults,
        atlOptions: ATLOptions
    ) {
        self.basePackage = basePackage
        self.prefix = prefix
        self.packagePrefixes = packagePrefixes
        self.modelProject = modelProject
        self.modelPluginID = modelPluginID
        self.modelDirectory = modelDirectory
        self.copyright = copyright
        self.complianceLevel = complianceLevel
        self.reload = reload
        self.output = output
        self.transformation = transformation
        self.defaults = defaults
        self.operationReflection = operationReflection
        self.rootExtendsClass = rootExtendsClass
        self.importOrganizing = importOrganizing
        self.unsetFeatureReads = unsetFeatureReads
        self.atlOptions = atlOptions
    }

    /// Applies a prefix given as text.
    ///
    /// The text is either a prefix for the root packages (`Name`) or a prefix for one package
    /// (`package=Name`, using ``GenModelImportConstants/assignmentSeparator``).
    ///
    /// - Parameter argument: The prefix as given on a command line.
    public mutating func addPrefix(_ argument: String) {
        guard let separator = argument.firstIndex(of: GenModelImportConstants.assignmentSeparatorCharacter)
        else {
            prefix = argument
            return
        }
        let name = String(argument[..<separator])
        packagePrefixes[name] = String(argument[argument.index(after: separator)...])
    }
}
