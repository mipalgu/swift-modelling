//
// RemoteLoadingOptions.swift
// ModellingCommandLine
//
//  Copyright © 2026 Rene Hexel. All rights reserved.
//
import ArgumentParser
import ECore
import EMFBase
import Foundation

/// The command line option that allows the tools to read remote documents.
///
/// Without the option, a tool reads files only and makes no network connection: a document
/// that an `http:` or `https:` URI names is not read, and a reference to an element of such a
/// document is reported as unresolved. With `--allow-remote`, such documents are read from the
/// network, as `RemoteURIHandler` reads them, by every resource set of the run.
///
/// Commands include the option through ``ReferenceResolutionOptions``, most of them through
/// ``MetamodelFormatOptions``, and return those options as a ``ReferenceResolvingCommand``.
/// Parsing the option changes nothing by itself: each tool runs the command that it has parsed
/// through ``run(_:through:)``, usually from
/// `AsyncParsableCommand.mainAllowingRemoteLoading(_:)`, which puts remote loading in effect
/// for the run of a command whose command line gives the option (see `RemoteLoading`).
public struct RemoteLoadingOptions: ParsableArguments, Sendable {
    /// The long name of the option.
    ///
    /// The option is given as `--allow-remote`, and messages that advise it name it so.
    public static let optionName = "allow-remote"

    /// What the option does, as a paragraph for the help of the option and of a command.
    ///
    /// The help of every command that takes the option shows it.
    public static let effect = """
        Without --\(optionName), only files are read and no network connection is made: a \
        document that an http: or https: URI names is not read, and a reference to it is \
        reported as unresolved. With --\(optionName), such documents are read from the network.
        """

    /// The advice that follows the report of a remote document that was not read.
    ///
    /// The URI of such a document is often the namespace URI of a metamodel, which names the
    /// metamodel rather than a document to fetch. The advice therefore names, in this order,
    /// `--metamodel` to give a file that defines the metamodel, `--uri-map uri=path` to map the
    /// URI to a file, and `--allow-remote` for a document that is to be read from the network.
    /// It is one clause that follows the message of the report.
    public static let refusalAdvice = """
        give a file that defines it with --\(MetamodelOptions.optionName) or map it to a file with \
        --\(URIMapOptions.optionName) \(URIMapOptions.valueName); give --\(optionName) only if it is \
        to be read from the network
        """

    /// Whether remote documents are read.
    ///
    /// It is `true` if the command line gives `--allow-remote`. The run of the command then
    /// reads remote documents (see ``run(_:through:)``).
    @Flag(
        name: .customLong(RemoteLoadingOptions.optionName),
        help: ArgumentHelp(
            "Read documents that http: and https: URIs name from the network",
            discussion: RemoteLoadingOptions.effect))
    public var allowsRemoteLoading = false

    /// Creates the option with nothing given, which reads files only.
    ///
    /// A command run with these options makes no network connection.
    public init() {}

    /// Whether the command line of a parsed command gives the option.
    ///
    /// A command that takes the option returns it as a ``ReferenceResolvingCommand``, through
    /// the ``ReferenceResolutionOptions`` that it includes directly or through an option group
    /// such as ``MetamodelFormatOptions``. A command that does not conform takes no option that
    /// allows remote loading, so its command line never allows it.
    ///
    /// - Parameter command: The parsed command.
    /// - Returns: `true` if the command is a ``ReferenceResolvingCommand`` whose command line
    ///   gives `--allow-remote`, `false` otherwise.
    public static func allowsRemoteLoading(in command: any ParsableArguments) -> Bool {
        (command as? any ReferenceResolvingCommand)?.referenceResolution.remoteLoading.allowsRemoteLoading ?? false
    }

    /// Runs an operation with remote loading in effect if the command line of a command gives
    /// the option.
    ///
    /// The handler is in effect for the operation and for the tasks that it creates, and for
    /// nothing else (see `RemoteLoading.withHandler(_:isolation:operation:)`); without the
    /// option, the operation runs with remote loading disabled.
    ///
    /// - Parameters:
    ///   - command: The parsed command, which returns the option if it takes it (see
    ///     ``allowsRemoteLoading(in:)``).
    ///   - handler: The handler through which remote documents are read (default: a handler
    ///     that reads `http:` and `https:` URIs from the network).
    ///   - isolation: The actor on which the operation runs (default: that of the caller).
    ///   - operation: The operation.
    /// - Returns: The result of the operation.
    /// - Throws: The error that the operation throws.
    public static func withRemoteLoading<Result>(
        for command: any ParsableArguments, through handler: RemoteURIHandler = RemoteURIHandler(),
        isolation: isolated (any Actor)? = #isolation, operation: () async throws -> Result
    ) async rethrows -> Result {
        let effective = allowsRemoteLoading(in: command) ? handler : nil
        return try await RemoteLoading.withHandler(effective, isolation: isolation, operation: operation)
    }

