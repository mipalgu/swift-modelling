//
// GenModelReconciler.swift
// ModellingGenerators
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation
import GenModel

/// Keeps the settings of an existing generator model while re-synchronising its structure.
///
/// A freshly imported generator model describes the current source models with default
/// settings. Reconciling copies the settings of an existing generator model onto it: the
/// settings of the generator model itself, and the settings of every generator package,
/// classifier, feature, operation, parameter and literal that has a counterpart of the same
/// name in the existing model. Elements that are new in the sources keep their defaults, and
/// elements that no longer exist in the sources are dropped because the fresh model never
/// contains them.
///
/// The settings that describe where the sources are (`foreignModel` and `importerID`) always
/// come from the fresh import. Settings that the caller gave explicitly take precedence over
/// the existing model.
enum GenModelReconciler {
    /// Copies the settings of an existing generator model onto a freshly imported one.
    ///
    /// - Parameters:
    ///   - resource: The resource holding the fresh generator model.
    ///   - resourceSet: The resource set holding the resource and the source models.
    ///   - reload: The location of the existing generator model.
    ///   - options: The import options, whose explicit settings take precedence.
    /// - Throws: ``GenerationError/reloadModelUnreadable(_:_:)`` if the existing model is missing or
    ///   cannot be read.
    static func reconcile(
        _ resource: Resource, in resourceSet: ResourceSet, with reload: URL,
        overriding options: GenModelImportOptions
    ) async throws {
        guard FileManager.default.fileExists(atPath: reload.path) else {
            throw GenerationError.reloadModelUnreadable(reload.path, "the file does not exist")
        }
        let existingSet = ResourceSet()
        let document: GenModelDocument
        do {
            document = try await GenModelResource.loadDocument(
                url: reload, resourceSet: existingSet, resolution: .nameFragments)
        } catch {
            throw GenerationError.reloadModelUnreadable(reload.path, String(describing: error))
        }
        let existing = await GenModelContext.snapshot(of: existingSet)
        var packages: [EPackage] = []
        for uri in await resourceSet.getMetamodelURIs().sorted() {
            if let package = await resourceSet.getMetamodel(uri: uri) { packages.append(package) }
        }
        let fresh = await GenModelContext.snapshot(of: [resource], ecorePackages: packages)
        guard let oldModel = existing.genModels.first else {
            throw GenerationError.reloadModelUnreadable(reload.path, "it contains no generator model")
        }
        guard let newModel = fresh.genModels.first else { return }

        var reconciler = Reconciliation(resource: resource, existing: document.resource, options: options)
        await reconciler.reconcileModel(newModel, with: oldModel)
    }

    /// The state of one reconciliation.
    private struct Reconciliation {
        /// The resource that holds the fresh generator model, which the reconciliation changes.
        let resource: Resource

        /// The resource that holds the existing generator model.
        let existing: Resource

        /// The import options, whose explicit settings take precedence over the existing model.
        let options: GenModelImportOptions

        /// Reconciles the generator model and everything below it.
        mutating func reconcileModel(_ new: GenElement, with old: GenElement) async {
            await copySettings(from: old, to: new, skipping: skippedModelSettings)
            await copyUsedGenPackages(from: old, to: new)
            for package in new.genPackages {
                if let counterpart = old.genPackages.first(where: { Self.samePackage($0, package) }) {
                    await reconcilePackage(package, with: counterpart)
                }
            }
        }

        private var skippedModelSettings: Set<String> {
            typealias Name = GenModelImportConstants.Setting
            var skipped = Name.derivedFromSources
            if options.defaults != nil { skipped.formUnion(Name.presetSettings) }
            if options.rootExtendsClass != nil { skipped.insert(Name.rootExtendsClass) }
            if options.operationReflection != nil { skipped.insert(Name.operationReflection) }
            if options.importOrganizing != nil { skipped.insert(Name.importOrganizing) }
            if options.complianceLevel != nil { skipped.insert(Name.complianceLevel) }
            if options.copyright != nil { skipped.insert(Name.copyrightText) }
            if options.modelPluginID != nil { skipped.insert(Name.modelPluginID) }
            if options.modelDirectory != nil { skipped.insert(Name.modelDirectory) }
            return skipped
        }

        private func skippedPackageSettings(of package: GenElement) -> Set<String> {
            typealias Name = GenModelImportConstants.Setting
            var skipped: Set<String> = []
            let isRoot = package.parentGenPackage == nil
            if isRoot && options.basePackage != nil { skipped.insert(Name.basePackage) }
            if (isRoot && options.prefix != nil) || options.packagePrefixes[package.name] != nil {
                skipped.insert(Name.prefix)
            }
            return skipped
        }

        /// Whether two generator packages describe the same Ecore package.
        private static func samePackage(_ lhs: GenElement, _ rhs: GenElement) -> Bool {
            guard let left = lhs.ecorePackage, let right = rhs.ecorePackage else { return false }
            if left.nsURI.isEmpty || right.nsURI.isEmpty { return left.name == right.name }
            return left.nsURI == right.nsURI
        }

