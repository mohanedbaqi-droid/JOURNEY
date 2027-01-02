import ActivityKit
import SwiftUI
import WidgetKit

/// Separate from the normal Home Screen widget: ActivityKit carries the data
/// from the host app, even when App Group file sharing is unavailable.
struct JourneyVehicleLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: JourneyActivityAttributes.self) { context in
            // A Live Activity is one system-managed surface, not two separately
            // resizable widgets. Let the owner choose which content density the
            // app sends to the extension through the ActivityKit state.
            let compact = context.state.layoutStyle == "compact"
            let look = JourneyThemeLook.named(context.state.theme)
            let accent = look?.accent ?? .cyan
            VStack(alignment: .leading, spacing: compact ? 5 : 6) {
                HStack(spacing: 7) {
                    Image(systemName: "car.side.fill")
                        .font(.system(size: compact ? 14 : 16, weight: .bold))
                        .foregroundStyle(accent)
                    Text("SAYARTI IQ")
                        .font(.system(size: compact ? 16 : 18, weight: .heavy, design: .rounded))
                    if context.state.demoMode {
                        Text("DEMO")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.orange)
                    }
                    Spacer(minLength: 3)
                    Label(context.state.online ? "ONLINE" : "OFFLINE",
                          systemImage: context.state.online ? "checkmark.circle.fill" : "antenna.radiowaves.left.and.right.slash")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(context.state.online ? accent : .orange)
                }

                if compact {
                    // Compact: one row for the essentials, one for the controls.
                    HStack(spacing: 7) {
                        Label(context.state.locked.map { $0 ? lt(context.state, "مقفلة", "Locked") : lt(context.state, "مفتوحة", "Unlocked") } ?? "—",
                              systemImage: context.state.locked == true ? "lock.fill" : "lock.open.fill")
                        Spacer(minLength: 0)
                        Label(context.state.engineRunning.map { $0 ? lt(context.state, "شغال", "Running") : lt(context.state, "مطفأ", "Off") } ?? "—",
                              systemImage: "engine.combustion.fill")
                        Spacer(minLength: 0)
                        Label("\(context.state.openDoorCount)", systemImage: "door.left.hand.open")
                            .foregroundStyle(context.state.openDoorCount > 0 ? .orange : accent)
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .padding(.vertical, 5)
                } else {
                    // Detailed: larger readouts with lighting, signals and
                    // reading timestamp, using the height iOS actually grants.
                    HStack(spacing: 7) {
                        metric(context.state.locked.map { $0 ? lt(context.state, "مقفلة", "Locked") : lt(context.state, "مفتوحة", "Unlocked") } ?? "—",
                               caption: lt(context.state, "القفل", "Lock"),
                               icon: context.state.locked == true ? "lock.fill" : "lock.open.fill", tint: accent)
                        metric(context.state.engineRunning.map { $0 ? lt(context.state, "شغال", "Running") : lt(context.state, "مطفأ", "Off") } ?? "—",
                               caption: lt(context.state, "المحرك", "Engine"), icon: "engine.combustion.fill", tint: accent)
                        metric("\(context.state.openDoorCount)",
                               caption: lt(context.state, "أبواب مفتوحة", "Open doors"), icon: "door.left.hand.open", tint: accent)
                        metric(context.state.rpm.map(String.init) ?? "—",
                               caption: "RPM", icon: "gauge.with.dots.needle.67percent", tint: accent)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "lightbulb.fill")
                            .foregroundStyle(context.state.lowBeam == true ? accent : .gray)
                        Text(context.state.lowBeam.map { $0 ? lt(context.state, "أيت شغال", "Headlights on") : lt(context.state, "أيت مطفأ", "Headlights off") } ?? "—")
                        Image(systemName: "arrow.turn.up.left")
                            .foregroundStyle(context.state.leftTurn == true ? .orange : .gray)
                        Image(systemName: "arrow.turn.up.right")
                            .foregroundStyle(context.state.rightTurn == true ? .orange : .gray)
                        Spacer(minLength: 0)
                        if let at = context.state.lastReading {
                            Text(at, style: .time).foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                }

                // Both sizes retain the lock and unlock LiveActivityIntents.
                // iOS may require device unlock before a real control runs.
                HStack(spacing: 9) {
                    Button(intent: JourneyActivityUnlockIntent(deviceID: context.attributes.vehicleID)) {
                        controlLabel(lt(context.state, "فتح", "Unlock"), systemName: "lock.open.fill", tint: accent)
                    }
                    .buttonStyle(.plain)
                    .disabled(!context.state.online && !context.state.demoMode)

                    Button(intent: JourneyActivityLockIntent(deviceID: context.attributes.vehicleID)) {
                        controlLabel(lt(context.state, "قفل", "Lock"), systemName: "lock.fill", tint: .orange)
                    }
                    .buttonStyle(.plain)
                    .disabled(!context.state.online && !context.state.demoMode)
                }
                .frame(height: 40)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, compact ? 8 : 9)
            .foregroundStyle(look?.ink ?? .white)
            .activityBackgroundTint(look?.top ?? Color(red: 0.035, green: 0.09, blue: 0.13))
            .activitySystemActionForegroundColor(accent)
            .widgetURL(URL(string: "journeycontrol://widget/open"))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("SAYARTI IQ", systemImage: "car.fill").foregroundStyle(JourneyThemeLook.named(context.state.theme)?.accent ?? .cyan)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.demoMode ? "DEMO" : (context.state.online ? "LIVE" : "OFFLINE"))
                        .foregroundStyle(context.state.demoMode ? .orange : (JourneyThemeLook.named(context.state.theme)?.accent ?? .cyan))
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.locked.map { $0 ? lt(context.state, "مقفلة", "Locked") : lt(context.state, "مفتوحة", "Unlocked") } ?? "—")
                        Spacer()
                        Text(context.state.engineRunning == true ? lt(context.state, "محرك شغال", "Engine running") : lt(context.state, "محرك مطفأ", "Engine off"))
                        Spacer()
                        Text("\(context.state.openDoorCount) " + lt(context.state, "أبواب", "doors"))
                    }
                    .font(.caption)
                }
            } compactLeading: {
                Image(systemName: "car.fill").foregroundStyle(JourneyThemeLook.named(context.state.theme)?.accent ?? .cyan)
            } compactTrailing: {
                Image(systemName: context.state.locked == nil ? "questionmark.circle" : (context.state.locked == true ? "lock.fill" : "lock.open.fill"))
                    .foregroundStyle(JourneyThemeLook.named(context.state.theme)?.accent ?? .cyan)
            } minimal: {
                Image(systemName: "car.fill").foregroundStyle(JourneyThemeLook.named(context.state.theme)?.accent ?? .cyan)
            }
            .widgetURL(URL(string: "journeycontrol://widget/open"))
        }
    }

    private func controlLabel(_ label: String, systemName: String, tint: Color) -> some View {
        HStack(spacing: 8) {
            Image(systemName: systemName).font(.system(size: 16, weight: .bold))
            Text(label).font(.system(size: 15, weight: .bold))
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity, minHeight: 40)
        .background(tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 11))
        .overlay {
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(tint.opacity(0.42), lineWidth: 1)
        }
    }

    private func metric(_ value: String, caption: String, icon: String, tint: Color) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint)
            Text(value).font(.system(size: 14, weight: .bold)).lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(caption).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }
}

private func lt(_ state: JourneyActivityAttributes.ContentState, _ ar: String, _ en: String) -> String {
    JourneyI18n.pick(ar, en, code: state.language ?? "ar")
}
