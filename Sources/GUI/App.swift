// App.swift — GUI Application
import Cocoa
import SwiftUI
import CoreAudio
import AudioToolbox
import Foundation

// CoreAudio utilities
typealias AOID = AudioObjectID
typealias ADID = AudioDeviceID

func log(_ s: String) {
    fputs("[syncvold] \(s)\n", stderr)
}

struct AudioDev: Hashable {
    let id: ADID
    let name: String
    let uid: String
    let hasOutput: Bool
}

final class CoreAudioCtl {
    static let shared = CoreAudioCtl()
    
    func allDevices() -> [AudioDev] {
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var sz: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz) == noErr else { return [] }
        
        let n = Int(sz) / MemoryLayout<AOID>.size
        var ids = [AOID](repeating: 0, count: n)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz, &ids) == noErr else { return [] }
        
        return ids.compactMap { id in
            let name = getString(id: id, sel: kAudioObjectPropertyName) ?? "Unknown"
            let uid = getString(id: id, sel: kAudioDevicePropertyDeviceUID) ?? "\(id)"
            return AudioDev(id: id, name: name, uid: uid, hasOutput: hasOutput(id: id))
        }
    }
    
    func defaultOutput() -> ADID? {
        var d = ADID(0), sz = UInt32(MemoryLayout<ADID>.size)
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &sz, &d) == noErr else { return nil }
        return d
    }
    
    func readVolume(device: ADID) -> Float? {
        if let v = readV(device: device, chan: kAudioObjectPropertyElementMain) { return v }
        let l = readV(device: device, chan: 1), r = readV(device: device, chan: 2)
        if let l, let r { return (l + r) / 2 }
        return l ?? r
    }
    
    func setVolume(device: ADID, value: Float) {
        let v = max(0, min(1, value))
        if setV(device: device, chan: kAudioObjectPropertyElementMain, value: v) { return }
        _ = setV(device: device, chan: 1, value: v)
        _ = setV(device: device, chan: 2, value: v)
    }
    
    private func hasOutput(id: AOID) -> Bool {
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var sz: UInt32 = 0
        if AudioObjectGetPropertyDataSize(id, &a, 0, nil, &sz) != noErr || sz == 0 { return false }
        
        let p = UnsafeMutablePointer<AudioBufferList>.allocate(capacity: Int(sz))
        defer { p.deallocate() }
        
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &sz, p) == noErr else { return false }
        return UnsafeMutableAudioBufferListPointer(p).reduce(0) { $0 + Int($1.mNumberChannels) } > 0
    }
    
    private func getString(id: AOID, sel: AudioObjectPropertySelector) -> String? {
        var a = AudioObjectPropertyAddress(
            mSelector: sel,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var sz: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &a, 0, nil, &sz) == noErr else { return nil }
        
        var s: Unmanaged<CFString>?
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &sz, &s) == noErr, let str = s?.takeRetainedValue() else { return nil }
        return str as String
    }
    
    private func readV(device: ADID, chan: UInt32) -> Float? {
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: chan
        )
        var v = Float32(0), sz = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectGetPropertyData(device, &a, 0, nil, &sz, &v) == noErr ? Float(v) : nil
    }
    
    private func setV(device: ADID, chan: UInt32, value: Float) -> Bool {
        var a = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: chan
        )
        var set: DarwinBoolean = false
        guard AudioObjectIsPropertySettable(device, &a, &set) == noErr, set.boolValue else { return false }
        
        var v = Float32(value), sz = UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(device, &a, 0, nil, sz, &v) == noErr
    }
}

// Shared global controller for media keys
var globalVolumeController: VolumeController?
var appSettings = AppSettings.load()

