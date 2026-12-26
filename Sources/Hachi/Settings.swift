import Foundation
import Observation
import SwiftUI

/// How the picture is shaped in the window.
enum ScreenAspect: String, CaseIterable, Identifiable {
    /// 4:3, as games were drawn to be seen on a TV.
    case television
    /// Square pixels: 256×240 shown as 16:15.
    case pixel

    var id: String { rawValue }

    var ratio: CGFloat {
        switch self {
        case .television: 4.0 / 3.0
        case .pixel: 16.0 / 15.0
        }
    }

    var title: LocalizedStringKey {
        switch self {
        case .television: "TV (4:3)"
        case .pixel: "Square pixels (16:15)"
        }
    }
}

/// App-wide settings, kept in UserDefaults.
@MainActor @Observable
final class AppSettings {
    static let shared = AppSettings()

    var aspect: ScreenAspect {
        didSet { UserDefaults.standard.set(aspect.rawValue, forKey: "screenAspect") }
    }

    private init() {
        aspect = UserDefaults.standard.string(forKey: "screenAspect").flatMap(ScreenAspect.init) ?? .television
    }
}

/// The Settings window (⌘,).
struct SettingsView: View {
    @Bindable var settings: AppSettings

    var body: some View {
        Form {
            Section("Display") {
                Picker("Screen shape", selection: $settings.aspect) {
                    ForEach(ScreenAspect.allCases) { aspect in
                        Text(aspect.title).tag(aspect)
                    }
                }
            }
            Section {
                Text("Game controllers connected to the Mac play controllers 1 and 2. ZL and ZR (the left and right triggers on controllers that aren’t Nintendo’s) slow the game down and speed it up.")
                    .foregroundStyle(.secondary)
            } header: {
                Text("Game Controllers")
            }
            Section {
                ForEach(KeyboardPad.legend, id: \.0) { button, keys in
                    LabeledContent(button.title, value: keys)
                }
            } header: {
                Text("Keyboard")
            }
        }
        .formStyle(.grouped)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}
