# Getting Started with swift-ecore

Learn how to use the swift-ecore command-line tool for working
with Ecore metamodels and models.

## Overview

The swift-ecore CLI provides essential operations for Ecore
metamodel and model management: validation, format conversion,
queries, and the creation of generator models and code. This guide walks through common
use cases to get you started quickly.

## Installation

The swift-ecore tool is part of the swift-modelling package.

Add to your `Package.swift`:

```swift
dependencies: [
    .package(url: "https://github.com/mipalgu/swift-modelling.git",
             branch: "main"),
]
```

Build the tool:

```bash
swift build -c release
```

The executable will be available at:
`.build/release/swift-ecore`

## First Steps

### Validating Models

Check that a model can be read, against the metamodel that defines
its classes:

```bash
swift-ecore validate company.xmi \
    --metamodel Company.ecore
```

The command reports an error if the model cannot be read, or if one
of its classes is not defined by any of the metamodels. `--verbose`
shows what was read.

### Converting Between Formats

Convert an XMI model to JSON, with the formats inferred from the
file extensions:

```bash
swift-ecore convert company.xmi company.json \
    --metamodel Company.ecore
```

Convert JSON back to XMI:

```bash
swift-ecore convert company.json company.xmi \
    --metamodel Company.ecore
```

With the metamodel, the model is read with the classes and data
types it defines, and written with package-qualified classes and
typed references. `--force` overwrites an existing output file, and
`--input-format` and `--output-format` override the file extensions.

### Querying and Inspecting Models

Count the objects of each class, list the companies, or show how the
objects contain each other:

```bash
swift-ecore query company.xmi --metamodel Company.ecore
swift-ecore query company.xmi --query "find Company"
swift-ecore query company.xmi --query tree
```

Show every class of a metamodel with its features and inheritance:

```bash
swift-ecore inspect Company.ecore --detail full --show-supertypes
```

## Common Operations

### Converting Without a Metamodel

Without `--metamodel`, the classes of a model are inferred from the
document. Whatever the conversion cannot keep, such as a class that
no metamodel defines, is reported on standard error as a line
starting with `warning:`, followed by a `hint:` line suggesting
`--metamodel`. The warnings do not change the exit status.

### Metamodels Split Over Several Files

The metamodel files given with `--metamodel` form one metamodel. A
file that another refers to, such as `Base.ecore` in
`eSuperTypes="Base.ecore#//Named"`, is loaded once and registered as
well, so a class keeps its identity in every file that extends or
uses it, even where files refer to each other in a cycle.
Generating code in `c`, `cpp`, `java` or `swift` from such a file
generates the files it refers to as well, unless
`--no-referenced-packages` is given.

A metamodel may refer to another by the namespace URI of its
package, such as `http://example.org/base#//Named`. The reference
resolves against the metamodel file of the command whose package
has that namespace URI, whatever the order of the files, or against
the file that `--uri-map` names for the URI. Only Ecore files in XMI
and JSON metamodels are found by their namespace URIs in any order;
a metamodel in another format, such as KM3 or Emfatic, is given
before the files that refer to it. Of two files whose packages have
the same namespace URI, the first keeps it, with a warning:

```bash
swift-ecore validate company.xmi --metamodel Company.ecore \
    --uri-map http://example.org/base=Base.ecore
```

References that still cannot be resolved are reported on standard
error with one line starting with `warning:` for each file or URI
that they name, giving the number of references, the first element
that holds one and why the document was not read, such as
`the document does not exist` or `remote loading is not allowed`.
With `--verbose`, a line starting with `note:` follows for each
reference.

### Remote Documents

The tools read files only and make no network connection. A
document that an `http:` or `https:` URI names is not read, and a
reference to it is reported as unresolved. `--allow-remote` reads
such documents from the network.

Such a URI is often the namespace URI of a metamodel, which names
the metamodel rather than a document to fetch. The warning therefore
advises, in this order, giving the file that defines the metamodel
with `--metamodel`, mapping the URI to a file with
`--uri-map uri=path`, and giving `--allow-remote` only if the
document is to be read from the network.

### Writing XMI for Eclipse

Eclipse writes a reference to an object of the same XMI model file
as the fragment alone, such as `//@departments.0`. With
`--reference-style plain`, `swift-ecore convert` writes XMI in that
layout:

