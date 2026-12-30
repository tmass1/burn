import SwiftUI

/// Which notifications Burn sends, shown as the banners they'd be, each beside the control that changes it.
struct AlertsPane: View {
    @State private var settings = Preferences.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SettingsPage {
            SettingsSection(nil) {
                SettingsRow("Alerts") {
                    SettingsSwitch("Alerts", isOn: $settings.notificationsEnabled)
                        .onChange(of: settings.notificationsEnabled) { _, on in if on { Alerts.shared.requestAuthorization() } }
                }
                .help("Burn also says when a sign-in expires and when an update is ready.")
            }
            if settings.notificationsEnabled {
                SettingsSection(nil) {
                    VStack(spacing: 0) { banners }
                        .padding(.vertical, 5)
                }
                SettingsSection(nil) { quietHours }
            }
        }
    }

    private var multiple: String { Baseline.multipleText(settings.surgeMultiple) }

    @ViewBuilder
    private var banners: some View {
        SampleBanner(title: "ChatGPT session nearly out", text: "\(settings.notifyThresholdPercent)% used, resets in 1h 12m") {
            SelectMenu(title: "at \(settings.notifyThresholdPercent)%", entries: [60, 75, 85, 95].map { percent in
                SelectEntry(title: "at \(percent)%", checked: settings.notifyThresholdPercent == percent) { settings.notifyThresholdPercent = percent }
            }, label: "Nearly out")
        }
        SampleBanner(title: "Personal session runs out before it resets", text: "Out in 26m, resets in 2h 10m", isOn: settings.notifyOnPace) {
            SettingsSwitch("Runs out before it resets", isOn: $settings.notifyOnPace)
        }
        .help("Sent once at least half is used.")
        SampleBanner(title: "Studio has room again", text: "Session reset, 3% used", isOn: settings.notifyOnReset) {
            SettingsSwitch("Has room again", isOn: $settings.notifyOnReset)
        }
        .help("Sent when a window that was getting low resets.")
        SampleBanner(title: "Personal is burning \(multiple) your usual", text: "28% an hour now", isOn: settings.notifyOnSurge) {
            if settings.notifyOnSurge {
                SelectMenu(title: multiple, entries: Preferences.surgeMultiples.map { multiple in
                    SelectEntry(title: Baseline.multipleText(multiple), checked: settings.surgeMultiple == multiple) { settings.surgeMultiple = multiple }
                }, label: "Times your usual")
            }
            SettingsSwitch("Burning faster than usual", isOn: $settings.notifyOnSurge)
        }
        .help("Compared with your own past week. Also covers a Claude model doing \(multiple) a typical day's work in Claude Code.")
    }

    private var quietHours: some View {
        SettingsRow("Quiet hours") {
            HStack(spacing: 6) {
                if settings.quietHoursEnabled {
                    SelectMenu(title: Self.hourLabel(settings.quietStartMinute),
                               entries: Self.hourEntries(picked: settings.quietStartMinute) { settings.quietStartMinute = $0 }, label: "Quiet from")
                    Text("to").font(.system(size: 11)).foregroundStyle(Palette.resolve(scheme).muted)
                    SelectMenu(title: Self.hourLabel(settings.quietEndMinute),
                               entries: Self.hourEntries(picked: settings.quietEndMinute) { settings.quietEndMinute = $0 }, label: "Quiet until")
                }
                SettingsSwitch("Quiet hours", isOn: $settings.quietHoursEnabled)
            }
            .fixedSize()
        }
        .help("No banners between these hours.")
    }

    /// "10 PM", "8 AM" — whole hours are all quiet hours need.
    private static func hourLabel(_ minute: Int) -> String {
        let hour = (minute / 60) % 24
        let f = DateFormatter()
        f.locale = .current
        f.setLocalizedDateFormatFromTemplate("j")
        return f.string(from: Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: .now) ?? .now)
    }

    private static func hourEntries(picked: Int, _ pick: @escaping (Int) -> Void) -> [SelectEntry] {
        (0..<24).map { hour in SelectEntry(title: hourLabel(hour * 60), checked: hour == picked / 60) { pick(hour * 60) } }
    }
}

/// A notification as macOS would show it, with demo names, beside its control. Dimmed while it's switched off.
private struct SampleBanner<Control: View>: View {
    var title: String
    var text: String
    var isOn = true
    @ViewBuilder var control: Control

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let p = Palette.resolve(scheme)
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        HStack(spacing: 10) {
            HStack(spacing: 9) {
                AppTile(size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(p.ink)
                    Text(text)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(p.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(p.track, in: shape)
            .overlay(shape.strokeBorder(p.divider, lineWidth: 1))
            .opacity(isOn ? 1 : 0.42)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isOn)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Example: \(title). \(text)")
            HStack(spacing: 8) { control }
                .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .contentShape(Rectangle())
    }
}
