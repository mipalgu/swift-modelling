# ``ModellingPipeline``

Transformations, generations and template sets run on models held in memory.

## Overview

``ModellingPipeline`` combines the engines of the modelling toolchain into steps that a program runs on models it holds, without going through the command-line tools.

A ``TransformationStep`` parses an ATL module against the metamodels it is given and runs it on source models, with module parameters and helpers implemented in Swift, and returns the target models. A ``GenerationStep`` runs MTL templates, either a template set or a single module, with parameters and further services, and returns the files it wrote. A ``TemplateSetLocator`` finds template sets below a list of resource directories, so that a package ships template sets of its own and finds them like the bundled ones. A ``ModelPipeline`` runs a sequence of steps that load, transform, generate from and save models over one resource set, collects what a conversion could not keep and reports progress. A save step writes a model that refers to elements of other documents with URIs relative to the saved file, such as `../models/tasks.xmi#//@tasks.1`, unless it is given XMI options of its own (see ``ModelPipeline/defaultXMIOptions``). A save step saves the model as the file, which the model then has as its URI, and consecutive save steps save their models together, so that models that refer to each other refer to each other at the files written (see ``ModelPipeline/Step/save(name:url:format:xmiOptions:)``).

```swift
let pipeline = ModelPipeline(steps: [
    .registerMetamodels([familiesEcore, personsEcore]),
    .load(name: "families", url: familiesModel),
    .transform(
        TransformationStep(moduleURL: families2Persons, atlOptions: .standard),
        sources: ["IN": "families"], targets: ["OUT": "persons"]),
    .generate(
        GenerationStep(
            templates: .module(reportModule), outputDirectory: reportDirectory, mtlOptions: .standard),
        arguments: ["persons"]),
    .save(name: "persons", url: personsJSON),
])
let result = try await pipeline.run(progress: { print($0.message) })
print(result.generatedFiles)
```

### Template sets of a package

A package that ships template sets keeps them in a resource directory with a directory for each language, each holding a `templateset.json` descriptor, and adds that directory to the roots of a locator:

```swift
let roots = TemplateSet.defaultBundledRoots + [Bundle.module.url(forResource: "Templates", withExtension: nil)!]
let step = GenerationStep(
    templates: .templateSet("c", locator: TemplateSetLocator(bundledRoots: roots)),
    parameters: ["prefix": "lib"],
    outputDirectory: URL(fileURLWithPath: "Generated"),
    mtlOptions: .standard)
let result = try await step.run(arguments: [model])
```

### Behaviours of the languages

A step takes the behaviours of its language as options: `mtlOptions` for a ``GenerationStep`` and `atlOptions` for a ``TransformationStep``. `.standard` gives the behaviour documented for this release, such as collections that keep their kinds and ATL collection literals with integer ranges, and `.legacy` gives the behaviour of version 0.6. Steps created with the initialisers of version 0.6, which take no options, keep the behaviour of version 0.6; those initialisers are deprecated. The warnings of the templates, such as `let` blocks skipped because of `MTLLetTypeMismatches.skip`, are returned in ``GenerationStep/Result/warnings``.

A descriptor can list directories of modules that the set shares with other sets under `imports`, such as `["../expressions"]`, and its modules then import them as `[import expressions::c/]`.

## Related Documentation

### Libraries

- [ATL](https://mipalgu.github.io/swift-atl/documentation/atl/) of [swift-atl](https://mipalgu.github.io/swift-atl/) - The transformation engine behind ``TransformationStep``
- [MTL](https://mipalgu.github.io/swift-mtl/documentation/mtl/) of [swift-mtl](https://mipalgu.github.io/swift-mtl/) - The template engine behind ``GenerationStep``
- [ECore](https://mipalgu.github.io/swift-ecore/documentation/ecore/) of [swift-ecore](https://mipalgu.github.io/swift-ecore/) - The resource sets and model formats that a ``ModelPipeline`` loads and saves
- [ModellingGenerators](https://mipalgu.github.io/swift-modelling/documentation/modellinggenerators/index.html) - Template sets and the generator model pipeline

### Tutorials

- Integrated Workflows: [Complete MDE Workflow: From Metamodel to Code](https://mipalgu.github.io/swift-modelling/tutorials/swiftmodelling/01-complete-mde-workflow/index.html)
- [All tutorials](https://mipalgu.github.io/swift-modelling/tutorials/tutorials/index.html)

## Topics

### Pipelines

- ``ModelPipeline``
- ``ModelPipelineError``

### Steps

- ``TransformationStep``
- ``GenerationStep``

### Template sets

- ``TemplateSetLocator``

## Run a manifest

Call ``ModelPipeline/run(manifest:progress:)`` with the local URL of
a JSON document. The following manifest composes two packages into
`Directory`. The ATL module declares `IN` and `OUT` as its source and
target aliases. It reads a model of `Directory` and produces a model
of `Contacts`.

```json
{
  "metamodels": ["People.ecore", "Contacts.ecore"],
  "compositions": [{
    "name": "Directory",
    "namespace": "http://example.org/directory",
    "prefix": "people",
    "components": ["http://example.org/people", "http://example.org/contacts"]
  }],
  "steps": [
    {"load": {"name": "IN", "path": "people.xmi"}},
    {"validate": {"model": "IN", "packages": ["http://example.org/directory"]}},
    {"transform": {"path": "People2Contacts.atl", "packages": ["http://example.org/directory", "http://example.org/contacts"]}},
    {"validate": {"model": "OUT", "packages": ["http://example.org/contacts"]}},
    {"load": {"name": "expected", "path": "expected.xmi"}},
    {"compare": {"model": "OUT", "against": "expected"}},
    {"save": {"name": "OUT", "path": "output.xmi"}}
  ]
}
```

The `metamodels` and `compositions` lists are optional. Compositions
flatten their components in the given order. Namespaces in a package
list refer to registered metamodels or earlier compositions.

Use relative file names beneath the manifest directory. Paths with a
parent component, scheme or symbolic link are rejected. Run only trusted
manifests and modules. A save can replace a file. Steps already completed
remain in effect if a later step fails.

Validation checks the declaring classifiers and structural diagnostics.
Comparison serialises both models as EMF-style XMI with absolute external
references and checks the UTF-8 bytes, including element order. Any
conversion warning during comparison fails the step.
