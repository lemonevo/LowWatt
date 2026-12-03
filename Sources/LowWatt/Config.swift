import Foundation

enum AppLanguage: String, Codable {
    case auto
    case chinese
    case english
}

struct AppConfig: Codable, Equatable {
    var customPatterns: [String] = []
    var enableDefaultRules: Bool = true
    var defaultPatterns: String = "Renderer|bilibili|wine"
    var useGlobalSearch: Bool = false
    var enableFocusCheck: Bool = false
    var enableBalanceMode: Bool = true
    var enablePerformanceCore: Bool = false
    var detectPowerAdapter: Bool = true
    var cpuThreshold: Double = 20.0
    var balanceThreshold: Double = 100.0
    var language: AppLanguage = .auto

    static var configURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("LowWatt", isDirectory: true)
            .appendingPathComponent("config.json")
    }

    private static var legacyConfigURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent("EfficiencyTool", isDirectory: true)
            .appendingPathComponent("swift_config.json")
    }

    static func load() -> AppConfig {
        if let url = configURL,
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            return decoded
        }
        // Seamless one-time migration from legacy EfficiencyTool config
        if let legacy = legacyConfigURL,
           let data = try? Data(contentsOf: legacy),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            decoded.save()
            return decoded
        }
        return AppConfig()
    }

    func save() {
        guard let url = Self.configURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(self) {
            try? data.write(to: url)
        }
    }

    func effectiveRegex() -> String {
        let useDefault = enableDefaultRules || customPatterns.isEmpty
        var parts: [String] = []
        if useDefault, !defaultPatterns.trimmingCharacters(in: .whitespaces).isEmpty {
            parts.append(defaultPatterns.trimmingCharacters(in: .whitespaces))
        }
        for p in customPatterns {
            let t = p.trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { parts.append(t) }
        }
        return parts.joined(separator: "|")
    }

    var isChinese: Bool {
        switch language {
        case .chinese: return true
        case .english: return false
        case .auto:
            let first = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return first.hasPrefix("zh") || first.hasPrefix("yue")
        }
    }
}
