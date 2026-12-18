import ATL
//
// TestCommand.swift
// swift-atl
//
//  Created by Rene Hexel on 6/12/2025.
//  Copyright © 2025 Rene Hexel. All rights reserved.
//
import ArgumentParser
import Foundation
import ModellingCommandLine

/// Command for checking ATL transformation files.
///
/// The test command checks that each ATL transformation file parses, that its
/// module has a name, and that the module is not empty. It does not execute
/// the transformations. It can check individual files or entire directories
/// of ATL transformations.
struct TestCommand: AsyncParsableCommand, ATLSourceReading, ATLOutputWriting {
    static let configuration = CommandConfiguration(
        commandName: "test",
        abstract: "Test ATL transformation files",
        discussion: """
            Checks that each ATL transformation file parses, that its module has a name,
            and that the module is not empty. The transformations are not executed: use
            'transform' to run one on a model. Can check individual files or entire
            directories of ATL transformations.

            \(ATLSemanticsOptions.discussion(reader: "the transformations"))

            \(SourceEncodingOptions.discussion(reader: "the transformations"))

            \(OutputEncodingOptions.discussion(writer: "the file that --output names"))

            \(SemanticsOptions.discussion())

            Examples:
                swift-atl test Families2Persons.atl
                swift-atl test --directory Tests/ATLTests/Resources
                swift-atl test *.atl --timeout 30 --verbose
            """
    )

    /// ATL source files to test.
    ///
    /// One or more paths to ATL transformation files that should be tested.
    /// If not specified, uses files from the directory option.
    @Argument(help: "ATL source files to test")
    var atlFiles: [String] = []

    /// Directory containing ATL test files.
    ///
    /// When specified, tests all ATL files found in this directory
    /// and its subdirectories.
    @Option(name: .shortAndLong, help: "Directory containing ATL test files")
    var directory: String?

    /// Test timeout in seconds.
    ///
    /// Maximum time allowed for each test to complete before being
    /// marked as failed due to timeout. Default is 60 seconds.  A time limit
    /// longer than ``longestTimeLimit`` is not kept, and the checks of each
    /// file then run until they finish.
    @Option(name: .shortAndLong, help: "Test timeout in seconds (default: 60)")
    var timeout: TimeInterval = 60.0

    /// Output file path for test results.
    ///
    /// When specified, writes a detailed test report to the given file
    /// instead of printing to standard output.
    @Option(name: .shortAndLong, help: "Output file for test results")
    var output: String?

    /// Enable verbose output mode.
    ///
    /// Shows detailed test progress and additional diagnostic information
    /// during test execution.
    @Flag(name: .shortAndLong, help: "Enable verbose output")
    var verbose: Bool = false

    /// Stop on first test failure.
    ///
    /// When enabled, stops running tests immediately after the first
    /// failure is encountered.
    @Flag(name: .long, help: "Stop on first test failure")
    var failFast: Bool = false

    /// The behaviours of the ATL source.
    @OptionGroup(title: "Evaluation")
    var atlSemanticsOptions: ATLSemanticsOptions

    /// The preset of the behaviours, standard or that of version 0.6.
    @OptionGroup(title: "Evaluation")
    var semanticsOptions: SemanticsOptions

    /// The character encoding of the ATL source.
    @OptionGroup var encodingOptions: SourceEncodingOptions

    /// The character encoding of the file that `--output` names.
    @OptionGroup var outputEncodingOptions: OutputEncodingOptions

    /// The behaviours of the ATL source that the command line, the environment and the
    /// configuration file select.
    ///
    /// - Returns: The options of the ATL language.
    /// - Throws: An error that names the configuration file or the environment variable if
    ///   either is not valid.
    func atlOptions() throws -> ATLOptions {
        atlSemanticsOptions.atlOptions(settings: try semanticsOptions.settings())
    }