```bash
swift-ecore convert company.json company.xmi \
    --metamodel Company.ecore \
    --reference-style plain
```

The default, `encoded`, keeps the leading `#` of such fragments.
Both styles load again.

### Creating Generator Models and Code

Create an Eclipse-compatible generator model beside an Ecore model,
then generate code from it:

```bash
swift-ecore genmodel Company.ecore
swift-ecore generate Company.genmodel --language java \
    --output src/
```

## Integration with Other Tools

### Using with swift-atl

Transform a model, then validate the result:

```bash
# Transform using ATL
swift-atl transform Company2Database.atl \
    --source company.xmi \
    --target database.xmi

# Validate the transformation result
swift-ecore validate database.xmi \
    --metamodel Database.ecore
```

### Using with swift-mtl

Validate a model before generating text from it:

```bash
# Validate model first
swift-ecore validate company.xmi \
    --metamodel Company.ecore

# Generate text if valid
swift-mtl generate GenerateSwift.mtl \
    --metamodel Company.ecore \
    --model company.xmi \
    --output generated/
```

## Batch Processing

Process multiple files with shell scripts:

```bash
# Convert all XMI files to JSON
for file in models/*.xmi; do
    output="json/$(basename "$file" .xmi).json"
    swift-ecore convert "$file" "$output" \
        --metamodel schema.ecore
done
```

Validate all models in a directory:

```bash
# Validate all models
for file in models/*.xmi; do
    echo "Validating $file..."
    swift-ecore validate "$file" --metamodel schema.ecore \
        || echo "FAILED: $file"
done
```

## Next Steps

- <doc:UnderstandingSwiftEcore> - Learn about metamodel concepts
- ``swift_ecore`` - The commands and options in detail
- [swift-atl](https://mipalgu.github.io/swift-modelling/documentation/swift_atl/index.html) - Transform models with ATL
- [swift-mtl](https://mipalgu.github.io/swift-modelling/documentation/swift_mtl/index.html) - Generate code with MTL templates

## Related Documentation

### Tutorials

- Ecore Metamodelling: [Creating Your First Ecore Metamodel](https://mipalgu.github.io/swift-modelling/tutorials/swiftmodelling/01-first-metamodel/index.html)
- OCL Constraints: [OCL Constraints and Validation](https://mipalgu.github.io/swift-modelling/tutorials/swiftmodelling/ocl-01-constraints/index.html)
- Metamodel Languages and Formats: [Metamodels in KM3](https://mipalgu.github.io/swift-modelling/tutorials/swiftmodelling/formats-01-km3/index.html)
- From Grammars to Metamodels: [Importing Abstract Syntax](https://mipalgu.github.io/swift-modelling/tutorials/swiftmodelling/grammar-01-abstract-syntax/index.html)
- Formal Verification Exports: [Checking a Metamodel with Alloy](https://mipalgu.github.io/swift-modelling/tutorials/swiftmodelling/verification-01-alloy/index.html)
- Java Code Generation: [From Ecore to a Generator Model](https://mipalgu.github.io/swift-modelling/tutorials/swiftmodelling/java-01-ecore-to-genmodel/index.html)
- Multi-Level Modelling: [Multi-Level Modelling with Potency](https://mipalgu.github.io/swift-modelling/tutorials/swiftmodelling/multilevel-01-deep-modelling/index.html)
- Integrated Workflows: [Complete MDE Workflow: From Metamodel to Code](https://mipalgu.github.io/swift-modelling/tutorials/swiftmodelling/01-complete-mde-workflow/index.html)
- [All tutorials](https://mipalgu.github.io/swift-modelling/tutorials/tutorials/index.html)

### Library Documentation

- [swift-ecore](https://mipalgu.github.io/swift-ecore/) - EMF/Ecore metamodelling, OCL, generator models and multi-level modelling ([GitHub](https://github.com/mipalgu/swift-ecore))

### References

- [Eclipse Modeling Framework (EMF)](https://eclipse.dev/emf/)
- [OMG MOF (Meta Object Facility)](https://www.omg.org/mof/)
- [OMG XMI (XML Metadata Interchange)](https://www.omg.org/spec/XMI/)
