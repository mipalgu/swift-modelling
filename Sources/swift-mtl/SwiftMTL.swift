//
// SwiftMTL.swift
// swift-mtl
//
//  Created by Rene Hexel on 28/12/2025.
//  Copyright © 2025 Rene Hexel. All rights reserved.
//

import ArgumentParser
import ModellingCommandLine

/// The main entry point for the swift-mtl command-line tool.
///
/// Swift MTL provides a command-line interface for Model-to-Text Language
/// operations, including text generation from models, template parsing,
/// and validation of MTL modules.
///
/// ## Available Commands
///
/// - **generate**: Generate text from models using MTL templates
/// - **parse**: Parse and display MTL template structure
/// - **validate**: Validate MTL template syntax and semantics
/// - **check-compat**: Check whether a template module can be used with another metamodel
///
/// ## Example Usage
///
/// ```bash
/// # Generate code from a model
/// swift-mtl generate template.mtl --model input.xmi --output generated/
///
/// # Parse an MTL template
/// swift-mtl parse template.mtl --detailed
///
/// # Validate multiple MTL files
/// swift-mtl validate *.mtl --verbose
///
/// # Check whether a template module can be used with a revised metamodel
/// swift-mtl check-compat catalogue.mtl --metamodel library=Library.ecore \
///   --target-metamodel library=LibraryV2.ecore
/// ```
@main
struct SwiftMTLCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "swift-mtl",
        abstract: "Model-to-Text Language command-line tool",
        discussion: """
            Copyright (c) 2025 Rene Hexel.
            All rights reserved.

            Swift MTL provides support for model-to-text transformation using the OMG MOFM2T
            (MOF Model-to-Text Transformation) standard. It enables parsing, validation, and
            execution of MTL templates to generate code, documentation, and other textual
            artefacts from models.

            The tool implements the OMG MOFM2T v1.0 specification aiming for compatibility with
            Acceleo-specific extensions where applicable, while providing enhanced performance
            through Swift's concurrent execution model and type safety.
            """,
        version: "0.8.5",
        subcommands: [
            GenerateCommand.self,
            ParseCommand.self,
            ValidateCommand.self,
            CheckCompatCommand.self,
        ],
        defaultSubcommand: GenerateCommand.self
    )

    /// Runs the tool, with remote loading in effect for a command given `--allow-remote`.
    static func main() async {
        await mainAllowingRemoteLoading()
    }
}
