import AppKit
import ServiceManagement
import SwiftUI

final class SettingsState: ObservableObject {
    @Published var monitor: Any?
    @Published var shortcutNote = ""
    @Published var opensAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginNote = ""
}

struct SettingsView: View {
    @ObservedObject var state: SettingsState
    @ObservedObject var preferences: Preferences
    @ObservedObject var store: Store
    /// Turns the shortcut off while a new one is being recorded.
    let onRecording: (Bool) -> Void
    /// Returns false if macOS refuses the shortcut.
    let onShortcut: (Shortcut) -> Bool

    var body: some View {
        Form {
            Section("Things come back at") {
                DatePicker("First review", selection: reviewTime(0), displayedComponents: .hourAndMinute)
                DatePicker("Second review", selection: reviewTime(1), displayedComponents: .hourAndMinute)
                Toggle("Weekdays only", isOn: $preferences.schedule.weekdaysOnly)
                Toggle("Arrive face down until clicked", isOn: $preferences.arrivesFaceDown)
            }
            Section("Capture") {
                LabeledContent("Shortcut") {
                    Button(state.monitor == nil ? preferences.shortcut.label : "Press keys…") {
                        if state.monitor == nil { startRecording() } else { stopRecording() }
                    }
                }
                if !state.shortcutNote.isEmpty { note(state.shortcutNote) }
            }
            Section("General") {
                Toggle("Open at login", isOn: Binding(get: { state.opensAtLogin }, set: { setLogin($0) }))
                if !state.loginNote.isEmpty { note(state.loginNote) }
                LabeledContent("Notes you decided on",
                               value: "\(store.data.notesDecided ?? 0) of \(store.data.notesReturned ?? 0)")
                LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                Button("Show my data in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([store.fileURL])
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 540)
        .onDisappear { if state.monitor != nil { stopRecording() } }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.caption).foregroundColor(.secondary)
    }

    private func reviewTime(_ index: Int) -> Binding<Date> {
        Binding(get: {
            let minutes = preferences.schedule.minutes[index]
            return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60,
                                         second: 0, of: Date()) ?? Date()
        }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            preferences.schedule.minutes[index] = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
        })
    }

    private func startRecording() {
        state.shortcutNote = "Include Control, Option or Command. Esc cancels."
        onRecording(true)
        state.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                stopRecording()
            } else if let shortcut = Shortcut(event: event) {
                stopRecording()
                if !onShortcut(shortcut) {
                    state.shortcutNote = "\(shortcut.label) is not available. Try another."
                }
            }
            return nil
        }
    }

    private func stopRecording() {
        if let monitor = state.monitor { NSEvent.removeMonitor(monitor) }
        state.monitor = nil
        state.shortcutNote = ""
        onRecording(false)
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            state.loginNote = ""
        } catch {
            state.loginNote = "macOS did not allow that: \(error.localizedDescription)"
        }
        state.opensAtLogin = SMAppService.mainApp.status == .enabled
    }
}
