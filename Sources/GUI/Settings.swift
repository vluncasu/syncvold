// Settings.swift - Persistent settings management
import Foundation

struct DeviceSettings: Codable {
    var uid: String
    var name: String
    var volumeOffset: Float = 0.0  // -1.0 to +1.0 adjustment
    var isEnabled: Bool = true
}

struct AppSettings: Codable {
    var selectedDevices: [DeviceSettings] = []
    var syncAllOutputs: Bool = false
    var autoStartSync: Bool = true
    var startAtLogin: Bool = true
    var showWindowAtLaunch: Bool = false
    var masterVolume: Float = 0.5
    var lastSyncState: Bool = false
    var preciseMode: Bool = false
    var resumeLastState: Bool = true
    
    static let shared = AppSettings()
    
    private static let settingsURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDir = appSupport.appendingPathComponent("SyncVold")
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        return appDir.appendingPathComponent("settings.json")
    }()
    
    static func load() -> AppSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }
    
    func save() {
        guard let data = try? JSONEncoder().encode(self) else { return }
        try? data.write(to: Self.settingsURL)
        log("💾 Settings saved")
    }
}
