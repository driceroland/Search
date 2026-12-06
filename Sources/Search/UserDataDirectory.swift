import Foundation

enum UserDataDirectory {
    enum ArgumentError: Error, Equatable, CustomStringConvertible {
        case missingPath
        case repeated
        case emptyPath
        case unsupportedForm
        case notDirectory(String)

        var description: String {
            switch self {
            case .missingPath: "--user-data-dir requires a path."
            case .repeated: "--user-data-dir may be specified only once."
            case .emptyPath: "--user-data-dir requires a non-empty path."
            case .unsupportedForm: "Use --user-data-dir followed by a path."
            case .notDirectory(let path): "The user data path isn't a directory: \(path)"
            }
        }
    }

    /// Returns nil when the option was omitted. Relative paths belong to the
    /// directory the process was launched from, not Search's support folder.
    static func parse(_ arguments: [String], workingDirectory: URL) throws -> URL? {
        var selected: URL?
        var args = arguments.dropFirst().makeIterator()
        while let argument = args.next() {
            if argument.hasPrefix("--user-data-dir=") { throw ArgumentError.unsupportedForm }
            guard argument == "--user-data-dir" else { continue }
            guard selected == nil else { throw ArgumentError.repeated }
            guard let path = args.next() else { throw ArgumentError.missingPath }
            guard !path.isEmpty else { throw ArgumentError.emptyPath }
            guard !path.hasPrefix("--") else { throw ArgumentError.missingPath }
            let url = (path.hasPrefix("/") ? URL(fileURLWithPath: path) : workingDirectory.appendingPathComponent(path))
                .standardizedFileURL.resolvingSymlinksInPath()
            selected = url
        }
        return selected
    }

    static func prepare(_ url: URL) throws -> URL {
        let files = FileManager.default
        do {
            try files.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw ArgumentError.notDirectory(url.path)
        }
        var isDirectory: ObjCBool = false
        guard files.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw ArgumentError.notDirectory(url.path)
        }
        return url.standardizedFileURL.resolvingSymlinksInPath()
    }
}