    /// Runs a parsed command, with remote loading in effect if its command line gives the option.
    ///
    /// The command runs within ``withRemoteLoading(for:through:isolation:operation:)``, so that
    /// every resource set that it uses reads remote documents through the handler if the
    /// command line gives `--allow-remote`, and reads files only otherwise. The command that
    /// has run, with whatever state its run left, takes the place of the given one.
    ///
    /// - Parameters:
    ///   - command: The parsed command, which runs asynchronously if it can, and which is
    ///     replaced by the command as it is after its run.
    ///   - handler: The handler through which remote documents are read (default: a handler
    ///     that reads `http:` and `https:` URIs from the network).
    /// - Throws: The error that the command throws.
    public static func run(
        _ command: inout any ParsableCommand, through handler: RemoteURIHandler = RemoteURIHandler()
    ) async throws {
        var parsed = command
        try await withRemoteLoading(for: parsed, through: handler) {
            if var asynchronous = parsed as? any AsyncParsableCommand {
                try await asynchronous.run()
                parsed = asynchronous
            } else {
                try parsed.run()
            }
        }
        command = parsed
    }

    /// The error that a tool reports for an error of its run.
    ///
    /// A remote document that was not read because remote loading is disabled is reported
    /// with the advice of ``refusalAdvice`` (see ``RemoteLoadingError``). Any other error
    /// is reported as it is, except that the URIs in its message are named without their user
    /// information, such as a name and a password (see
    /// `DocumentLocation.redactingUserInformation(in:)`); an exit code keeps its status.
    ///
    /// - Parameter error: The error of the run.
    /// - Returns: The error to report.
    public static func commandLineError(for error: any Error) -> any Error {
        RedactedCommandLineError.redacting(advising(error))
    }

    /// The error that a tool reports for an error, with the advice of ``refusalAdvice`` where
    /// a remote document was not read.
    ///
    /// - Parameter error: The error.
    /// - Returns: A ``RemoteLoadingError`` for a remote document that was not read, otherwise
    ///   the error itself.
    static func advising(_ error: any Error) -> any Error {
        guard case URIHandlerError.remoteLoadingDisabled(let uri) = error else { return error }
        return RemoteLoadingError.disabled(uri)
    }

    /// The report of an error of parsing a command line, if it names user information.
    ///
    /// The report is the text that `exit(withError:)` of the command prints for the error,
    /// with the URIs in it named without their user information, such as a name and a password
    /// (see `DocumentLocation.redactingUserInformation(in:)`), as a value that does not parse,
    /// such as a `--uri-map` mapping, is quoted in the message.
    ///
    /// - Parameters:
    ///   - error: The error of parsing the command line.
    ///   - command: The root command of the tool.
    /// - Returns: The redacted text, or `nil` if the error is a request for help or its text
    ///   names no user information, so that the argument parser reports it as it is.
    static func redactedParseMessage(for error: any Error, of command: any ParsableCommand.Type) -> String? {
        guard command.exitCode(for: error) != .success else { return nil }
        let message = command.fullMessage(for: error)
        let redacted = DocumentLocation.redactingUserInformation(in: message)
        return redacted == message ? nil : redacted
    }
}

/// An error of a command whose message names its URIs without their user information.
///
/// It stands for an error whose message, as a tool prints it, names a URI with a name or a
/// password, so that the tool never echoes credentials.
struct RedactedCommandLineError: Error, LocalizedError, CustomStringConvertible {
    /// The message of the error that this error stands for, without user information.
    let description: String

    /// The message that a tool prints, which is the ``description``.
    var errorDescription: String? { description }

