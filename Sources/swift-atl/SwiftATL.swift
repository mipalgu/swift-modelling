//
// SwiftATL.swift
// swift-atl
//
//  Created by Rene Hexel on 6/12/2025.
//  Copyright © 2025 Rene Hexel. All rights reserved.
//

import ArgumentParser
import ModellingCommandLine

/// The main entry point for the swift-atl command-line tool.
///
/// Swift ATL provides a command-line interface for Atlas Transformation Language
/// operations, including transformation compilation, model transformation execution,
/// parsing, validation, testing, and analysis of ATL modules.
///
/// ## Available Commands
///
/// - **parse**: Parse and validate ATL transformation files
/// - **validate**: Validate ATL transformation syntax and semantics
/// - **test**: Test ATL transformation files with sample data
/// - **analyze**: Analyse ATL transformation files for complexity and metrics
/// - **compile**: Compile ATL transformation files to executable modules
/// - **transform**: Execute model transformations using compiled ATL modules
/// - **query**: Evaluate ATL query units and write the files they produce
/// - **generate**: Create generator models and generate code from Ecore models with the shared pipeline
/// - **check-compat**: Check whether a transformation can be used with other metamodels
///
/// ## Example Usage
///
/// ```bash
/// # Parse an ATL transformation
/// swift-atl parse Families2Persons.atl --verbose
///
/// # Validate multiple ATL files
/// swift-atl validate *.atl --output validation-report.txt
///
/// # Test ATL transformations
/// swift-atl test --directory Tests/ATLTests/Resources
///
/// # Analyze transformation complexity
/// swift-atl analyze Families2Persons.atl --metrics complexity,rules,helpers
///
/// # Compile an ATL transformation
/// swift-atl compile Families2Persons.atl --output families2persons.atlc
///
/// # Execute a transformation
/// swift-atl transform families2persons.atlc \
///   --source families.xmi --target persons.xmi
///
/// # Evaluate a query that writes a Graphviz file
/// swift-atl query Flow2Dot.atl --source order.xmi --output-directory graphs
///
/// # Generate Java from an Ecore model
/// swift-atl generate library.ecore --language java --output src-gen
///
/// # Check whether a transformation can be used with a revised source metamodel
/// swift-atl check-compat Families2Persons.atl --metamodel Families=Families.ecore \
///   --metamodel Persons=Persons.ecore --target-metamodel Families=FamiliesV2.ecore
/// ```
@main
struct SwiftATLCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "swift-atl",
        abstract: "Atlas Transformation Language command-line tool",
        discussion: """
            Copyright (c) 2025 Rene Hexel.
            All rights reserved.

            Swift ATL provides support for model transformation using ATL, the
            Atlas Transformation Language. It enables parsing, validation, testing,
            analysis, compilation of ATL transformations, execution of model-to-model
            transformations and queries, and generation of code from models.

            The tool supports standard ATL syntax for compatibility with existing Eclipse ATL
            transformations while providing enhanced performance through Swift's concurrent
            execution model and type safety.
            """,
        version: "0.8.5",
        subcommands: [
            ParseCommand.self,
            ValidateCommand.self,
            TestCommand.self,
            AnalyzeCommand.self,
            CompileCommand.self,
            TransformCommand.self,
            QueryCommand.self,
            GenerateCommand.self,
            CheckCompatCommand.self,
        ],
        defaultSubcommand: nil
    )

    /// Runs the tool, with remote loading in effect for a command given `--allow-remote`.
    static func main() async {
        await mainAllowingRemoteLoading()
    }
}
