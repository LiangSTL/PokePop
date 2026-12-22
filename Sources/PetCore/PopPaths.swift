import Foundation

public enum PopPaths {
    private static let user = FileManager.default.homeDirectoryForCurrentUser
    private static let current = user.appendingPathComponent(".pokepop")
    private static let legacy = user.appendingPathComponent(".agentpet")

    public static let home = dataDirectory(current: current, legacy: legacy)
    public static let socket = home.appendingPathComponent("pet.sock").path

    static func dataDirectory(current: URL, legacy: URL) -> URL {
        let fm = FileManager.default
        return !fm.fileExists(atPath: current.path) && fm.fileExists(atPath: legacy.path) ? legacy : current
    }

    public static func override(_ name: String, environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        for prefix in ["POKEPOP_", "AGENTPET_"] {
            if let value = environment[prefix + name], !value.isEmpty { return value }
        }
        return nil
    }

    public static func isTestSocket(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        return [current, legacy].allSatisfy {
            $0.appendingPathComponent("pet.sock").resolvingSymlinksInPath().path != url.path
        }
    }
}
