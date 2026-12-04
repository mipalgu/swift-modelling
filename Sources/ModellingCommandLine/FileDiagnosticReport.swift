//
// FileDiagnosticReport.swift
// ModellingCommandLine
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ECore
import EMFBase
import Foundation

/// Reports the warnings and errors of reading a file on standard error.
///
/// A diagnostic concerns a file as a whole, such as a metamodel package without a namespace
/// URI, or a place in it, such as the first byte of a source file that is not valid UTF-8 and
/// was therefore read as ISO-8859-1, or a syntax error in a KM3 metamodel. Each distinct
/// diagnostic is written once, as a line that starts with ``ConversionWarningReport/warningPrefix``
/// or ``errorPrefix`` and names the file, followed by the line and column of the place when
/// they are known:
///
/// ```
/// warning: Families.atl: line 3, column 12: The text is not valid UTF-8 and was read as ISO-8859-1
/// warning: Library.ecore: The package 'Types' has no 'nsURI' and is not registered under a namespace
/// error: Library.km3: line 4, column 9: Expected '{'
/// ```
///
/// Every URI in a line is written without its user information, such as a name and a
/// password (see `DocumentLocation.redactingUserInformation(in:)`).
///
/// Informational diagnostics are left out. A warning that references to another document
/// cannot be resolved stands for all of them in one line; with verbose output, a line that
/// starts with ``notePrefix`` follows for each reference. Where the other document is remote and
/// was not read, the line ends with advice that names how to supply it from a file or read it
/// from the network (see ``RemoteLoadingError``). Results and completion
/// messages stay on standard output, and the report does not change the exit status of a command.
public enum FileDiagnosticReport {
    /// The text that starts the line of an error.
    public static let errorPrefix = "error: "

    /// The text that starts a line that details a diagnostic in verbose output.
    ///
    /// Each reference that a warning about an unresolved document stands for is listed on
    /// such a line.
    public static let notePrefix = "note: "

    /// The text that separates a message from the advice that follows it.
    static let adviceSeparator = "; "

    /// The text that separates the name of the file from the rest of a line.
    static let fileSeparator = ": "

    /// The lines that report the diagnostics of reading a file.
    ///
    /// - Parameters:
    ///   - diagnostics: The diagnostics, in the order in which they were reported.
    ///   - file: The file as the user named it, or `nil` to name the document of each
    ///     diagnostic: the path of a file URL, or the document as it is otherwise.
    /// - Returns: One line for each distinct warning or error, in order; no lines if there is none.
    public static func lines(for diagnostics: [SourceDiagnostic], file: String? = nil) -> [String] {
        lines(for: diagnostics, file: file, verbose: false)
    }

    /// The lines that report the diagnostics of reading a file, with their details if asked for.
    ///
    /// The lines are those of ``lines(for:file:)``. In verbose output, the related diagnostics
    /// of each warning or error that give its details, such as the references that a warning
    /// about an unresolved document stands for, follow it on lines that start with
    /// ``notePrefix``.
    ///
    /// - Parameters:
    ///   - diagnostics: The diagnostics, in the order in which they were reported.
    ///   - file: The file as the user named it, or `nil` to name the document of each
    ///     diagnostic: the path of a file URL, or the document as it is otherwise.
    ///   - verbose: Whether the details of each warning or error follow it.
    /// - Returns: One line for each distinct warning or error, in order, each followed by its
    ///   details if `verbose` is `true`; no lines if there is none.
    public static func lines(for diagnostics: [SourceDiagnostic], file: String?, verbose: Bool) -> [String] {
        var lines: [String] = []
        var seen = Set<String>()
        for diagnostic in diagnostics {
            guard let prefix = prefix(of: diagnostic.severity) else { continue }
            let name = (file ?? diagnostic.document.map(displayName)).map { $0 + fileSeparator } ?? ""
            let line = DocumentLocation.redactingUserInformation(
                in: prefix + name + GenerationWarningReport.location(of: diagnostic) + diagnostic.message
                    + advice(for: diagnostic))
            guard seen.insert(line).inserted else { continue }
            lines.append(line)
            guard verbose else { continue }
            lines += diagnostic.related.map {
                DocumentLocation.redactingUserInformation(
                    in: notePrefix + name + GenerationWarningReport.location(of: $0) + $0.message)
            }
        }
        return lines
    }