@main
struct SyncVoldApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        WindowGroup {
            ContentView()
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    // Save before quit
                    globalVolumeController?.saveSettings()
                }
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About SyncVold") {
                    let alert = NSAlert()
                    alert.messageText = "SyncVold v1.0"
                    alert.informativeText = """
                    Advanced Audio Volume Synchronizer
                    
                    Made for a buddy, paid in two packs. Parts of it may misbehave; that's a feature. Take it as-is. Complaints? Branch it, champ. Need the A-team? terabitlab.com - efficient Moldovan engineering, wallet-friendly.
                    """
                    alert.alertStyle = .informational
                    alert.runModal()
                }
            }
            
            // Replace default Quit with our custom one
            CommandGroup(replacing: .appTermination) {
                Button("Quit SyncVold") {
                    if let appDelegate = NSApp.delegate as? AppDelegate {
                        appDelegate.quitApp()
                    }
                }
                .keyboardShortcut("q")
            }
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    var mainWindow: NSWindow?
    var eventTap: CFMachPort?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Silent startup - no window, no notifications
        NSApp.setActivationPolicy(.accessory)  // Menu bar only
        
        setupMenuBar()
        setupMediaKeyListener()
        setupLoginItem()
        
        // Show window only if requested in settings
        if appSettings.showWindowAtLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self.showMainWindow()
            }
        }
        
        log("SyncVold started silently")
    }
    
    func setupLoginItem() {
        // Setup auto-launch at login if needed
        if appSettings.startAtLogin {
            let appPath = Bundle.main.bundlePath
            let script = """
            tell application "System Events"
                if not (exists login item "SyncVold") then
                    make login item at end with properties {path:"\(appPath)", hidden:false}
                end if
            end tell
            """
            
            if let appleScript = NSAppleScript(source: script) {
                var error: NSDictionary?
                appleScript.executeAndReturnError(&error)
                if error == nil {
                    log("Auto-launch at login enabled")
                }
            }
        }
    }
    
    func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem?.button {
            button.image = NSImage(systemSymbolName: "speaker.wave.3.fill", accessibilityDescription: "SyncVold")
        }
        
        updateMenuBar()
    }
    
    func updateMenuBar() {
        let menu = NSMenu()
        
        // Status
        if let controller = globalVolumeController {
            let statusText = controller.isRunning ? "Syncing \(controller.selectedDevices.count) devices" : "Sync inactive"
            let statusItem = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
            statusItem.isEnabled = false
            menu.addItem(statusItem)
            menu.addItem(NSMenuItem.separator())
            
            // Quick toggle
            if controller.isRunning {
                menu.addItem(NSMenuItem(title: "Stop Sync", action: #selector(toggleSync), keyEquivalent: "s"))
            } else {
                menu.addItem(NSMenuItem(title: "Start Sync", action: #selector(toggleSync), keyEquivalent: "s"))
            }
            menu.addItem(NSMenuItem.separator())
        }
        
        menu.addItem(NSMenuItem(title: "Show Settings", action: #selector(showMainWindow), keyEquivalent: "o"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit SyncVold", action: #selector(quitApp), keyEquivalent: "q"))
        statusItem?.menu = menu
    }
    
    @objc func toggleSync() {
        guard let controller = globalVolumeController else { return }
        if controller.isRunning {
            controller.stop()
        } else {
            controller.start()
        }
        updateMenuBar()
    }
    
    func setupMediaKeyListener() {
        // Use NSEvent monitoring for media keys (more reliable than CGEvent tap)
        NSEvent.addGlobalMonitorForEvents(matching: .systemDefined) { event in
            AppDelegate.handleMediaKey(event: event)
        }
        
        // Also add local monitor to catch events when app is focused
        NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { event in
            let handled = AppDelegate.handleMediaKey(event: event)
            return handled ? nil : event
        }
        
        log("Media key listener enabled (NSEvent monitor)")
    }
    
    @discardableResult
    static func handleMediaKey(event: NSEvent) -> Bool {
        guard event.type == .systemDefined, event.subtype.rawValue == 8 else {
            return false
        }
        
        let data = event.data1
        let keyCode = Int((data & 0xFFFF0000) >> 16)
        let keyFlags = (data & 0x0000FFFF)
        let keyState = (keyFlags & 0xFF00) >> 8
        let keyPressed = (keyState == 0xA)
        
        // Debug logging
        log("Media key detected: keyCode=\(keyCode), keyPressed=\(keyPressed)")
        
        guard keyPressed else { return false }
        
        let NX_KEYTYPE_SOUND_UP: Int = 0
        let NX_KEYTYPE_SOUND_DOWN: Int = 1
        let NX_KEYTYPE_MUTE: Int = 7
        
        guard let controller = globalVolumeController else { 
            log("No volume controller available")
            return false 
        }
        
        // If sync is not running but we have selected devices, auto-start it
        if !controller.isRunning && !controller.selectedDevices.isEmpty {
            log("Auto-starting sync from media key")
            DispatchQueue.main.async {
                controller.start()
            }
        }
        
        // Only handle media keys if we have devices selected
        guard !controller.selectedDevices.isEmpty else { 
            log("No devices selected")
            return false 
        }
        
        let step: Float = controller.preciseMode ? 0.01 : 0.05
        
        switch keyCode {
        case NX_KEYTYPE_SOUND_UP:
            let newVolume = min(controller.currentVolume + step, 1.0)
            log("VOLUME UP: \(controller.currentVolume) -> \(newVolume)")
            DispatchQueue.main.async {
                controller.setVolume(newVolume)
            }
            log("Applied volume UP to \(controller.selectedDevices.count) devices at \(Int(newVolume * 100))%")
            return true
            
        case NX_KEYTYPE_SOUND_DOWN:
            let newVolume = max(controller.currentVolume - step, 0.0)
            log("VOLUME DOWN: \(controller.currentVolume) -> \(newVolume)")
            DispatchQueue.main.async {
                controller.setVolume(newVolume)
            }
            log("Applied volume DOWN to \(controller.selectedDevices.count) devices at \(Int(newVolume * 100))%")
            return true
            
        case NX_KEYTYPE_MUTE:
            log("MUTE pressed")
            DispatchQueue.main.async {
                controller.setVolume(0.0)
            }
            log("Muted all \(controller.selectedDevices.count) devices")
            return true
            
        default:
            log("Unknown media key: \(keyCode)")
            break
        }
        
        return false
    }
    
    @objc func showMainWindow() {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        
        for window in NSApp.windows {
            if window.title.contains("SyncVold") {
                window.makeKeyAndOrderFront(nil)
                mainWindow = window
                return
            }
        }
    }
    
    @objc func quitApp() {
        // Ask for confirmation
        let alert = NSAlert()
        alert.messageText = "Really Quit SyncVold?"
        alert.informativeText = "This will stop all volume synchronization.\n\nTip: Just close the window to keep it running in the menu bar."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: false)
                CFMachPortInvalidate(tap)
            }
            
            // Save settings before quitting
            globalVolumeController?.saveSettings()
            
            NSApplication.shared.terminate(nil)
        }
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // NEVER terminate - keep running in menu bar
        NSApp.setActivationPolicy(.accessory)
        return false
    }
    
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Prevent accidental quit via Cmd+Q
        let alert = NSAlert()
        alert.messageText = "Really Quit SyncVold?"
        alert.informativeText = "This will stop all volume synchronization.\n\nTip: Just close the window to keep it running in the menu bar."
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Keep Running")
        alert.alertStyle = .warning
        
        let response = alert.runModal()
        return response == .alertFirstButtonReturn ? .terminateNow : .terminateCancel
    }
}

struct ContentView: View {
    @StateObject private var controller = VolumeController()
    
    init() {
        // Make controller globally accessible for media keys
    }
    
    var body: some View {
        VStack(spacing: 20) {
            // Header
            HStack {
                Image(systemName: "speaker.wave.3.fill")
                    .font(.system(size: 40))
                    .foregroundColor(.blue)
                
                VStack(alignment: .leading) {
                    Text("SyncVold")
                        .font(.title)
                        .bold()
                    Text("Synchronize volume across multiple audio devices")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding()
            
            Divider()
            
            // Quick Options
            VStack(spacing: 8) {
                HStack {
                    Toggle("Sync ALL audio outputs", isOn: $controller.syncAllOutputs)
                        .onChange(of: controller.syncAllOutputs) { newValue in
                            if newValue {
                                controller.selectedDevices = Set(controller.devices)
                                log("All outputs selected: \(controller.devices.count) devices")
                            }
                            controller.saveSettings()
                        }
                    
                    Spacer()
                }
                
                HStack {
                    Toggle("Auto-start sync at launch", isOn: $controller.autoStartSync)
                        .onChange(of: controller.autoStartSync) { newValue in
                            controller.saveSettings()
                            log(newValue ? "Auto-start enabled" : "Auto-start disabled")
                        }
                    
                    Spacer()
                }
                
                HStack {
                    Toggle("Resume last sync state", isOn: $controller.resumeLastState)
                        .onChange(of: controller.resumeLastState) { newValue in
                            controller.saveSettings()
                            log(newValue ? "Will resume last state" : "Manual start only")
                        }
                    
                    Spacer()
                }
                
                if controller.isRunning {
                    HStack {
                        Toggle("Precise mode (1% volume steps)", isOn: $controller.preciseMode)
                            .onChange(of: controller.preciseMode) { _ in
                                controller.saveSettings()
                            }
                        
                        Spacer()
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Color.blue.opacity(0.1))
            .cornerRadius(8)
            .padding(.horizontal)
            
            // Device Selection
            VStack(alignment: .leading, spacing: 10) {
                Text("Select Audio Devices to Synchronize:")
                    .font(.headline)
                
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        if controller.devices.isEmpty {
                            Text("No audio devices found")
                                .foregroundColor(.secondary)
                                .padding()
                        } else {
                            ForEach(controller.devices) { device in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Toggle("", isOn: Binding(
                                            get: { controller.selectedDevices.contains(device) },
                                            set: { selected in
                                                if selected {
                                                    controller.selectedDevices.insert(device)
                                                } else {
                                                    controller.selectedDevices.remove(device)
                                                }
                                                controller.saveSettings()
                                            }
                                        ))
                                        .toggleStyle(.checkbox)
                                        
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(device.name)
                                                .font(.body)
                                            Text(device.uid)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                        
                                        Spacer()
                                    }
                                    
                                    // Volume offset for this device
                                    if controller.selectedDevices.contains(device) {
                                        HStack(spacing: 8) {
                                            Text("Offset:")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                            
                                            Slider(
                                                value: Binding(
                                                    get: { controller.deviceOffsets[device.uid] ?? 0.0 },
                                                    set: { controller.setDeviceOffset(device, offset: $0) }
                                                ),
                                                in: -0.3...0.3
                                            )
                                            .frame(width: 120)
                                            
                                            let offset = controller.deviceOffsets[device.uid] ?? 0.0
                                            Text(offset >= 0 ? "+\(Int(offset * 100))%" : "\(Int(offset * 100))%")
                                                .font(.caption)
                                                .foregroundColor(offset > 0 ? .green : (offset < 0 ? .orange : .secondary))
                                                .frame(width: 40)
                                        }
                                        .padding(.leading, 24)
                                    }
                                }
                                .padding(.horizontal)
                                .padding(.vertical, 6)
                                .background(controller.selectedDevices.contains(device) ? Color.blue.opacity(0.05) : Color.clear)
                                .cornerRadius(6)
                            }
                        }
                    }
                }
                .frame(height: 200)
                .background(Color(NSColor.textBackgroundColor))
                .cornerRadius(8)
            }
            .padding(.horizontal)
            
            // Volume Control
            VStack(spacing: 10) {
                HStack {
                    Text("Master Volume:")
                        .font(.headline)
                    Spacer()
                    Text("\(Int(controller.currentVolume * 100))%")
                        .font(.title2)
                        .bold()
                        .foregroundColor(.blue)
                }
                
                HStack(spacing: 15) {
                    Image(systemName: "speaker.fill")
                        .foregroundColor(.secondary)
                    
                    Slider(value: $controller.currentVolume, in: 0...1)
                        .disabled(!controller.isRunning)
                        .onChange(of: controller.currentVolume) { newValue in
                            if controller.isRunning {
                                controller.applyVolume(newValue)
                            }
                        }
                    
                    Image(systemName: "speaker.wave.3.fill")
                        .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal)
            
            // Control Buttons
            HStack(spacing: 20) {
                Button(action: {
                    if controller.isRunning {
                        controller.stop()
                    } else {
                        controller.start()
                    }
                }) {
                    HStack {
                        Image(systemName: controller.isRunning ? "stop.circle.fill" : "play.circle.fill")
                        Text(controller.isRunning ? "Stop Sync" : "Start Sync")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(controller.isRunning ? Color.red : Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(10)
                }
                .disabled(controller.selectedDevices.isEmpty)
                
                Button(action: { controller.refreshDevices() }) {
                    HStack {
                        Image(systemName: "arrow.clockwise")
                        Text("Refresh")
                    }
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.gray.opacity(0.2))
                    .cornerRadius(10)
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal)
            
            // Status
            if controller.isRunning {
                VStack(spacing: 4) {
                    HStack {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 10, height: 10)
                        Text("Syncing \(controller.selectedDevices.count) devices • Use Volume +/- keys")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    
                    if controller.currentVolume <= 0.001 {
                        HStack {
                            Image(systemName: "speaker.slash.fill")
                                .foregroundColor(.red)
                            Text("All devices muted (safety)")
                                .font(.caption2)
                                .foregroundColor(.red)
                        }
                    }
                }
            } else {
                Text("Tip: Enable 'Sync ALL' to control all outputs at once")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }
            
            Spacer()
            
            // Credits
            VStack(spacing: 3) {
                Divider()
                    .padding(.vertical, 8)
                
                VStack(spacing: 2) {
                    Text("Made for a buddy, paid in two packs. Parts of it may misbehave; that's a feature.")
                        .font(.system(size: 9))
                        .foregroundColor(.secondary.opacity(0.6))
                        .multilineTextAlignment(.center)
                    
                    Text("Take it as-is. Complaints? Branch it, champ.")
                        .font(.system(size: 9))
                        .foregroundColor(.secondary.opacity(0.6))
                        .multilineTextAlignment(.center)
                    
                    HStack(spacing: 3) {
                        Text("Need the A-team?")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary.opacity(0.6))
                        
                        Link("terabitlab.com", destination: URL(string: "https://terabitlab.com")!)
                            .font(.system(size: 9))
                            .foregroundColor(.blue.opacity(0.7))
                        
                        Text("- efficient Moldovan engineering, wallet-friendly.")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary.opacity(0.6))
                    }
                }
            }
            .padding(.bottom, 8)
            .padding(.horizontal)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            controller.refreshDevices()
            // Set global controller for media keys
            globalVolumeController = controller
        }
        .onDisappear {
            // Save settings when closing
            controller.saveSettings()
        }
    }
}

class VolumeController: ObservableObject {
    @Published var devices: [AudioDev] = []
    @Published var selectedDevices: Set<AudioDev> = []
    @Published var deviceOffsets: [String: Float] = [:]  // UID -> offset
    @Published var currentVolume: Float = 0.5
    @Published var isRunning: Bool = false
    @Published var syncAllOutputs: Bool = false
    @Published var autoStartSync: Bool = true
    @Published var resumeLastState: Bool = true
    @Published var preciseMode: Bool = false
    
    private var volumeListener: AudioObjectPropertyListenerBlock?
    private var activityLog: [String] = []
    
    init() {
        loadSettings()
    }
    
    func loadSettings() {
        currentVolume = appSettings.masterVolume
        syncAllOutputs = appSettings.syncAllOutputs
        autoStartSync = appSettings.autoStartSync
        resumeLastState = appSettings.lastSyncState
        
        // Load device offsets
        for deviceSetting in appSettings.selectedDevices {
            deviceOffsets[deviceSetting.uid] = deviceSetting.volumeOffset
        }
        
        log("Settings loaded from disk")
    }
    
    func saveSettings() {
        var settings = AppSettings.load()
        settings.masterVolume = currentVolume
        settings.syncAllOutputs = syncAllOutputs
        settings.autoStartSync = autoStartSync
        settings.lastSyncState = isRunning
        settings.preciseMode = preciseMode
        settings.resumeLastState = resumeLastState
        
        // Save selected devices with offsets
        settings.selectedDevices = selectedDevices.map { device in
            DeviceSettings(
                uid: device.uid,
                name: device.name,
                volumeOffset: deviceOffsets[device.uid] ?? 0.0,
                isEnabled: true
            )
        }
        
        settings.save()
    }
    
    func refreshDevices() {
        devices = CoreAudioCtl.shared.allDevices().filter { $0.hasOutput }
        
        // Auto-select all if syncAllOutputs is enabled
        if syncAllOutputs {
            selectedDevices = Set(devices)
        } else {
            // Restore previously selected devices
            let savedUIDs = Set(appSettings.selectedDevices.map { $0.uid })
            selectedDevices = Set(devices.filter { savedUIDs.contains($0.uid) })
        }
        
        // Auto-start if enabled and was running before
        if autoStartSync && resumeLastState && appSettings.lastSyncState && !selectedDevices.isEmpty {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                self?.start()
                log("Auto-resumed previous sync state")
            }
        }
    }
    
    func start() {
        guard !selectedDevices.isEmpty else { 
            log("Warning: No devices selected")
            return 
        }
        
        // Read current volume from default device
        if let def = CoreAudioCtl.shared.defaultOutput(),
           let vol = CoreAudioCtl.shared.readVolume(device: def) {
            currentVolume = vol
        }
        
        // Apply to all selected devices
        applyVolume(currentVolume)
        
        // Setup listener for default device volume changes
        setupVolumeListener()
        
        isRunning = true
        saveSettings()
        log("Started syncing \(selectedDevices.count) devices")
        
        // Update menu bar
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.updateMenuBar()
        }
    }
    
    func stop() {
        removeVolumeListener()
        isRunning = false
        saveSettings()
        log("Stopped syncing")
        
        // Update menu bar
        if let appDelegate = NSApp.delegate as? AppDelegate {
            appDelegate.updateMenuBar()
        }
    }
    
    func applyVolume(_ volume: Float) {
        // Safety: if master volume is 0, force ALL to 0
        if volume <= 0.001 {
            for device in selectedDevices {
                CoreAudioCtl.shared.setVolume(device: device.id, value: 0.0)
            }
            return
        }
        
        // Apply volume with individual offsets
        for device in selectedDevices {
            let offset = deviceOffsets[device.uid] ?? 0.0
            var adjustedVolume = volume + offset
            
            // Clamp to valid range
            adjustedVolume = max(0.0, min(1.0, adjustedVolume))
            
            CoreAudioCtl.shared.setVolume(device: device.id, value: adjustedVolume)
        }
    }
    
    // Public method for media key control
    func setVolume(_ volume: Float) {
        DispatchQueue.main.async { [weak self] in
            self?.currentVolume = volume
            self?.applyVolume(volume)
            self?.saveSettings()
        }
    }
    
    func setDeviceOffset(_ device: AudioDev, offset: Float) {
        deviceOffsets[device.uid] = max(-1.0, min(1.0, offset))
        if isRunning {
            applyVolume(currentVolume)
        }
        saveSettings()
    }
    
    private func setupVolumeListener() {
        guard let def = CoreAudioCtl.shared.defaultOutput() else { return }
        
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        
        volumeListener = { [weak self] _, _ in
            DispatchQueue.main.async {
                if let vol = CoreAudioCtl.shared.readVolume(device: def) {
                    self?.currentVolume = vol
                    self?.applyVolume(vol)
                }
            }
        }
        
        AudioObjectAddPropertyListenerBlock(def, &address, DispatchQueue.main, volumeListener!)
    }
    
    private func removeVolumeListener() {
        // Note: In production, properly remove listener
        volumeListener = nil
    }
}

extension AudioDev: Identifiable {}