        mutating func reconcilePackage(_ new: GenElement, with old: GenElement) async {
            await copySettings(from: old, to: new, skipping: skippedPackageSettings(of: new))
            await reconcileChildren(new.genClasses, old.genClasses, kind: .genClass)
            await reconcileChildren(new.genEnums, old.genEnums, kind: .genEnum)
            await reconcileChildren(new.genDataTypes, old.genDataTypes, kind: .simple)
            for package in new.nestedGenPackages {
                if let counterpart = old.nestedGenPackages.first(where: { Self.samePackage($0, package) }) {
                    await reconcilePackage(package, with: counterpart)
                }
            }
        }

        mutating func reconcileClass(_ new: GenElement, with old: GenElement) async {
            await copySettings(from: old, to: new)
            await reconcileChildren(new.genFeatures, old.genFeatures, kind: .simple)
            for operation in new.genOperations {
                if let counterpart = old.genOperations.first(where: { Self.sameOperation($0, operation) }) {
                    await reconcileOperation(operation, with: counterpart)
                }
            }
            for (fresh, existing) in zip(new.genTypeParameters, old.genTypeParameters) {
                await copySettings(from: existing, to: fresh)
            }
            await copyLabelFeature(from: old, to: new)
        }

        mutating func reconcileEnum(_ new: GenElement, with old: GenElement) async {
            await copySettings(from: old, to: new)
            await reconcileChildren(new.genEnumLiterals, old.genEnumLiterals, kind: .simple)
        }

        mutating func reconcileOperation(_ new: GenElement, with old: GenElement) async {
            await copySettings(from: old, to: new)
            for (fresh, existing) in zip(new.genParameters, old.genParameters) {
                await copySettings(from: existing, to: fresh)
            }
            for (fresh, existing) in zip(new.genTypeParameters, old.genTypeParameters) {
                await copySettings(from: existing, to: fresh)
            }
        }

        mutating func reconcileSimple(_ new: GenElement, with old: GenElement) async {
            await copySettings(from: old, to: new)
        }

        /// The kinds of elements that are matched by name.
        private enum Kind {
            case genClass, genEnum, simple
        }

        /// Reconciles elements that are matched by name.
        private mutating func reconcileChildren(
            _ new: [GenElement], _ old: [GenElement], kind: Kind
        ) async {
            for element in new {
                guard let counterpart = old.first(where: { $0.name == element.name }) else { continue }
                switch kind {
                case .genClass: await reconcileClass(element, with: counterpart)
                case .genEnum: await reconcileEnum(element, with: counterpart)
                case .simple: await reconcileSimple(element, with: counterpart)
                }
            }
        }

        private static func sameOperation(_ lhs: GenElement, _ rhs: GenElement) -> Bool {
            lhs.name == rhs.name && lhs.genParameters.count == rhs.genParameters.count
        }

        /// Copies every attribute setting of one generator element onto another.
        ///
        /// A setting that is unset in the existing element is unset in the fresh element too,
        /// unless the setting is unsettable, in which case the fresh value is kept.
        ///
        /// - Parameters:
        ///   - old: The element of the existing generator model.
        ///   - new: The element of the fresh generator model.
        ///   - skipped: The names of the settings that keep their fresh values.
        private func copySettings(
            from old: GenElement, to new: GenElement, skipping skipped: Set<String> = []
        ) async {
            for attribute in new.object.eClass.allAttributes
            where !attribute.derived && !attribute.volatile && !attribute.transient
                && !skipped.contains(attribute.name)
            {
                if let value = old.object.eGet(attribute.name) {
                    _ = await resource.eSet(
                        objectId: new.object.id, feature: attribute.name,
                        value: Self.typed(value, for: attribute))
                } else if !attribute.unsettable {
                    _ = await resource.eSet(
                        objectId: new.object.id, feature: attribute.name, value: nil)
                }
            }
        }

        /// Converts the text of a setting to the type of its attribute.
        private static func typed(_ value: any EcoreValue, for attribute: EAttribute) -> any EcoreValue {
            guard let text = value as? String else { return value }
            switch EcoreDataType(rawValue: attribute.eType.name) {
            case .eBoolean: return text == "true"
            case .eInt: return Int(text) ?? text
            default: return text
            }
        }