    /// Executes the test command.
    ///
    /// Runs tests on the specified ATL files and generates a test report.
    /// Returns appropriate exit codes based on test results.
    ///
    /// - Throws: `ValidationError` if no files are specified, or `ExitCode` if tests fail
    func run() async throws {
        let atlOptions = try atlOptions()
        var filesToTest: [String] = atlFiles

        // If directory specified, find all ATL files
        if let dir = directory {
            let dirURL = URL(fileURLWithPath: dir)
            let fileManager = FileManager.default

            guard fileManager.fileExists(atPath: dir) else {
                throw ValidationError("Test directory not found: \(dir)")
            }

            if verbose {
                print("Scanning directory: \(dir)")
            }

            let contents = try fileManager.contentsOfDirectory(
                at: dirURL, includingPropertiesForKeys: nil)
            let atlFileURLs = contents.filter { $0.pathExtension.lowercased() == "atl" }
            filesToTest.append(contentsOf: atlFileURLs.map { $0.path })
        }

        guard !filesToTest.isEmpty else {
            throw ValidationError("No ATL files to test")
        }

        if verbose {
            print("Testing \(filesToTest.count) ATL file(s)")
            print("Timeout: \(timeout) seconds")
        }

        var testResults: [TestResult] = []
        var passedTests = 0
        var failedTests = 0

        for atlFile in filesToTest {
            if verbose {
                print("Testing: \(atlFile)")
            }

            let result = await runTest(for: atlFile, atlOptions: atlOptions)
            testResults.append(result)

            if result.passed {
                passedTests += 1
                if !verbose {
                    print("PASS: \(atlFile)")
                }
            } else {
                failedTests += 1
                if !verbose {
                    print("FAIL: \(atlFile) - \(result.error ?? "Unknown error")")
                }

                if failFast {
                    print("Stopping tests due to --fail-fast")
                    break
                }
            }
        }

        // Print summary
        if verbose {
            print("\nTest Summary:")
            print("Passed: \(passedTests)")
            print("Failed: \(failedTests)")
            print("Total: \(testResults.count)")
            print(
                "Success rate: \(String(format: "%.1f", Double(passedTests) / Double(testResults.count) * 100))%"
            )
        } else {
            print("Tests complete: \(passedTests) passed, \(failedTests) failed")
        }

        // Write detailed results if requested
        if let outputPath = output {
            let report = generateTestReport(testResults)
            try writeOutput(report, to: outputPath, kind: .text)
            print("Test report written to \(outputPath)")
        }

        // Exit with error code if tests failed
        if failedTests > 0 {
            throw ExitCode.failure
        }
    }

    /// Checks that the time limit is a positive number of seconds.
    ///
    /// - Throws: A validation error if the time limit is zero, negative or not a number.
    func validate() throws {
        guard timeout.isFinite, timeout > 0 else {
            throw ArgumentParser.ValidationError("--timeout must be a positive number of seconds")
        }
    }

    /// Runs the checks of one ATL file within the time limit.
    ///
    /// The result is available as soon as the checks finish or the time limit passes,
    /// whichever comes first.  Checks that overrun the time limit are cancelled and are
    /// not waited for.
    ///
    /// - Parameters:
    ///   - filePath: The path of the ATL file to check.
    ///   - atlOptions: The options of the ATL language.
    /// - Returns: The result of the checks, or a failure that reports the timeout.
    private func runTest(for filePath: String, atlOptions: ATLOptions) async -> TestResult {
        let startTime = Date()
        do {
            return try await Self.firstOutcome(withinSeconds: timeout) {
                try await self.executeTest(filePath: filePath, startTime: startTime, atlOptions: atlOptions)
            }
        } catch TestError.timeout {
            return TestResult(
                filename: filePath,
                passed: false,
                testTime: timeout,
                error: "Test timed out after \(Self.formattedSeconds(timeout)) seconds"
            )
        } catch {
            return TestResult(
                filename: filePath,
                passed: false,
                testTime: Date().timeIntervalSince(startTime),
                error: error.localizedDescription
            )
        }
    }

    /// Runs an operation with a time limit, without waiting for an operation that overruns it.
    ///
    /// The operation runs in a separate task, so the time limit is kept even if the operation
    /// does not respond to cancellation.  Whichever finishes first, the operation or the time
    /// limit, decides the outcome; the other is cancelled.
    ///
    /// - Parameters:
    ///   - seconds: The time limit in seconds, which must be positive.
    ///   - operation: The operation to run.
    /// - Returns: The value of the operation, if it finishes within the time limit.
    /// - Throws: `TestError.timeout` if the time limit passes first, the error of the
    ///   operation if it fails first, or `CancellationError` if the caller is cancelled.
    ///
    /// A time limit longer than ``longestTimeLimit`` is not kept: the operation then runs
    /// until it finishes.
    static func firstOutcome<Value: Sendable>(
        withinSeconds seconds: TimeInterval,
        operation: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        let (outcomes, sink) = AsyncStream.makeStream(of: Result<Value, any Error>.self)
        let work = Task {
            do {
                sink.yield(.success(try await operation()))
            } catch {
                sink.yield(.failure(error))
            }
        }
        let timer = nanoseconds(for: seconds).map { limit in
            Task {
                do {
                    try await Task.sleep(nanoseconds: limit)
                    sink.yield(.failure(TestError.timeout))
                } catch {
                    return
                }
            }
        }
        defer {
            work.cancel()
            timer?.cancel()
            sink.finish()
        }
        var iterator = outcomes.makeAsyncIterator()
        guard let outcome = await iterator.next() else {
            throw CancellationError()
        }
        return try outcome.get()
    }