    /// An error whose message names no user information, in place of an error.
    ///
    /// An exit code or a request to exit cleanly is kept. A validation error whose message
    /// names user information becomes a validation error with the redacted message, which a
    /// tool reports in the same way; any other error whose message names user information
    /// becomes a ``RedactedCommandLineError``. Every other error is kept.
    ///
    /// - Parameter error: The error.
    /// - Returns: The error to report.
    static func redacting(_ error: any Error) -> any Error {
        switch error {
        case is ExitCode, is CleanExit:
            return error
        case let validation as ValidationError:
            let message = DocumentLocation.redactingUserInformation(in: validation.message)
            return message == validation.message ? error : ValidationError(message)
        default:
            let message = Self.message(of: error)
            let redacted = DocumentLocation.redactingUserInformation(in: message)
            return redacted == message ? error : RedactedCommandLineError(description: redacted)
        }
    }

    /// The message with which a tool reports an error that is not one of the argument parser.
    ///
    /// - Parameter error: The error.
    /// - Returns: The description of a localised error, else the localised description of an
    ///   `NSError` where the platform reports it, else the description of the error.
    static func message(of error: any Error) -> String {
        if let description = (error as? any LocalizedError)?.errorDescription { return description }
        #if canImport(FoundationEssentials)
        return String(describing: error)
        #else
        return type(of: error) is NSError.Type ? error.localizedDescription : String(describing: error)
        #endif
    }
}

/// The error that a tool reports when it did not read a remote document.
///
/// The library reports a remote document that it did not read as
/// `URIHandlerError.remoteLoadingDisabled(_:)`, which names no tool; a tool reports this error
/// instead, which tells its user how to supply the document from a file or to allow remote
/// loading (see ``RemoteLoadingOptions/commandLineError(for:)``).
public enum RemoteLoadingError: Error, Equatable, CustomStringConvertible, LocalizedError {
    /// A remote document was not read because the command line does not give `--allow-remote`.
    ///
    /// The associated value is the URI of the document. The ``description`` names it without
    /// the user information of its authority, such as a name and a password.
    case disabled(String)

    /// A sentence that names the document and the options that supply it.
    ///
    /// A tool prints it when a remote document was not read. The sentence ends with
    /// ``RemoteLoadingOptions/refusalAdvice``, which names `--metamodel` and `--uri-map` before
    /// `--allow-remote`, since the URI may be the namespace URI of a metamodel rather than the
    /// location of a document. The URI of the document is
    /// named without user information, as `DocumentLocation.redactingUserInformation(in:)`
    /// gives it, so that credentials in a URI are never echoed.
    public var description: String {
        switch self {
        case .disabled(let uri):
            let document = DocumentLocation.redactingUserInformation(in: uri)
            return "Remote loading is disabled: \(document) is not read; \(RemoteLoadingOptions.refusalAdvice)"
        }
    }

    /// The localised description of the error, which is its ``description``.
    ///
    /// The tools print the localised description of the error that stops a command, so that
    /// it names the document and the options in the same way as ``description``.
    public var errorDescription: String? { description }
}

extension AsyncParsableCommand {
    /// Parses and runs a command of a tool, with remote loading as its command line asks.
    ///
    /// This is the entry point of the tools: it parses the command line as `main()` does, runs
    /// the parsed command through ``RemoteLoadingOptions/run(_:through:)``, so that a command
    /// given `--allow-remote` reads remote documents, and exits with the message of an error,
    /// with advice on how to supply a remote document that was not read. The message of an error
    /// of parsing or of the run names its URIs without their user information (see
    /// ``RemoteLoadingOptions/commandLineError(for:)``); an error of parsing keeps the usage
    /// and the exit status that the argument parser gives it. A command that has run without an
    /// error returns, and the process ends with status 0.
    ///
    /// - Parameter arguments: The arguments to parse, or `nil` (the default) for those of the
    ///   process.
    public static func mainAllowingRemoteLoading(_ arguments: [String]? = nil) async {
        var command: any ParsableCommand
        do {
            command = try await asyncParseAsRoot(arguments)
        } catch {
            let advised = RemoteLoadingOptions.advising(error)
            if let report = RemoteLoadingOptions.redactedParseMessage(for: advised, of: Self.self) {
                StandardStreams.writeToStandardError(report + "\n")
                exit(withError: exitCode(for: advised))
            }
            exit(withError: advised)
        }
        do {
            try await RemoteLoadingOptions.run(&command)
        } catch {
            exit(withError: RemoteLoadingOptions.commandLineError(for: error))
        }
    }
}