    /// The advice that follows the message of a diagnostic.
    ///
    /// - Parameter diagnostic: The diagnostic.
    /// - Returns: For a remote document that was not read, the advice that names the options
    ///   that supply it, `--metamodel`, `--uri-map` and `--allow-remote`; otherwise nothing.
    static func advice(for diagnostic: SourceDiagnostic) -> String {
        guard diagnostic.code == EcoreLoadDiagnostic.remoteDocumentNotRead else { return "" }
        return adviceSeparator + RemoteLoadingOptions.refusalAdvice
    }

    /// Writes the diagnostics of reading a file to standard error.
    ///
    /// - Parameters:
    ///   - diagnostics: The diagnostics, in the order in which they were reported.
    ///   - file: The file as the user named it, or `nil` to name the document of each diagnostic.
    public static func write(_ diagnostics: [SourceDiagnostic], file: String? = nil) {
        write(diagnostics, file: file, verbose: false, to: writeToStandardError)
    }

    /// Writes the diagnostics of reading a file through a writer.
    ///
    /// The writer receives the lines of ``lines(for:file:)`` as one text, each line ending in
    /// a newline. It is not called if there is no warning or error to report.
    ///
    /// - Parameters:
    ///   - diagnostics: The diagnostics, in the order in which they were reported.
    ///   - file: The file as the user named it, or `nil` to name the document of each diagnostic.
    ///   - output: The writer that receives the text of the report, such as
    ///     ``writeToStandardError(_:)``.
    public static func write(_ diagnostics: [SourceDiagnostic], file: String? = nil, to output: (String) -> Void) {
        write(diagnostics, file: file, verbose: false, to: output)
    }

    /// Writes the diagnostics of reading a file through a writer, with their details if asked for.
    ///
    /// The writer receives the lines of ``lines(for:file:verbose:)`` as one text, each line
    /// ending in a newline. It is not called if there is no warning or error to report.
    ///
    /// - Parameters:
    ///   - diagnostics: The diagnostics, in the order in which they were reported.
    ///   - file: The file as the user named it, or `nil` to name the document of each diagnostic.
    ///   - verbose: Whether the details of each warning or error follow it.
    ///   - output: The writer that receives the text of the report, such as
    ///     ``writeToStandardError(_:)``.
    public static func write(
        _ diagnostics: [SourceDiagnostic], file: String?, verbose: Bool, to output: (String) -> Void
    ) {
        let lines = lines(for: diagnostics, file: file, verbose: verbose)
        guard !lines.isEmpty else { return }
        output(lines.joined(separator: "\n") + "\n")
    }

    /// Writes text to standard error.
    ///
    /// This is the writer through which the diagnostics of reading a file are reported, unless
    /// a caller supplies another one. The text follows everything that the command printed
    /// on standard output before it, see ``StandardStreams/writeToStandardError(_:)``.
    ///
    /// - Parameter text: The text to write, unchanged.
    public static func writeToStandardError(_ text: String) {
        StandardStreams.writeToStandardError(text)
    }

    /// The text that starts the line of a diagnostic of a severity.
    ///
    /// - Parameter severity: The severity of the diagnostic.
    /// - Returns: The prefix of a warning or an error, or `nil` for information.
    private static func prefix(of severity: DiagnosticSeverity) -> String? {
        switch severity {
        case .error: return errorPrefix
        case .warning: return ConversionWarningReport.warningPrefix
        case .information: return nil
        }
    }

    /// The name under which a document is shown.
    ///
    /// - Parameter document: The URI or other identifier of the document.
    /// - Returns: The path of a file URL, or the identifier itself.
    private static func displayName(_ document: String) -> String {
        guard let url = URL(string: document), url.isFileURL else { return document }
        return url.path
    }
}