    /// The longest time limit that is kept, in seconds: one hundred years.
    ///
    /// A time limit is kept by sleeping for its length.  The concurrency runtime of some
    /// platforms ends a sleep at once if its length in nanoseconds does not fit a signed
    /// 64-bit number, which is the case for about 292 years or more.  A time limit longer
    /// than this one is no practical limit and is not kept at all.
    static let longestTimeLimit: TimeInterval = 100 * 365.25 * 24 * 60 * 60

    /// The number of nanoseconds in a time limit, if the time limit is kept.
    ///
    /// Negative values and `NaN` return `0` (a time limit that has already passed).
    /// Values longer than ``longestTimeLimit``, including positive infinity, return `nil`
    /// because the time limit is not kept.
    ///
    /// - Parameter seconds: The time limit in seconds.
    /// - Returns: The time limit in nanoseconds, `0` for a negative value or `NaN`, or `nil`
    ///   if the value is longer than ``longestTimeLimit``.
    static func nanoseconds(for seconds: TimeInterval) -> UInt64? {
        if seconds.isNaN || seconds <= 0 { return 0 }
        guard seconds <= longestTimeLimit else { return nil }
        return UInt64(seconds * 1_000_000_000)
    }

    /// A number of seconds as the timeout message shows it.
    ///
    /// Whole numbers of seconds have no fractional part; other numbers keep theirs.
    ///
    /// - Parameter seconds: The number of seconds.
    /// - Returns: The number as text.
    static func formattedSeconds(_ seconds: TimeInterval) -> String {
        guard seconds >= 1, seconds < Double(Int.max), seconds.rounded() == seconds else {
            return "\(seconds)"
        }
        return "\(Int(seconds))"
    }

    private func executeTest(filePath: String, startTime: Date, atlOptions: ATLOptions) async throws
        -> TestResult
    {
        guard FileManager.default.fileExists(atPath: filePath) else {
            return TestResult(
                filename: filePath,
                passed: false,
                testTime: Date().timeIntervalSince(startTime),
                error: "File not found"
            )
        }

        // Test 1: Parse the ATL file
        let atlSource = try readATLSource(at: filePath)
        let parser = ATLParser(options: atlOptions)
        let module = try await parser.parseContent(
            atlSource, filename: URL(fileURLWithPath: filePath).lastPathComponent)

        try Task.checkCancellation()

        if verbose {
            print("  Parse successful: \(module.name)")
        }

        // Test 2: Validate module structure
        guard !module.name.isEmpty else {
            return TestResult(
                filename: filePath,
                passed: false,
                testTime: Date().timeIntervalSince(startTime),
                error: "Module name is empty"
            )
        }

        if verbose {
            print("  Module validation successful")
        }

        // Test 3: Basic semantic checks
        if module.sourceMetamodels.isEmpty && module.matchedRules.isEmpty
            && module.calledRules.isEmpty
        {
            return TestResult(
                filename: filePath,
                passed: false,
                testTime: Date().timeIntervalSince(startTime),
                error: "Module appears to be empty or invalid"
            )
        }

        if verbose {
            print("  All tests passed")
        }

        return TestResult(
            filename: filePath,
            passed: true,
            testTime: Date().timeIntervalSince(startTime),
            error: nil
        )
    }

    private func generateTestReport(_ results: [TestResult]) -> String {
        var report = "ATL Test Report\n"
        report += "===============\n\n"

        let passedTests = results.filter { $0.passed }
        let failedTests = results.filter { !$0.passed }
        let totalTime = results.reduce(0) { $0 + $1.testTime }

        report += "Summary:\n"
        report += "  Tests passed: \(passedTests.count)\n"
        report += "  Tests failed: \(failedTests.count)\n"
        report += "  Total time: \(String(format: "%.3f", totalTime * 1000))ms\n"
        report +=
            "  Success rate: \(String(format: "%.1f", Double(passedTests.count) / Double(results.count) * 100))%\n\n"

        for result in results {
            report += "Test: \(result.filename)\n"
            report += "Result: \(result.passed ? "PASS" : "FAIL")\n"
            report += "Time: \(String(format: "%.3f", result.testTime * 1000))ms\n"
            if let error = result.error {
                report += "Error: \(error)\n"
            }
            report += "\n"
        }

        return report
    }
}

// MARK: - Analyze Command

/// Command for analyzing ATL transformation files.
///
/// The analyze command provides comprehensive analysis of ATL transformation files,
/// including complexity metrics, rule analysis, helper function analysis,
/// and transformation pattern detection.