        /// Adds the generator packages that the existing model uses to those that the fresh model uses.
        ///
        /// The packages that the fresh model uses stay first and in their order. The packages that
        /// the existing model uses follow in their order, each once and only if the fresh model
        /// does not use it already: a package of another document as the same reference, and a
        /// package of the existing document, whether its reference is resolved or not, as the
        /// package of the fresh document that describes the same Ecore package. A package of the
        /// existing document that the fresh document does not describe is left out.
        ///
        /// - Parameters:
        ///   - old: The generator model of the existing document.
        ///   - new: The fresh generator model.
        private func copyUsedGenPackages(from old: GenElement, to new: GenElement) async {
            let feature = GenModelConstants.FeatureName.usedGenPackages
            let used = old.object.eGet(feature).map(Self.referenceTargets(of:)) ?? []
            guard !used.isEmpty else { return }
            let current = await resource.eGet(objectId: new.object.id, feature: feature)
            var targets = current.map(Self.referenceTargets(of:)) ?? []
            let count = targets.count
            let freshPackages = new.context.elements(ofKind: GenModelConstants.ClassName.genPackage)
            for target in used {
                let added: any EcoreValue
                switch target {
                case let proxy as ResourceProxy:
                    guard proxy.uri == existing.uri,
                        let identifier = await XPathResolver(resource: existing).resolve(proxy.fragment)
                    else {
                        added = proxy
                        break
                    }
                    guard let counterpart = Self.counterpart(of: identifier, in: old, among: freshPackages) else {
                        continue
                    }
                    added = counterpart
                case let identifier as EUUID:
                    guard let counterpart = Self.counterpart(of: identifier, in: old, among: freshPackages) else {
                        continue
                    }
                    added = counterpart
                default:
                    continue
                }
                if !targets.contains(where: { Self.sameTarget($0, added) }) { targets.append(added) }
            }
            guard targets.count > count else { return }
            _ = await resource.eSet(objectId: new.object.id, feature: feature, value: Self.referenceValue(of: targets))
        }

        /// The package of the fresh document that stands for a package of the existing document.
        ///
        /// - Parameters:
        ///   - identifier: The identifier of the package in the existing document.
        ///   - old: An element of the existing document.
        ///   - freshPackages: The generator packages of the fresh document.
        /// - Returns: The identifier of the fresh package that describes the same Ecore package,
        ///   or `nil` if the identifier names no package of the existing document or the fresh
        ///   document describes no such package.
        private static func counterpart(
            of identifier: EUUID, in old: GenElement, among freshPackages: [GenElement]
        ) -> EUUID? {
            guard let package = old.context.element(id: identifier) else { return nil }
            return freshPackages.first { samePackage($0, package) }?.object.id
        }

        /// The objects that the stored value of a reference refers to.
        ///
        /// - Parameter value: The stored value: an identifier, a ``ResourceProxy``, or a list of them.
        /// - Returns: The identifiers and proxies of the value, in order.
        private static func referenceTargets(of value: any EcoreValue) -> [any EcoreValue] {
            switch value {
            case let identifier as EUUID: return [identifier]
            case let proxy as ResourceProxy: return [proxy]
            case let identifiers as [EUUID]: return identifiers
            case let proxies as [ResourceProxy]: return proxies
            case let list as EcoreValueArray: return list.values.filter { $0 is EUUID || $0 is ResourceProxy }
            default: return []
            }
        }

        /// Whether two targets of a reference refer to the same object.
        ///
        /// - Parameters:
        ///   - lhs: An identifier or a ``ResourceProxy``.
        ///   - rhs: An identifier or a ``ResourceProxy``.
        /// - Returns: `true` for equal identifiers and for equal proxies.
        private static func sameTarget(_ lhs: any EcoreValue, _ rhs: any EcoreValue) -> Bool {
            switch (lhs, rhs) {
            case let (left as EUUID, right as EUUID): return left == right
            case let (left as ResourceProxy, right as ResourceProxy): return left == right
            default: return false
            }
        }

        /// The stored value of a many-valued reference to targets.
        ///
        /// - Parameter targets: The identifiers and proxies, in order.
        /// - Returns: A list of identifiers, a list of proxies, or a list that holds both.
        private static func referenceValue(of targets: [any EcoreValue]) -> any EcoreValue {
            let identifiers = targets.compactMap { $0 as? EUUID }
            if identifiers.count == targets.count { return identifiers }
            let proxies = targets.compactMap { $0 as? ResourceProxy }
            if proxies.count == targets.count { return proxies }
            return EcoreValueArray(targets)
        }

        /// Re-selects the label feature of a class by the name of the feature in the existing model.
        private func copyLabelFeature(from old: GenElement, to new: GenElement) async {
            let feature = GenModelConstants.FeatureName.labelFeature
            guard let oldID = GenModelContextAccess.identifier(of: old.object, feature: feature),
                let oldLabel = old.context.element(id: oldID),
                let counterpart = new.genFeatures.first(where: { $0.name == oldLabel.name })
            else { return }
            _ = await resource.eSet(objectId: new.object.id, feature: feature, value: counterpart.object.id)
        }
    }
}

/// Reads reference identifiers from generator model objects.
private enum GenModelContextAccess {
    /// The identifier that a single-valued reference points at.
    static func identifier(of object: DynamicEObject, feature: String) -> EUUID? {
        switch object.eGet(feature) {
        case let id as EUUID: return id
        case let target as DynamicEObject: return target.id
        default: return nil
        }
    }
}
