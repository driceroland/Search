import Foundation

enum ProfileLaunchArguments {
    enum ParseError: Error, Equatable, LocalizedError {
        case missingName
        case emptyName
        case repeated

        var errorDescription: String? {
            switch self {
            case .missingName: "Search: --profile requires a profile name."
            case .emptyName: "Search: --profile requires a non-empty profile name."
            case .repeated: "Search: --profile may be used only once."
            }
        }
    }

    static func parse(_ arguments: [String]) -> Result<String?, ParseError> {
        var selected: String?
        var sawOption = false
        var index = 1 // The first argument is the executable path.

        while index < arguments.count {
            let argument = arguments[index]
            let value: String?
            if argument == "--profile" {
                guard index + 1 < arguments.count,
                      !arguments[index + 1].hasPrefix("--") else {
                    return .failure(.missingName)
                }
                index += 1
                value = arguments[index]
            } else if argument.hasPrefix("--profile=") {
                value = String(argument.dropFirst("--profile=".count))
            } else {
                index += 1
                continue
            }

            guard !sawOption else { return .failure(.repeated) }
            sawOption = true
            guard let value else { return .failure(.missingName) }
            let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return .failure(.emptyName) }
            guard !name.hasPrefix("-") else { return .failure(.missingName) }
            selected = name
            index += 1
        }

        return .success(selected)
    }
}

@MainActor
enum LaunchProfile {
    private(set) static var profileID: UUID?
    private(set) static var error: String?

    static func configure(arguments: [String]) {
        profileID = nil
        error = nil
        switch ProfileLaunchArguments.parse(arguments) {
        case .failure(let issue):
            error = issue.localizedDescription
        case .success(nil):
            break
        case .success(let name?):
            let profiles = Profiles.shared
            let profile = profiles.list.first {
                $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame
            } ?? profiles.add(named: name)
            profileID = profile.id
        }
    }

    static func clearForTesting() {
        profileID = nil
        error = nil
    }
}
