import Foundation
import CryptoKit
import CoreLocation
import MapKit
import SwiftUI
import WidgetKit
import UIKit
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var mqtt: MQTTService
    @EnvironmentObject private var proximity: ProximityMonitor
    @EnvironmentObject private var devices: DeviceStore
    @EnvironmentObject private var homeShortcuts: HomeScreenShortcutRouter
    @EnvironmentObject private var nfcStore: NFCCredentialStore
    @EnvironmentObject private var nfcRouter: NFCLaunchRouter
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var faceID = FaceIDAuthenticator()
    @State private var confirmStart = false
    @State private var pressedControlToken: String?
    @State private var showingDevices = false
    @State private var linkingCar: DeviceProfile?
    @State private var showingNotifications = false
    @ObservedObject private var notifLog = NotificationLog.shared
    @ObservedObject private var refuelPrompt = RefuelPrompt.shared
    @State private var showingLocalDiagnostics = false
    @State private var showingOBDStatus = false
    @State private var showingNFC = false
    @State private var showingHUD = false
    @State private var showingMap = false
    @State private var showingMQTTSettings = false
    @State private var showingKeylessEntry = false
    @State private var faceIDError: String?
    @State private var selectedTab = 0
    /// Finger x position while the tab-bar droplet is being dragged.
    @State private var tabDragX: CGFloat?
    @AppStorage("journey.demo.enabled") private var demoEnabled = false
    @AppStorage("journey.demo.locked") private var demoLocked = true
    @AppStorage("journey.demo.engine") private var demoEngine = false
    @AppStorage("journey.settings.appearance") private var appAppearance = "dark"
    @AppStorage(HomeTheme.key) private var homeThemeName = HomeTheme.classic.rawValue
    private var homeTheme: HomeTheme { (HomeTheme(rawValue: homeThemeName) ?? .classic).resolved }
    @AppStorage(HomeSection.orderKey) private var homeOrder = ""
    @AppStorage(HomeSection.hiddenKey) private var homeHidden = ""
    @AppStorage("journey.settings.textSize") private var appTextSize = "normal"
    @AppStorage("journey.settings.language") private var appLanguage = "ar"
    @AppStorage("journey.settings.speedUnit") private var appSpeedUnit = "kmh"
    @AppStorage("journey.settings.temperatureUnit") private var appTemperatureUnit = "c"

    private func appText(_ ar: String, _ en: String) -> String { JL(ar, en) }

    private var preferredScheme: ColorScheme? {
        if let fixed = homeTheme.scheme { return fixed }
        switch appAppearance {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    private var preferredDynamicType: DynamicTypeSize {
        switch appTextSize {
        case "small": return .small
        case "large": return .xLarge
        case "xlarge": return .xxLarge
        default: return .large
        }
    }

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            ZStack {
                JourneyWallpaperView()

                if demoEnabled {
                    JourneyIsolatedDemoView()
                } else {
                    // 2.4.185: with no car yet the app still opens on the main screen.
                    let device = devices.selectedDevice ?? DeviceProfile(name: JL("سيارتي", "My car"), deviceID: "")
                    let vehicle = mqtt.state(for: device.deviceID)
                    Group {
                        switch selectedTab {
                        case 4:
                            JourneyAppInfoView(vehicle: vehicle)
                        case 3:
                            OBDStatusView(vehicle: vehicle, deviceID: device.deviceID)
                                .environmentObject(mqtt)
                        case 1:
                            CarCareView(deviceID: device.deviceID, vehicle: vehicle, embedded: true)
                        case 2:
                            JourneyMapDashboardView(vehicle: vehicle, vehicleName: device.name, deviceID: device.deviceID)
                                .environmentObject(mqtt)
                        default:
                            overviewPage(device: device, vehicle: vehicle)
                        }
                    }
                    .id("\(homeThemeName)-\(homeTheme.rawValue)")
                    .safeAreaInset(edge: .top, spacing: 0) {
                        deviceHeader(device, vehicle: vehicle)
                            .padding(.horizontal)
                            .padding(.vertical, 8)
                            .background {
                                JourneyTheme.surface
                                    .ignoresSafeArea(edges: .top)
                            }
                            .overlay(alignment: .bottom) {
                                Rectangle().fill(homeTheme == .classic ? JourneyTheme.ink.opacity(0.08) : (homeTheme.accentColor ?? .cyan).opacity(0.6))
                                    .frame(height: homeTheme == .classic ? 0.5 : 1.5)
                            }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        // No opaque strip behind the bar: page content scrolls
                        // underneath, which is what makes the glass visible.
                        liquidTabBar
                    }
                    .tint(JourneyTheme.accent)
                    .fontDesign(homeTheme == .classic ? nil : homeTheme.fontDesign)
                    .onAppear { if !device.deviceID.isEmpty { mqtt.prepareBluetooth(for: device.deviceID) } }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showingNotifications) {
                NotificationCenterView()
                    .preferredColorScheme(preferredScheme)
            }
            .refuelChoice($refuelPrompt.request)
            .sheet(item: $linkingCar) { car in
                LinkDeviceView(car: car)
                    .environmentObject(devices)
                    .environmentObject(proximity)
                    .preferredColorScheme(preferredScheme)
            }
            .sheet(isPresented: $showingDevices) {
                ManageDevicesView()
                    .environmentObject(devices)
                    .environmentObject(proximity)
                    .preferredColorScheme(preferredScheme)
            }
            .sheet(isPresented: $showingLocalDiagnostics) {
                NavigationStack {
                    ESPStatusView(
                        vehicle: devices.selectedDevice.map { mqtt.state(for: $0.deviceID) } ?? VehicleState(),
                        bluetoothStatus: mqtt.bluetoothStatus,
                        deviceID: devices.selectedDevice?.deviceID
                    )
                        .navigationTitle(JL("حالة واتصال البورد", "Board status and connectivity"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(JL("إغلاق", "Close")) { showingLocalDiagnostics = false }
                            }
                        }
                }
            }
            .sheet(isPresented: $showingOBDStatus) {
                NavigationStack {
                    OBDStatusView(
                        vehicle: devices.selectedDevice.map { mqtt.state(for: $0.deviceID) } ?? VehicleState(),
                        deviceID: devices.selectedDevice?.deviceID
                    )
                    .environmentObject(mqtt)
                        .navigationTitle(JL("قراءة OBD عبر BLE", "OBD over BLE"))
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button(JL("إغلاق", "Close")) { showingOBDStatus = false }
                            }
                        }
                }
            }
            .sheet(isPresented: $showingNFC) {
                NFCAccessView {
                    showingNFC = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        nfcRouter.requestInAppTest()
                    }
                }
                .environmentObject(nfcStore)
            }
            .sheet(isPresented: $showingHUD) {
                NavigationStack {
                    HUDControlView(
                        vehicle: devices.selectedDevice.map { mqtt.state(for: $0.deviceID) } ?? VehicleState()
                    )
                    .navigationTitle(JL("شاشة HUD", "HUD display"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(JL("تم", "Done")) { showingHUD = false }
                        }
                    }
                }
                .preferredColorScheme(preferredScheme)
            }
            .sheet(isPresented: $showingMap) {
                NavigationStack {
                    JourneyMapDashboardView(
                        vehicle: devices.selectedDevice.map { mqtt.state(for: $0.deviceID) } ?? VehicleState(),
                        vehicleName: devices.selectedDevice?.name ?? "Sayarti IQ",
                        deviceID: devices.selectedDevice?.deviceID
                    )
                    .environmentObject(mqtt)
                }
                .preferredColorScheme(preferredScheme)
            }
            .sheet(isPresented: $showingMQTTSettings) {
                MQTTSettingsView()
                    .environmentObject(mqtt)
                    .preferredColorScheme(preferredScheme)
            }
            .sheet(isPresented: $showingKeylessEntry) {
                if let device = devices.selectedDevice {
                    KeylessEntrySettingsView(deviceID: device.deviceID)
                        .environmentObject(mqtt)
                        .preferredColorScheme(preferredScheme)
                }
            }
            .onAppear {
                mqtt.syncSelectedWidget(force: true)
                WidgetCenter.shared.reloadAllTimelines()
                mqtt.setDemoMode(demoEnabled)
                if !demoEnabled {
                    if let device = devices.selectedDevice { mqtt.prepareBluetooth(for: device.deviceID) }
                    if mqtt.isConfigured && mqtt.connection != .connected { mqtt.connect() }
                }
                if let shortcut = homeShortcuts.consume() {
                    authenticateHomeScreenShortcut(shortcut)
                }
            }
            .onChange(of: scenePhase, initial: false) { _, phase in
                BackgroundLog.log("phase \(phase == .active ? "active" : phase == .background ? "background" : "inactive")")
                guard phase == .active, !demoEnabled else { return }
                // 2.4.127: reconnect to the server at once instead of waiting
                // for the socket iOS closed in the background to time out.
                mqtt.ensureCloudConnected()
                BackgroundKeepAlive.shared.apply()
                guard let device = devices.selectedDevice else { return }
                // Foregrounding an already-created SwiftUI view does not always
                // trigger onAppear. Wake BLE proactively so no button press is
                // required to make the ESP connect.
                mqtt.resumeBluetooth(for: device.deviceID)
                mqtt.refreshTrack(device.deviceID)
            }
            .onChange(of: devices.selectedDevice?.deviceID, initial: false) { _, _ in
                guard !demoEnabled, let device = devices.selectedDevice else { return }
                mqtt.prepareBluetooth(for: device.deviceID)
                mqtt.refreshVehicleSubscription()
                mqtt.syncSelectedWidget(force: true)
            }
            // The widget and the Live Activity take the new colours at once.
            .onChange(of: homeThemeName) { _, _ in mqtt.syncSelectedWidget(force: true) }
            .onChange(of: demoEnabled) { _, active in
                mqtt.setDemoMode(active)
                if !active {
                    if let device = devices.selectedDevice { mqtt.prepareBluetooth(for: device.deviceID) }
                    if mqtt.isConfigured { mqtt.connect() }
                }
                mqtt.syncSelectedWidget(force: true)
                WidgetCenter.shared.reloadAllTimelines()
            }
            .onReceive(homeShortcuts.$pendingShortcut) { shortcut in
                guard let shortcut else { return }
                homeShortcuts.clear()
                authenticateHomeScreenShortcut(shortcut)
            }
            .alert(JL("تأكيد التشغيل عن بُعد", "Confirm remote start"), isPresented: $confirmStart) {
                Button(JL("إلغاء", "Cancel"), role: .cancel) {}
                Button(JL("إرسال الأمر", "Send command")) {
                    guard let device = devices.selectedDevice else { return }
                    Task {
                        let allowed = await faceID.authenticate(reason: JL("تأكيد التشغيل عن بُعد لسيارة Sayarti IQ", "Confirm Sayarti IQ remote start"))
                        guard allowed else {
                            faceIDError = faceID.lastError
                            return
                        }
                        _ = mqtt.send(.start, to: device.deviceID)
                    }
                }
            } message: {
                Text(JL("سيرسل التطبيق أمر تشغيل حقيقي إلى البورد. تأكد أن السيارة بمكان آمن والكير على P.", "The app will send a real start command to the board. Make sure the vehicle is in a safe location and the transmission is in P."))
            }
            .alert(JL("تعذر التأكيد", "Confirmation failed"), isPresented: Binding(
                get: { faceIDError != nil },
                set: { if !$0 { faceIDError = nil } }
            )) {
                Button(JL("حسنًا", "OK"), role: .cancel) { faceIDError = nil }
            } message: {
                Text(JLStored(faceIDError ?? ""))
            }
        }
        .preferredColorScheme(preferredScheme)
        .dynamicTypeSize(preferredDynamicType)
        .environment(\.layoutDirection, JourneyI18n.isRTL(appLanguage) ? .rightToLeft : .leftToRight)
        .environment(\.locale, Locale(identifier: appLanguage))
        .tint(JourneyTheme.accent)
    }

    // الصفحة الأولى تبقى واجهة JOURNEY الأساسية: السيارة وحالتها المختصرة.
    private func overviewPage(device: DeviceProfile, vehicle: VehicleState) -> some View {
        let hidden = HomeSection.hidden(homeHidden)
        return ScrollView {
            VStack(spacing: 18) {
                if !device.deviceID.isEmpty && !demoEnabled {
                    CommandStatusBanner(deviceID: device.deviceID)
                    StaleDataBanner(deviceID: device.deviceID, online: vehicle.online)
                }
                ForEach(HomeSection.ordered(homeOrder).filter { !hidden.contains($0) }) { section in
                    AnyView(homeSection(section, device: device, vehicle: vehicle))
                }
                if let error = mqtt.lastError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                }
                Text("SAYARTI IQ CONNECTED CONTROL")
                    .font(.caption2.weight(.bold))
                    .tracking(2)
                    .foregroundStyle(JourneyTheme.ink.opacity(0.34))
                    .padding(.vertical, 8)
            }
            .padding()
            .padding(.top, 12)
        }
        .background { if homeTheme != .classic { ThemedHomeBackground(theme: homeTheme) } }
    }

    @ViewBuilder
    private func homeSection(_ section: HomeSection, device: DeviceProfile, vehicle: VehicleState) -> some View {
        let linked = !device.deviceID.isEmpty
        switch section {
        case .shortcuts:
            quickNavigation
        case .main:
            VStack(spacing: 18) {
                if homeTheme == .classic {
                    AnyView(JourneySelectedCarView(state: vehicle).padding(.horizontal, -14))
                    AnyView(statusStrip(vehicle))
                }
                if !linked {
                    if let car = devices.selectedDevice {
                        AnyView(linkDeviceButton(car))
                    } else {
                        AnyView(addCarButton)
                    }
                }
                if homeTheme == .classic {
                    AnyView(mainControls(device, state: vehicle).disabled(!linked).opacity(linked ? 1 : 0.45))
                } else {
                    AnyView(themedHome(device, state: vehicle).disabled(!linked).opacity(linked ? 1 : 0.6))
                }
            }
        case .findCar:
            if linked { FindCarCard(deviceID: device.deviceID, state: vehicle).id(device.deviceID) }
        case .readings:
            // Every theme shows the readings; the card takes the theme's colours.
            if linked { telemetryCard(vehicle) } else { sampleTelemetryCard }
        case .keyless:
            if linked { keylessEntryCard }
        case .health:
            if linked { systemHealthCard(device: device, state: vehicle) }
        case .owners:
            if linked { ownerManagementCard(device: device, state: vehicle) }
        }
    }

    /// The same commands as mainControls, drawn by the chosen theme.
    private func themedHome(_ device: DeviceProfile, state: VehicleState) -> some View {
        let id = device.deviceID
        return ThemedHomeView(
            theme: homeTheme,
            state: state,
            deviceID: id,
            actions: HomeActions(
                lock: { _ = mqtt.send(.lock, to: id) },
                unlock: { _ = mqtt.send(.unlock, to: id) },
                start: { confirmStart = true },
                alarm: { _ = mqtt.send(.horn, to: id) },
                remotePower: { authenticateRemotePower(device, state: state) },
                faults: { selectedTab = 3 },
                map: { selectedTab = 2 },
                isActive: { mqtt.isButtonActive($0, for: id) }
            ),
            car: JourneySelectedCarView(state: state)
        )
    }

    // كل ما يخص الفتح والقفل وحالة المحرك والريموت في صفحة مستقلة.
    // ترتيب الأزرار مقصود: الرئيسية هي أول صفحة عند الفتح، لكن موقعها وسط
    // الشريط حتى تبقى نقطة التركيز البصرية في واجهة Liquid Glass.
    // Tabs in on-screen order, left to right. The bar itself is laid out LTR
    // so the liquid droplet can be positioned with plain x offsets; the order
    // is mirrored here for Arabic so the visual layout stays as before
    // (Map … Home … About in Arabic, About … Home … Map in English).
    private var tabBarOrder: [Int] {
        !JourneyI18n.isRTL(appLanguage) ? [4, 3, 0, 1, 2] : [2, 1, 0, 3, 4]
    }

    // الدائرة بالنص، وقطرة زجاج سائل تتحرك بين الأزرار وتنسحب بالإصبع.
    private var liquidTabBar: some View {
        // The glass bar is shorter than the home circle, so the circle sticks
        // out above and below it. The whole control is circle-high for layout
        // and touches; the glass capsule is drawn centred inside it.
        let barHeight: CGFloat = 64
        let circle: CGFloat = 84
        return GeometryReader { geo in
            let inset: CGFloat = 6
            let slot = (geo.size.width - inset * 2) / CGFloat(tabBarOrder.count)
            let index = CGFloat(tabBarOrder.firstIndex(of: selectedTab) ?? 2)
            let restingX = inset + slot * (index + 0.5)
            let dropletX = min(max(tabDragX ?? restingX, inset + slot / 2), geo.size.width - inset - slot / 2)
            let dragging = tabDragX != nil

            ZStack {
                Capsule()
                    .fill(Color.clear)
                    .frame(width: geo.size.width, height: barHeight)
                    .journeyTabBarGlass()
                    .overlay {
                        if homeTheme != .classic {
                            RoundedRectangle(cornerRadius: min(homeTheme.cornerRadius, barHeight / 2))
                                .fill((homeTheme.accentColor ?? .cyan).opacity(0.08))
                                .overlay(RoundedRectangle(cornerRadius: min(homeTheme.cornerRadius, barHeight / 2))
                                    .stroke(homeTheme.edge, lineWidth: homeTheme.edgeWidth))
                                .frame(height: barHeight)
                                .allowsHitTesting(false)
                        }
                    }

                // The droplet: a glass lens under the selected tab. It slides
                // with a springy (slightly overshooting) motion and stretches
                // sideways while it is being dragged, like a drop of water.
                // At rest it sits behind the icons; while dragged it becomes
                // a clear lens above them (so the glass refracts/magnifies the
                // icon under it) and grows taller than the bar.
                LiquidTabDroplet(highlighted: selectedTab != 0 || dragging, dragging: dragging)
                    .frame(width: dragging ? slot + 18 : slot - 4,
                           height: dragging ? barHeight + 16 : barHeight - 8)
                    .position(x: dropletX, y: geo.size.height / 2)
                    .animation(.spring(response: 0.38, dampingFraction: 0.62), value: selectedTab)
                    .animation(.spring(response: 0.28, dampingFraction: 0.66), value: dragging)
                    .animation(.interactiveSpring(response: 0.22, dampingFraction: 0.8), value: tabDragX)
                    .allowsHitTesting(false)
                    .zIndex(dragging ? 2 : 0)

                HStack(spacing: 0) {
                    ForEach(tabBarOrder, id: \.self) { tag in
                        if tag == 0 {
                            liquidHomeTab(size: circle).frame(maxWidth: .infinity)
                        } else {
                            liquidTab(tag: tag)
                        }
                    }
                }
                .padding(.horizontal, inset)
                .zIndex(1)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        tabDragX = value.location.x
                        let i = Int(((value.location.x - inset) / slot).rounded(.down))
                        let tag = tabBarOrder[min(max(i, 0), tabBarOrder.count - 1)]
                        if tag != selectedTab { selectedTab = tag }
                    }
                    .onEnded { _ in
                        tabDragX = nil
                    }
            )
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(height: circle)
        .padding(.horizontal, 14)
        .padding(.bottom, 2)
        .sensoryFeedback(.selection, trigger: selectedTab)
    }

    private func liquidTabInfo(_ tag: Int) -> (title: String, icon: String) {
        switch tag {
        case 1: return (JL("سيارتي", "My car"), "car.fill")
        case 2: return (JL("الخريطة", "Map"), "map.fill")
        case 3: return (JL("الفحص", "Diagnostics"), "stethoscope")
        default: return (JL("معلومات", "About"), "info.circle")
        }
    }

    private func liquidTab(tag: Int) -> some View {
        let selected = selectedTab == tag
        let info = liquidTabInfo(tag)
        return Button { selectedTab = tag } label: {
            VStack(spacing: 4) {
                Image(systemName: info.icon)
                    .font(.system(size: 18, weight: .semibold))
                    .symbolVariant(selected ? .fill : .none)
                    .scaleEffect(selected ? (tabDragX != nil ? 1.28 : 1.12) : 1.0)
                Text(info.title)
                    .font(.system(size: 10, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? JourneyTheme.highlight : JourneyTheme.ink.opacity(0.62))
            .frame(maxWidth: .infinity, minHeight: 54)
            .contentShape(Rectangle())
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func liquidHomeTab(size: CGFloat) -> some View {
        let selected = selectedTab == 0
        return Button { selectedTab = 0 } label: {
            VStack(spacing: 2) {
                Image(systemName: "house.fill").font(.system(size: 26, weight: .bold))
                Text(JL("الرئيسية", "Home"))
                    .font(.system(size: 11, weight: .black))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(selected ? Color.white : JourneyTheme.highlight)
            .frame(width: size, height: size)
            .journeyHomeBubble(selected: selected)
            .scaleEffect(selected ? 1.0 : 0.94)
            .contentShape(Circle())
            .animation(.spring(response: 0.34, dampingFraction: 0.62), value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var connectionBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(mqtt.connection == .connected ? .green : .orange)
                .frame(width: 7, height: 7)
            Text(mqtt.connection.title)
                .font(.caption.weight(.semibold))
        }
    }

    private func topAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 7) {
                Image(systemName: icon).font(.title3.bold())
                Text(title).font(.caption.bold())
            }
            .foregroundStyle(JourneyTheme.accent)
            .frame(maxWidth: .infinity, minHeight: 72)
        }
        .buttonStyle(.plain)
    }

    private var quickNavigation: some View {
        HStack(spacing: 0) {
                topAction(JL("الفحص", "Diagnostics"), icon: "point.3.connected.trianglepath.dotted") { selectedTab = 3 }
                    .overlay(alignment: .trailing) { Divider().overlay(JourneyTheme.highlight.opacity(0.18)) }
                topAction(JL("البورد", "Board"), icon: "cpu.fill") { showingLocalDiagnostics = true }
                    .overlay(alignment: .trailing) { Divider().overlay(JourneyTheme.highlight.opacity(0.18)) }
                topAction(JL("الكارت", "Card"), icon: "wave.3.right.circle.fill") { showingNFC = true }
                    .overlay(alignment: .trailing) { Divider().overlay(JourneyTheme.highlight.opacity(0.18)) }
                topAction(JL("الشاشة", "Display"), icon: "display") { showingHUD = true }
        }
        .journeyLiquidGlass(in: RoundedRectangle(cornerRadius: 25))
        .overlay(
            RoundedRectangle(cornerRadius: 25)
                .stroke(LinearGradient(colors: [JourneyTheme.ink.opacity(0.22), JourneyTheme.highlight.opacity(0.24)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.18), radius: 12, y: 5)
    }

    private func authenticateHomeScreenShortcut(_ shortcut: HomeScreenShortcut) {
        if demoEnabled {
            switch shortcut.action {
            case .lock: demoLocked = true
            case .unlock: demoLocked = false
            case .start:
                Task {
                    let allowed = await faceID.authenticate(reason: JL("تأكيد تشغيل المحرك التجريبي", "Confirm demo engine start"))
                    guard allowed else { faceIDError = faceID.lastError; return }
                    demoEngine.toggle()
                }
            default: break
            }
            return
        }
        guard let device = devices.selectedDevice else {
            faceIDError = JL("أضف جهاز السيارة أولاً حتى يعمل الاختصار.", "Add a vehicle device first to use this shortcut.")
            return
        }
        Task {
            // Lock/unlock use the owner's transport without a biometric prompt.
            // Start shows a safety confirmation; its Send button performs Face ID.
            if shortcut.action == .start {
                confirmStart = true
                return
            }
            let deviceID = device.deviceID
            mqtt.prepareBluetooth(for: deviceID)
            if mqtt.isConfigured && mqtt.connection != .connected { mqtt.connect() }
            // Wait for a fresh ESP state rather than silently dropping the
            // command while the app is waking up from a widget deep link.
            let previous = mqtt.lastStateAt[deviceID]
            var ready = false
            for _ in 0..<40 {
                if let at = mqtt.lastStateAt[deviceID],
                   Date().timeIntervalSince(at) >= 0,
                   Date().timeIntervalSince(at) < 4,
                   mqtt.state(for: deviceID).online,
                   (at != previous || Date().timeIntervalSince(at) < 2) {
                    ready = true
                    break
                }
                try? await Task.sleep(for: .milliseconds(200))
            }
            guard ready else {
                faceIDError = JL("البورد غير متصل؛ لم يُرسل الأمر.", "The board is offline; command was not sent.")
                return
            }
            guard mqtt.send(shortcut.action, to: deviceID) else {
                faceIDError = JL("تعذر إرسال الأمر إلى البورد.", "Could not send the command to the board.")
                return
            }
            mqtt.syncSelectedWidget(force: true)
        }
    }

    private func authenticateRemotePower(_ device: DeviceProfile, state: VehicleState) {
        guard mqtt.pendingRemotePower[device.deviceID] == nil else { return }
        Task {
            let turningOn = !state.remotePowered
            let allowed = await faceID.authenticate(
                reason: turningOn ? JL("تأكيد تشغيل طاقة ريموت السيارة", "Confirm vehicle remote power on") : JL("تأكيد إطفاء طاقة ريموت السيارة", "Confirm vehicle remote power off")
            )
            guard allowed else {
                faceIDError = faceID.lastError
                return
            }
            if !(await mqtt.setRemotePower(turningOn, for: device.deviceID)) {
                faceIDError = mqtt.lastError
            }
        }
    }

    private func deviceHeader(_ device: DeviceProfile, vehicle: VehicleState) -> some View {
        VStack(spacing: 4) {
            HStack {
                // v2.4.112: battery gauge replaces the menu icon; tap still opens the menu.
                Button { showingDevices = true } label: {
                    JourneyBatteryGauge(
                        carVoltage: vehicle.batteryVoltage,
                        espPercent: vehicle.online ? vehicle.espBatteryPercent : nil,
                        espCharging: (vehicle.espBatteryPowerState ?? 0) >= 1
                    )
                    .frame(width: 60, height: 60)
                    .journeyLiquidGlass(in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(JL("يفتح القائمة", "Opens the menu"))
                Spacer()
                VStack(spacing: 3) {
                // 2.4.160: tap "SAYARTI IQ" to read the notifications that came earlier.
                Button { showingNotifications = true } label: {
                    HStack(spacing: 6) {
                        Text("SAYARTI IQ")
                            .font(.system(size: 23, weight: .black, design: .rounded))
                            .tracking(2)
                        if notifLog.unreadCount > 0 {
                            Circle().fill(.red).frame(width: 9, height: 9)
                        }
                    }
                    .foregroundStyle(JourneyTheme.ink)
                }
                .buttonStyle(.plain)
                .accessibilityHint(JL("يفتح مركز الإشعارات", "Opens the notification center"))
                // 2.4.151: tap the car name to switch cars.
                Menu {
                    ForEach(devices.devices) { car in
                        Button {
                            devices.selectedID = car.id
                            mqtt.refreshVehicleSubscription()
                        } label: {
                            if car.id == devices.selectedID { Label(car.name, systemImage: "checkmark") } else { Text(car.name) }
                        }
                    }
                    Divider()
                    Button { showingDevices = true } label: { Label(JL("إدارة السيارات", "Manage cars"), systemImage: "car.2.fill") }
                } label: {
                VStack(spacing: 3) {
                    HStack(spacing: 4) {
                        Text(device.name).font(.headline)
                        if devices.devices.count > 1 { Image(systemName: "chevron.down").font(.caption.bold()) }
                    }
                    Label(
                        vehicle.online ? (vehicle.cloudConnected && !mqtt.isBluetoothConnected(device.deviceID) ? "ONLINE • 4G" : device.deviceID) : JL("غير متصل", "Disconnected"),
                        systemImage: vehicle.cloudConnected ? "cloud.fill" : "location.fill"
                    )
                        .font(.caption)
                        .foregroundStyle(vehicle.cloudConnected ? .green.opacity(0.82) : JourneyTheme.ink.opacity(0.52))
                }
                .foregroundStyle(JourneyTheme.ink)
                }
                .fixedSize(horizontal: true, vertical: false)
                }
                Spacer()
                connectionSettingsBar(vehicle)
            }
        }
    }

    // The connectivity display is also the settings entry point: no separate
    // gear icon is needed in the header.
    private func connectionSettingsBar(_ state: VehicleState) -> some View {
        Button { showingMQTTSettings = true } label: {
            // "Duo" style gauge: the ring is Bluetooth strength (iPhone <->
            // ESP), the four dots under it are the ESP mobile-network
            // strength, and the centre shows the network type (4G / 3G).
            JourneyDuoGauge(
                bluetoothLevel: bluetoothBarCount(rssi: weakerLinkRSSI(state)),
                cellularBars: cellularBarCount(rssi: state.cellularSignalDBm,
                                               connected: state.cellularRegistered && state.cellularDataAttached),
                networkType: networkTypeLabel(state),
                networkActive: state.cloudConnected || (state.cellularRegistered && state.cellularDataAttached)
            )
            .frame(width: 60, height: 60)
            .journeyLiquidGlass(in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(JL("إعدادات اتصال البورد", "Board connection settings"))
    }

    /// Short network type for the gauge centre: 4G, 3G, 2G or a dash.
    private func networkTypeLabel(_ state: VehicleState) -> String {
        let n = state.cellularNetwork.uppercased()
        if n.contains("5G") || n.contains("NR") { return "5G" }
        if n.contains("LTE") || n.contains("4G") || n.contains("CAT") { return "4G" }
        if n.contains("3G") || n.contains("WCDMA") || n.contains("UMTS") || n.contains("HSPA") { return "3G" }
        if n.contains("2G") || n.contains("GSM") || n.contains("EDGE") || n.contains("GPRS") { return "2G" }
        // v2.4.111: the ESP sends the operator name (e.g. Asiacell), not the
        // technology. The SIM7670G modem is LTE-only, so registered means 4G.
        if state.cellularRegistered || state.cellularDataAttached { return "4G" }
        if state.cloudConnected && state.internetRoute == "CELLULAR" { return "4G" }
        return "—"
    }

    private func cellularBarCount(rssi: Int, connected: Bool) -> Int {
        !connected || rssi <= -120 ? 0 : rssi >= -75 ? 4 : rssi >= -90 ? 3 : rssi >= -105 ? 2 : 1
    }

    // 2.4.88: the link is only as good as its weaker direction. The ESP sends
    // at +20 dBm, so the iPhone's own reading stays strong even when the ESP
    // barely hears the phone. Show the weaker of the two readings.
    private func weakerLinkRSSI(_ state: VehicleState) -> Int {
        let phone = state.bluetoothRSSI
        guard phone < 0, phone > -120 else { return phone }
        guard let esp = state.espSeenRssi else { return phone }
        return min(phone, esp)
    }

    private func bluetoothBarCount(rssi: Int) -> Int {
        // RSSI 0 and -127 mean unavailable; neither should display full strength.
        let valid = rssi < 0 && rssi > -120
        return !valid ? 0 : rssi >= -65 ? 4 : rssi >= -75 ? 3 : rssi >= -87 ? 2 : 1
    }

    private func statusStrip(_ state: VehicleState) -> some View {
        HStack(spacing: 8) {
            statusPill(state.canLockValid ? (state.canLocked ? JL("مقفلة", "Locked") : JL("مفتوحة", "Unlocked")) : JL("حالة القفل غير معروفة", "Lock state unknown"), icon: state.canLockValid ? (state.canLocked ? "lock.fill" : "lock.open.fill") : "questionmark.circle", active: state.canLockValid && !state.canLocked)
            statusPill(state.engineStateText, icon: "engine.combustion.fill", active: state.simulatedEngineRunning)
            statusPill(state.gpsValid ? JL("GPS متصل", "GPS connected") : JL("GPS غير متاح", "GPS unavailable"), icon: "location.fill", active: state.gpsValid)
        }
    }

    private var keylessEntryCard: some View {
        Button { showingKeylessEntry = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "key.radiowaves.forward")
                    .font(.title3.bold())
                    .foregroundStyle(JourneyTheme.accent)
                    .frame(width: 42, height: 42)
                    .background(JourneyTheme.highlight.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                    Text(JL("الدخول الذكي", "Smart entry"))
                        .font(.subheadline.bold())
                    Text(JL("فتح عند الاقتراب وقفل عند الابتعاد — BLE", "Unlock nearby and lock on departure — BLE"))
                        .font(.caption)
                        .foregroundStyle(JourneyTheme.ink.opacity(0.50))
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.forward")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
        }
        .buttonStyle(.plain)
        .glassCard(padding: 13)
    }

    private func systemHealthCard(device: DeviceProfile, state: VehicleState) -> some View {
        let age = mqtt.stateAge(for: device.deviceID)
        let updateText: String
        if let age {
            updateText = age < 60 ? JL("الآن", "Now") : JL("قبل \(Int(age / 60)) د", "\(Int(age / 60)) min ago")
        } else {
            updateText = state.online ? JL("بانتظار قراءة", "Waiting for a reading") : JL("غير متصل", "Disconnected")
        }

        return VStack(alignment: .leading, spacing: 13) {
            HStack {
                Label(JL("سلامة ومتابعة", "Safety and monitoring"), systemImage: "shield.checkered")
                    .font(.headline)
                Spacer()
                Label(JL("الإنذار جاهز", "Alarm ready"), systemImage: "bell.badge.fill")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
            }
            HStack(spacing: 10) {
                healthMetric(JL("البطارية", "Battery"), value: String(format: "%.1f V", state.batteryVoltage), icon: "battery.75percent", tint: state.batteryVoltage >= 12 ? .green : .orange)
                healthMetric(JL("آخر تحديث", "Last update"), value: updateText, icon: "clock.arrow.circlepath", tint: state.online ? JourneyTheme.highlight : .orange)
            }
            if let last = mqtt.commandHistory.first {
                Label(last.title, systemImage: last.icon)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(JourneyTheme.ink.opacity(0.62))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Label(JL("لا توجد أوامر بعد", "No commands yet"), systemImage: "list.bullet.rectangle")
                    .font(.caption2)
                    .foregroundStyle(JourneyTheme.ink.opacity(0.50))
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .glassCard(padding: 15)
    }

    private func ownerManagementCard(device: DeviceProfile, state: VehicleState) -> some View {
        let isAdmin = !state.ownerAdminPhone.isEmpty && state.ownerAdminPhone == AppConfig.phoneID
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(JL("أجهزة المالك", "Owner devices"), systemImage: "person.2.badge.gearshape")
                    .font(.headline)
                Spacer()
                Text("\(state.authorizedPhoneCount) / 10")
                    .font(.caption.bold()).foregroundStyle(JourneyTheme.accent)
            }
            if let fresh = mqtt.freshStatuses[device.deviceID] {
                Text(fresh.version)
                    .font(.caption.monospaced()).foregroundStyle(.secondary)
                Text(JL("مالك مسجّل: \(fresh.owners) / 10 · آيفونات متصلة: \(fresh.phones) / 3",
                        "Registered owners: \(fresh.owners) / 10 · Connected iPhones: \(fresh.phones) / 3"))
                    .font(.caption)
                if let identity = mqtt.freshIdentities[device.deviceID] {
                    if identity.admin {
                        Label(JL("هذا الآيفون هو المدير المعتمد", "This iPhone is the approved administrator"),
                              systemImage: "checkmark.shield.fill")
                            .font(.caption).foregroundStyle(.green)
                        ForEach(mqtt.freshRequests[device.deviceID] ?? []) { request in
                            VStack(alignment: .leading, spacing: 7) {
                                Text(JL("طلب إضافة: \(request.name)", "Add owner request: \(request.name)"))
                                    .font(.subheadline.bold())
                                Text(request.deviceIdentity).font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                HStack {
                                    Button(JL("موافقة بـ Face ID", "Approve with Face ID")) {
                                        Task {
                                            guard await faceID.authenticateFaceID(reason: JL(
                                                "الموافقة على إضافة مالك جديد إلى Sayarti IQ",
                                                "Approve a new Sayarti IQ owner"
                                            )) else {
                                                faceIDError = faceID.lastError
                                                return
                                            }
                                            if !mqtt.freshReviewRequest(token: request.id, approve: true, for: device.deviceID) {
                                                faceIDError = JL("فشل إرسال الموافقة عبر FRESH BLE", "Could not send FRESH BLE approval")
                                            }
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    Button(JL("رفض", "Reject"), role: .destructive) {
                                        Task {
                                            guard await faceID.authenticateFaceID(reason: JL(
                                                "تأكيد رفض إضافة جهاز مالك",
                                                "Confirm rejection of owner device"
                                            )) else {
                                                faceIDError = faceID.lastError
                                                return
                                            }
                                            _ = mqtt.freshReviewRequest(token: request.id, approve: false, for: device.deviceID)
                                        }
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        if fresh.pending > 0 && (mqtt.freshRequests[device.deviceID] ?? []).isEmpty {
                            Text(JL("طلبات معلّقة — انتظار إشعار GATT من البورد", "Pending requests — awaiting board GATT event"))
                                .font(.caption).foregroundStyle(.orange)
                        }
                    } else if identity.approved {
                        Label(JL("هذا الآيفون مخوّل بالاتصال", "This iPhone is approved"),
                              systemImage: "checkmark.shield")
                            .font(.caption).foregroundStyle(.green)
                    } else {
                        Text(JL("هذا الجهاز مرتبط بالبلوتوث لكنه غير مخوّل بعد.",
                                "Bluetooth paired, but not yet approved for control."))
                            .font(.caption).foregroundStyle(.orange)
                        Button(JL("إرسال طلب موافقة", "Request admin approval")) {
                            _ = mqtt.freshJoinRequest(for: device.deviceID)
                        }.buttonStyle(.bordered)
                    }
                } else {
                    Text(JL("جاري قراءة صلاحيات هذا الآيفون من البورد…", "Checking this iPhone's board permissions…"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let message = mqtt.freshMessages[device.deviceID] {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
                Button(JL("تحديث حالة المالك", "Refresh owner status")) {
                    _ = mqtt.freshStatusRequest(for: device.deviceID)
                }.font(.caption)
            } else if !state.ownerStateKnown {
                Text(JL("جاري التحقق من المدير المحفوظ في البورد…", "Checking the administrator saved on the board…")).font(.caption).foregroundStyle(.secondary)
                ProgressView()
                    .controlSize(.small)
            } else if !state.trustedPhoneConfigured {
                Text(JL("لا يوجد مالك مسجّل. سجّل هذا الآيفون كمدير.", "No registered owner. Register this iPhone as administrator.")).font(.caption).foregroundStyle(.orange)
                Button(JL("تسجيل هذا الآيفون كمدير", "Register this iPhone as administrator"), systemImage: "person.badge.key.fill") { secureOwnerAction(.ownerRegister, to: device.deviceID) }
                    .buttonStyle(.borderedProminent)
            } else if isAdmin {
                Text(JL("هذا الآيفون هو المدير. الأجهزة الجديدة تحتاج موافقتك.", "This iPhone is the administrator. New devices require your approval.")).font(.caption).foregroundStyle(.secondary)
                if !state.pendingOwnerPhone.isEmpty {
                    Text(JL("طلب جديد: \(state.pendingOwnerPhone.prefix(8))…", "New request: \(state.pendingOwnerPhone.prefix(8))…")).font(.caption).foregroundStyle(.orange)
                    HStack {
                        Button(JL("موافقة", "Approve")) { secureOwnerAction(.ownerApprove, to: device.deviceID, target: state.pendingOwnerPhone) }.buttonStyle(.borderedProminent)
                        Button(JL("رفض", "Reject"), role: .destructive) { secureOwnerAction(.ownerReject, to: device.deviceID, target: state.pendingOwnerPhone) }.buttonStyle(.bordered)
                    }
                }
                OwnerDeviceList(entries: OwnerEntry.parse(state.ownerList)) { action, target in
                    secureOwnerAction(action, to: device.deviceID, target: target)
                }
                if state.ownerList.isEmpty {
                    Text(JL("قائمة الأجهزة تظهر بعد تحديث قطعة البلوتوث والاتصال بها.", "The device list appears once the Bluetooth board is updated and connected."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button(JL("مسح كل الأجهزة الأخرى", "Remove all other devices"), role: .destructive) { secureOwnerAction(.ownerClear, to: device.deviceID) }
                    .font(.caption)
            } else {
                Text(JL("الآيفون الإداري يوافق على ربط هذا الجهاز قبل تفعيل الأوامر.", "The administrator iPhone must approve this device before commands are enabled.")).font(.caption).foregroundStyle(.secondary)
                Button(JL("إرسال طلب ربط", "Request pairing"), systemImage: "person.badge.plus") { secureOwnerAction(.ownerRequest, to: device.deviceID) }
                    .buttonStyle(.bordered)
            }
        }
        .glassCard(padding: 15)
    }

    private func secureOwnerAction(_ action: BenchAction, to deviceID: String, target: String? = nil) {
        // The first administrator is a local, physical setup operation.  On
        // some sideloaded iOS builds the biometric prompt completes visually
        // but does not resume this Task, leaving the ESP with 0/10 owners even
        // though BLE is connected.  Bootstrap exactly the first owner without
        // that prompt; all later owner approvals/removals retain Face ID.
        if action == .ownerRegister {
            _ = mqtt.sendESPCommand(VehicleCommand(action: action, ownerTarget: target), to: deviceID)
            return
        }
        Task {
            guard await faceID.authenticate(reason: JL("تأكيد إدارة أجهزة مالك Sayarti IQ", "Confirm Sayarti IQ owner device management")) else {
                faceIDError = faceID.lastError
                return
            }
            _ = mqtt.sendESPCommand(VehicleCommand(action: action, ownerTarget: target), to: deviceID)
        }
    }

    private func healthMetric(_ title: String, value: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption2).foregroundStyle(JourneyTheme.ink.opacity(0.48))
                Text(value).font(.subheadline.bold())
            }
            Spacer(minLength: 0)
        }
        .padding(11)
        .frame(maxWidth: .infinity)
        .background(JourneyTheme.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func statusPill(_ title: String, icon: String, active: Bool) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .foregroundStyle(active ? JourneyTheme.highlight : JourneyTheme.ink.opacity(0.65))
            .background(active ? JourneyTheme.highlight.opacity(0.13) : JourneyTheme.ink.opacity(0.055), in: Capsule())
            .overlay(Capsule().stroke(active ? JourneyTheme.highlight.opacity(0.30) : JourneyTheme.ink.opacity(0.07)))
    }

    private func mainControls(_ device: DeviceProfile, state: VehicleState) -> some View {
        VStack(spacing: 12) {
            LazyVGrid(columns: columns, spacing: 12) {
                largeControl(JL("قفل", "Lock"), subtitle: "Lock", icon: "lock.fill", tint: JourneyTheme.icon(.blue), statusActive: mqtt.isButtonActive("lock", for: device.deviceID), feedbackKey: "lock") { mqtt.send(.lock, to: device.deviceID) }
                largeControl(JL("فتح", "Unlock"), subtitle: "Unlock", icon: "lock.open.fill", tint: JourneyTheme.icon(.green), statusActive: mqtt.isButtonActive("unlock", for: device.deviceID), feedbackKey: "unlock") { mqtt.send(.unlock, to: device.deviceID) }
                largeControl(JL("تشغيل", "Start"), subtitle: "Remote start", icon: "power", tint: JourneyTheme.icon(.orange), statusActive: mqtt.isButtonActive("start", for: device.deviceID), feedbackKey: "start") { confirmStart = true }
                largeControl(JL("إنذار", "Alarm"), subtitle: "Alarm", icon: "bell.and.waves.left.and.right.fill", tint: .red, statusActive: mqtt.isButtonActive("alarm", for: device.deviceID), feedbackKey: "alarm") { mqtt.send(.horn, to: device.deviceID) }
            }
            // زر الطاقة تحت الأزرار وبعرض صف كامل، مثل حجم زرين متجاورين.
            largeControl(
                state.remotePowered ? JL("إطفاء طاقة الريموت", "Turn remote power off") : JL("تشغيل طاقة الريموت", "Turn remote power on"),
                subtitle: mqtt.pendingRemotePower[device.deviceID] != nil
                    ? JL("بانتظار تأكيد البورد…", "Waiting for board confirmation…")
                    : (!state.online ? JL("البورد غير متصل", "Board disconnected") : (state.remotePowered ? JL("مشتغل الآن • اضغط للإطفاء", "On now • Tap to turn off") : JL("طافي • Face ID", "Off • Face ID"))),
                icon: state.remotePowered ? "key.fill" : "key",
                tint: state.remotePowered ? .green : .orange,
                status: !state.online ? JL("غير متاح", "Unavailable") : (state.remotePowered ? JL("مشتغل", "On") : JL("طافي", "Off")),
                statusActive: state.online && state.remotePowered,
                feedbackKey: "remotePower"
            ) { authenticateRemotePower(device, state: state) }
        }
        // Vehicle controls stay tappable while offline. A tap queues the command
        // and starts an immediate BLE reconnect; the ESP confirmation drives feedback.
        .opacity(1.0)
    }

    private func largeControl(
        _ title: String,
        subtitle: String,
        icon: String,
        tint: Color,
        status: String? = nil,
        statusActive: Bool = false,
        feedbackKey: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            let impact = UIImpactFeedbackGenerator(style: .medium)
            impact.prepare()
            impact.impactOccurred()
            if let feedbackKey {
                pressedControlToken = feedbackKey
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(320))
                    if pressedControlToken == feedbackKey { pressedControlToken = nil }
                }
            }
            action()
        } label: {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.title3.bold())
                    .frame(width: 44, height: 44)
                    .background(tint.opacity(0.16), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Text(subtitle)
                        .font(.caption2)
                        .lineLimit(1)
                        .foregroundStyle(statusActive ? .green : JourneyTheme.ink.opacity(0.50))
                }
                Spacer(minLength: 0)
                if let status {
                    Text(status)
                        .font(.caption2.weight(.bold))
                        .lineLimit(1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .foregroundStyle(statusActive ? .green : JourneyTheme.ink.opacity(0.55))
                        .background(statusActive ? .green.opacity(0.14) : JourneyTheme.ink.opacity(0.07), in: Capsule())
                }
            }
            .foregroundStyle(statusActive ? .green : JourneyTheme.highlight)
            .padding(13)
            .frame(maxWidth: .infinity, minHeight: 78)
            .background((statusActive ? Color.green : JourneyTheme.highlight).opacity(statusActive ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 18))
            .scaleEffect(feedbackKey != nil && pressedControlToken == feedbackKey ? 0.975 : 1.0)
            .animation(.easeOut(duration: 0.12), value: pressedControlToken)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke((statusActive ? Color.green : JourneyTheme.highlight).opacity(0.55)))
        }
        .buttonStyle(.plain)
    }

    private func vehicleStatusText(_ state: VehicleState) -> String {
        if !state.online { return JL("البورد غير متصل", "Board disconnected") }
        if !state.rpmValid { return JL("قراءة المحرك غير متاحة", "Engine reading unavailable") }
        if state.obdConnected && state.canAwake { return state.rpm > 0 ? JL("OBD مباشر • المحرك شغال", "Live OBD • Engine running") : JL("OBD مباشر • IGN/ACC", "Live OBD • IGN/ACC") }
        if state.obdConnected { return JL("KONNWEI متصلة • CAN نايم", "KONNWEI connected • CAN asleep") }
        return JL("بانتظار OBD", "Waiting for OBD")
    }

    private func telemetryCard(_ state: VehicleState) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(JL("بيانات السيارة", "Vehicle data")).font(.headline)
                Spacer()
                Text(vehicleStatusText(state)).font(.caption).foregroundStyle(JourneyTheme.highlight.opacity(0.75))
            }
            Divider().overlay(JourneyTheme.ink.opacity(0.08))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 13) {
                if CarPresence.shows(.rpm) { metric("RPM", value: state.rpmValid ? "\(state.rpm)" : "0") }
                if CarPresence.shows(.speed) { metric(JL("السرعة", "Speed"), value: appSpeedUnit == "mph" ? "\(Int((Double((state.speedValid ? state.speedKph : 0)) * 0.621371).rounded())) mph" : "\(state.speedValid ? state.speedKph : 0) km/h") }
                if let c = CarPresence.coolant(state) { metric(JL("الحرارة", "Temperature"), value: temperatureText(Double(c))) }
                if let v = CarPresence.volts(state) { metric(JL("فولت البطارية", "Battery voltage"), value: String(format: "%.2f V", v)) }
                if let fuel = CarCareStore.shared.fuelShown(state) { metric(JL("بنزين", "Fuel"), value: "\(fuel.percent)%") }
                if let g = CarPresence.gear(state) { metric(JL("الكير", "Gear"), value: g) }
            }
            HStack {
                Label(state.gpsValid ? JL("GPS متصل", "GPS connected") : JL("بانتظار GPS", "Waiting for GPS"), systemImage: "location.fill")
                Spacer()
                Label(state.obdConnected ? JL("OBD متصل", "OBD connected") : JL("OBD غير متصل", "OBD disconnected"), systemImage: "point.3.connected.trianglepath.dotted")
            }
            .font(.caption)
            .foregroundStyle(JourneyTheme.ink.opacity(0.47))
                Label(JL("القراءات (الرون والحرارة والأبواب واللايت والإشارات والسرعة والبانزين) تجي من رسائل السيارة، والبانزين يضبط بعد المعايرة.", "RPM, coolant, doors, lights, signals, speed and fuel come from CAN frames through OBD; fuel after calibration."), systemImage: "info.circle.fill")
                .font(.caption)
                .foregroundStyle(JourneyTheme.accent)
        }
        .glassCard(padding: 16)
    }

    /// Before a car is added: example figures, clearly marked, so a new user
    /// sees what the board gives them.
    private var sampleTelemetryCard: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(JL("بيانات السيارة", "Vehicle data")).font(.headline)
                Spacer()
                Text(JL("مثال للعرض", "Example"))
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
                    .background(.orange.opacity(0.16), in: Capsule())
            }
            Divider().overlay(JourneyTheme.ink.opacity(0.08))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 3), alignment: .leading, spacing: 13) {
                metric("RPM", value: "850")
                metric(JL("السرعة", "Speed"), value: appSpeedUnit == "mph" ? "0 mph" : "0 km/h")
                metric(JL("الحرارة", "Temperature"), value: temperatureText(90))
                metric(JL("فولت البطارية", "Battery voltage"), value: "14.10 V")
                metric(JL("بنزين", "Fuel"), value: "65%")
                metric(JL("الكير", "Gear"), value: "P")
            }
            Text(JL("هذي أرقام للعرض فقط. بعد ربط البورد تطلع قراءات سيارتك، والمتوفر منها يختلف حسب نوع السيارة.",
                    "These are example figures. Once the board is connected you see your own car's readings; what is available depends on the car."))
                .font(.caption)
                .foregroundStyle(JourneyTheme.accent)
        }
        .glassCard(padding: 16)
    }

    private func temperatureText(_ c: Double) -> String {
        appTemperatureUnit == "f" ? "\(Int((c * 9.0 / 5.0 + 32.0).rounded()))°F" : "\(Int(c.rounded()))°C"
    }

    private func metric(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.headline.monospacedDigit())
            Text(title).font(.caption2).foregroundStyle(JourneyTheme.ink.opacity(0.42))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The car is added; the board comes next.
    private func linkDeviceButton(_ car: DeviceProfile) -> some View {
        VStack(spacing: 8) {
            Button { linkingCar = car } label: {
                Label(JL("ربط الجهاز", "Link the device"), systemImage: "antenna.radiowaves.left.and.right")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            Text(JL("سيارتك انضافت. اربط الجهاز حتى تشتغل القراءات والأوامر.", "Your car is added. Link the device to get readings and commands."))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private var addCarButton: some View {
        Button { showingDevices = true } label: {
            Label(JL("أضف سيارتك", "Add your car"), systemImage: "plus.circle.fill")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }
}

private struct JourneyAppInfoView: View {
    let vehicle: VehicleState
    var body: some View {
        ZStack {
            JourneyWallpaperView()

            ScrollView {
                VStack(spacing: 18) {
                    Image("AppLogo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 150, height: 150)

                    VStack(spacing: 7) {
                        Text(JL("سيارتي العراق", "SAYARTI IQ"))
                            .font(.system(size: 30, weight: .black, design: .rounded))
                            .tracking(JL("ar", "en") == "ar" ? 0 : 5)
                        Text(JL("نظام التحكم والتشخيص الذكي للسيارة", "Smart vehicle control and diagnostics"))
                            .font(.subheadline)
                            .foregroundStyle(JourneyTheme.ink.opacity(0.62))
                    }

                    JourneyVersionRows(vehicle: vehicle, mainOverride: nil)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .glassCard(padding: 18)

                    VStack(alignment: .leading, spacing: 8) {
                        Label(JL("شنو الجديد", "What's new"), systemImage: "gift.fill")
                            .font(.caption.bold())
                            .foregroundStyle(JourneyTheme.accent)
                        ForEach([
                            JL("ثيمات للتطبيق كله", "Themes for the whole app"),
                            JL("صفحة فحص جديدة ومسح تلقائي", "A new diagnostics page and auto clear"),
                            JL("وديني للسيارة، وتأكيد وصول الأمر", "Take me to the car, and command confirmation"),
                            JL("صفحات البانزين والصيانة والقطعة والإعدادات مرتبة", "Tidier fuel, service, module and settings pages"),
                        ], id: \.self) { line in
                            Label(line, systemImage: "sparkle").font(.caption)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: 18)

                    // 2.4.166: what the app is, its features and its developer.
                    VStack(alignment: .leading, spacing: 10) {
                        Label(JL("عن البرنامج", "About the app"), systemImage: "sparkles")
                            .font(.caption.bold())
                            .foregroundStyle(JourneyTheme.accent)
                        Text(JL("سيارتي العراق أول برنامج من نوعه في العراق والعالم يجمع التحكم بالسيارة ومتابعتها وتشخيص أعطالها في مكان واحد، ويعمل على سيارتك الحالية بإضافة قطعة ذكية صغيرة. من تلفونك تعرف حالة سيارتك وتتحكم بها، قريب منها أو بعيد عنها.",
                                "Sayarti IQ is the first app of its kind in Iraq and the world to bring vehicle control, monitoring and diagnostics together in one place, working with the car you already own through a small smart module. From your phone you can see how your car is and control it, near or far."))
                            .font(.subheadline)
                        Text(JL("الميزات", "Features"))
                            .font(.subheadline.bold())
                        ForEach([
                            JL("قفل وفتح وتشغيل عن بعد وإنذار", "Remote lock, unlock, start and alarm"),
                            JL("الدخول الذكي بقرب التلفون و NFC", "Keyless entry by phone proximity and NFC"),
                            JL("موقع السيارة على الخريطة وسجل الرحلات", "Car location on the map and trip history"),
                            JL("قراءة أعطال السيارة وشرحها", "Fault codes read and explained"),
                            JL("البانزين والحرارة والبطارية وضغط التايرات حسب ما تدعمه السيارة", "Fuel, temperatures, battery and tyre pressure, as your car supports them"),
                            JL("إشعارات وتنبيهات فورية", "Instant notifications and alerts"),
                            JL("أكثر من سيارة بتطبيق واحد", "Several cars in one app"),
                            JL("ويدجت و CarPlay وساعة Apple", "Widgets, CarPlay and Apple Watch")
                        ], id: \.self) { feature in
                            Label(feature, systemImage: "checkmark.circle.fill")
                                .font(.caption)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: 18)

                    VStack(alignment: .leading, spacing: 13) {
                        Label(JL("تصميم وتطوير", "Design and development"), systemImage: "paintbrush.pointed.fill")
                            .font(.caption.bold())
                            .foregroundStyle(JourneyTheme.accent)
                        Text(JL("مهند الربيعي", "Mohaned Al-Rubaie"))
                            .font(.title3.bold())
                        Text(JL("مطور عراقي من البصرة، صمم البرنامج وقطعته الإلكترونية وطورهما بنفسه، من فكرة لسيارته الشخصية إلى نظام يخدم كل صاحب سيارة.",
                                "An Iraqi developer from Basra who designed and built both the app and its electronics, taking an idea for a personal car to a system for every car owner."))
                            .font(.caption)
                            .foregroundStyle(JourneyTheme.ink.opacity(0.62))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassCard(padding: 18)

                    VStack(spacing: 10) {
                        contactLink(JL("البريد الإلكتروني", "Email"), value: "mohaned_baqi@yahoo.com", icon: "envelope.fill", url: "mailto:mohaned_baqi@yahoo.com")
                        contactLink(JL("اتصال", "Connect"), value: "07811119127", icon: "phone.fill", url: "tel:07811119127")
                        contactLink("WhatsApp", value: "07811119127", icon: "message.fill", url: "https://wa.me/9647811119127")
                        contactLink("Instagram", value: "@h0k38", icon: "camera.fill", url: "https://instagram.com/h0k38")
                    }
                    .glassCard(padding: 12)

                    Text("© 2026 Sayarti IQ • Designed by Mohaned Al‑Rubaie")
                        .font(.caption2)
                        .foregroundStyle(JourneyTheme.ink.opacity(0.38))
                }
                .padding()
                .padding(.top, 88)
            }
        }
    }

    private func contactLink(_ title: String, value: String, icon: String, url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.headline)
                    .foregroundStyle(JourneyTheme.accent)
                    .frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption).foregroundStyle(JourneyTheme.ink.opacity(0.52))
                    Text(value).font(.subheadline.weight(.semibold)).foregroundStyle(JourneyTheme.ink)
                }
                Spacer()
                Image(systemName: "arrow.up.left.square").foregroundStyle(JourneyTheme.ink.opacity(0.42))
            }
            .padding(10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct HUDControlView: View {
    private enum DisplayMode: String, CaseIterable, Identifiable {
        case automatic = "تلقائي"
        case speed = "سرعة"
        case temperature = "حرارة"
        case rpm = "RPM"
        case gear = "كير"

        var title: String {
            switch self {
            case .automatic: return JL("تلقائي", "Automatic")
            case .speed: return JL("سرعة", "Speed")
            case .temperature: return JL("حرارة", "Temperature")
            case .rpm: return "RPM"
            case .gear: return JL("كير", "Gear")
            }
        }

        var id: String { rawValue }
    }

    let vehicle: VehicleState

    @AppStorage("hud.isEnabled") private var isEnabled = true
    @AppStorage("hud.mode") private var storedMode = DisplayMode.automatic.rawValue
    @AppStorage("hud.brightness") private var brightness = 5.0
    @AppStorage("hud.temperatureAlert") private var temperatureAlert = 105
    @AppStorage("hud.rpmAlert") private var rpmAlert = 4000
    @AppStorage("hud.useLiveData") private var useLiveData = true
    @AppStorage("journey.settings.speedUnit") private var speedUnit = "kmh"
    @AppStorage("journey.settings.temperatureUnit") private var temperatureUnit = "c"

    @State private var testSpeed = 48
    @State private var testTemperature = 91
    @State private var testRPM = 1850
    @State private var testGear = "D"

    private var selectedMode: DisplayMode {
        DisplayMode(rawValue: storedMode) ?? .automatic
    }

    private var speed: Int {
        let kph = useLiveData ? vehicle.speedKph : testSpeed
        return speedUnit == "mph" ? Int((Double(kph) * 0.621371).rounded()) : kph
    }

    private var temperature: Int {
        let c = useLiveData && vehicle.coolantC > 0 ? vehicle.coolantC : testTemperature
        return temperatureUnit == "f" ? Int((Double(c) * 9.0 / 5.0 + 32.0).rounded()) : c
    }

    private var rpm: Int {
        useLiveData ? vehicle.rpm : testRPM
    }

    private var effectiveMode: DisplayMode {
        guard selectedMode == .automatic else { return selectedMode }
        if temperature >= temperatureAlert { return .temperature }
        if rpm >= rpmAlert { return .rpm }
        if speed > 0 { return .speed }
        return .temperature
    }

    private var displayValue: String {
        guard isEnabled else { return "----" }
        switch effectiveMode {
        case .automatic:
            return "AUTO"
        case .speed:
            return String(format: "%4d", min(max(speed, 0), 9999))
        case .temperature:
            return String(format: "%3d%@", min(max(temperature, 0), 999), temperatureUnit == "f" ? "F" : "C")
        case .rpm:
            return String(format: "%4d", min(max(rpm, 0), 9999))
        case .gear:
            return "  \(testGear) "
        }
    }

    private var displayCaption: String {
        switch effectiveMode {
        case .automatic: return JL("تلقائي", "Automatic")
        case .speed: return speedUnit == "mph" ? JL("السرعة mph", "Speed mph") : JL("السرعة km/h", "Speed km/h")
        case .temperature: return temperatureUnit == "f" ? JL("حرارة ماء المحرك °F", "Engine coolant °F") : JL("حرارة ماء المحرك °C", "Engine coolant °C")
        case .rpm: return JL("دورات المحرك RPM", "Engine RPM")
        case .gear: return JL("نمرة الكير", "Gear position")
        }
    }

    var body: some View {
        ZStack {
            JourneyWallpaperView()

            ScrollView {
                VStack(spacing: 16) {
                    displayPreview
                    powerAndBrightness
                    modeSelector
                    automaticRules
                    testControls
                    connectionNote
                }
                .padding()
            }
        }
        .tint(.red)
    }

    private var displayPreview: some View {
        VStack(spacing: 12) {
            HStack {
                Label("TM1637 • 4 Digit", systemImage: "display")
                    .font(.subheadline.bold())
                Spacer()
                Circle()
                    .fill(isEnabled ? .green : .gray)
                    .frame(width: 8, height: 8)
                Text(isEnabled ? JL("تعمل", "Running") : JL("مطفيّة", "Off"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text(displayValue)
                .font(.system(size: 64, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .minimumScaleFactor(0.65)
                .lineLimit(1)
                .foregroundStyle(isEnabled ? Color.red : Color.red.opacity(0.18))
                .shadow(color: isEnabled ? .red.opacity(0.85) : .clear, radius: 13)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity)
                .background(.black, in: RoundedRectangle(cornerRadius: 18))
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(.red.opacity(isEnabled ? 0.32 : 0.10), lineWidth: 1)
                )

            Text(displayCaption)
                .font(.caption)
                .foregroundStyle(JourneyTheme.ink.opacity(0.55))
        }
        .glassCard(padding: 15)
    }

    private var powerAndBrightness: some View {
        VStack(spacing: 14) {
            Toggle(JL("تشغيل شاشة الـHUD", "Enable HUD display"), isOn: $isEnabled)
                .font(.subheadline.bold())

            HStack {
                Label(JL("السطوع", "Brightness"), systemImage: "sun.max.fill")
                    .font(.subheadline)
                Slider(value: $brightness, in: 0...7, step: 1)
                Text("\(Int(brightness))")
                    .font(.subheadline.monospacedDigit().bold())
                    .frame(width: 22)
            }
        }
        .glassCard(padding: 15)
    }

    private var modeSelector: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(JL("المعلومة المعروضة", "Displayed information")).font(.headline)
            Picker(JL("نوع العرض", "Display mode"), selection: $storedMode) {
                ForEach(DisplayMode.allCases) { mode in
                    Text(mode.title).tag(mode.rawValue)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .glassCard(padding: 15)
    }

    private var automaticRules: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(JL("ترتيب الوضع التلقائي", "Automatic mode order")).font(.headline)
            ruleRow(JL("السيارة واقفة", "Vehicle stationary"), value: JL("حرارة", "Temperature"))
            ruleRow(JL("السيارة تتحرك", "Vehicle moving"), value: JL("سرعة", "Speed"))
            ruleRow(JL("الحرارة عالية", "High temperature"), value: JL("حرارة فوراً", "Show temperature immediately"))
            ruleRow(JL("RPM عالي", "High RPM"), value: JL("RPM فوراً", "Show RPM immediately"))
            Divider().overlay(JourneyTheme.ink.opacity(0.08))
            Stepper(JL("تنبيه الحرارة: \(temperatureAlert)°C", "Temperature alert: \(temperatureAlert)°C"), value: $temperatureAlert, in: 90...125)
            Stepper(JL("حد RPM: \(rpmAlert)", "RPM threshold: \(rpmAlert)"), value: $rpmAlert, in: 2500...7000, step: 250)
        }
        .font(.subheadline)
        .glassCard(padding: 15)
    }

    private func ruleRow(_ title: String, value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(JourneyTheme.ink.opacity(0.65))
            Spacer()
            Text(value).bold().foregroundStyle(.red)
        }
    }

    private var testControls: some View {
        VStack(alignment: .leading, spacing: 13) {
            Toggle(JL("استخدم بيانات السيارة", "Use vehicle data"), isOn: $useLiveData)
                .font(.headline)

            if useLiveData {
                Text(vehicle.obdConnected ? JL("يعرض قراءات OBD عبر Bluetooth الحالية.", "Shows current OBD readings over Bluetooth.") : JL("قطعة OBD غير متصلة حالياً.", "OBD adapter is currently disconnected."))
                    .font(.caption)
                    .foregroundStyle(JourneyTheme.ink.opacity(0.50))
            } else {
                Stepper(JL("سرعة التجربة: \(testSpeed) km/h", "Test speed: \(testSpeed) km/h"), value: $testSpeed, in: 0...240)
                Stepper(JL("حرارة التجربة: \(testTemperature)°C", "Test temperature: \(testTemperature)°C"), value: $testTemperature, in: 20...130)
                Stepper(JL("RPM التجريبي: \(testRPM)", "Test RPM: \(testRPM)"), value: $testRPM, in: 0...8000, step: 250)
                Picker(JL("نمرة الكير", "Gear position"), selection: $testGear) {
                    ForEach(["P", "R", "N", "D", "1", "2", "3", "4", "5", "6"], id: \.self) {
                        Text($0).tag($0)
                    }
                }
                .pickerStyle(.segmented)
            }
        }
        .font(.subheadline)
        .glassCard(padding: 15)
    }

    private var connectionNote: some View {
        Label(
            JL("الصفحة جاهزة للمحاكاة. عند ربط كود البورد تُرسل له: وضع العرض، السطوع، الحدود، والقراءة الحالية عبر BLE.", "This page supports simulation. When board firmware is connected, display mode, brightness, thresholds and current readings are sent over BLE."),
            systemImage: "antenna.radiowaves.left.and.right"
        )
        .font(.caption)
        .foregroundStyle(JourneyTheme.ink.opacity(0.52))
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(padding: 14)
    }
}

private extension View {
    func glassCard(padding: CGFloat = 0) -> some View {
        let theme = HomeTheme.current
        let shape = RoundedRectangle(cornerRadius: theme.cornerRadius)
        return self
            .padding(padding)
            .background(theme.cardColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.ultraThinMaterial), in: shape)
            .shadow(color: theme.glow, radius: 8)
            .overlay(
                shape.stroke(theme.edge, lineWidth: theme.edgeWidth
                    )
            )
            .overlay(
                shape
                    .fill(LinearGradient(colors: [JourneyTheme.ink.opacity(0.08), .clear], startPoint: .top, endPoint: .center))
                    .allowsHitTesting(false)
            )
            .shadow(color: .black.opacity(0.20), radius: 12, y: 6)
    }
}

private struct ESPStatusView: View {
    @EnvironmentObject private var mqtt: MQTTService
    @AppStorage("journey.settings.speedUnit") private var speedUnit = "kmh"
    let vehicle: VehicleState
    let bluetoothStatus: String
    let deviceID: String?
    @State private var pulseMs = 450.0
    @State private var wakeDelayMs = 1000.0
    @State private var powerOffDelayMs = 2000.0
    @State private var hudBrightness = 5.0
    @State private var tempWarningC = 50.0
    @State private var tempWarningDirty = false
    @State private var pendingTempWarning: Int?
    @State private var tempSaveStatus = ""
    @State private var updateStatus = ""
    @State private var firmwareURL = ""
    @State private var showingFirmwareImporter = false
    @State private var selectedFirmwareName = ""
    @State private var selectedFirmwareBytes = 0
    @State private var selectedFirmwareSHA256 = ""
    @State private var selectedFirmwareData: Data?
    @State private var maintenanceMode = false
    @State private var powerSaveMode = 0
    @State private var powerSaveIdleMinutes = 30.0
    @State private var diagnosticReport = ""
    @State private var diagnosticMessage = ""

    var body: some View {
        let fresh = deviceID.flatMap { mqtt.freshStatuses[$0] }
        List { Group {
            Section {
                boardHero
                BigStats(items: [
                    (vehicle.online && vehicle.cellularRegistered ? vehicle.cellularNetwork : "—", JL("الشبكة", "Network")),
                    (vehicle.online ? vehicle.espBatteryPercent.map { String(format: "%.0f%%", $0) } ?? "—" : "—", JL("البطارية", "Battery")),
                    (vehicle.online ? vehicle.espTemperatureC.map { String(format: "%.0f°", $0) } ?? "—" : "—", JL("الحرارة", "Heat")),
                ])
                statusRow(JL("قطعة OBD", "OBD adapter"), vehicle.online && vehicle.obdConnected ? JL("متصلة", "Connected") : JL("بانتظار الاتصال", "Waiting for connection"))
                statusRow(JL("السيرفر", "Server"), vehicle.online && vehicle.cloudConnected ? JL("متصل", "Connected") : JL("غير متصل", "Disconnected"))
                JourneyVersionRows(vehicle: vehicle, mainOverride: fresh?.version)
            }
            Section {
              DisclosureGroup(JL("الاتصال المباشر", "Direct connection")) {
                let bleLinked = JLStored(bluetoothStatus).hasPrefix(JL("BLE متصل", "BLE connected"))
                Label(bleLinked ? JLStored(bluetoothStatus)
                      : (vehicle.online ? JL("بعيد عن السيارة — متصل عبر السيرفر", "Away from the car — connected via server")
                                        : JL("بانتظار السيارة — يرتبط تلقائياً لما تقرب", "Waiting for the car — links automatically when near")),
                      systemImage: bleLinked ? "antenna.radiowaves.left.and.right" : (vehicle.online ? "icloud.fill" : "antenna.radiowaves.left.and.right"))
                    .foregroundStyle(bleLinked ? .green : (vehicle.online ? JourneyTheme.highlight : .orange))
                statusRow(JL("حالة البورد", "Board status"), fresh != nil ? JL("FRESH HID متصل", "FRESH HID connected") : (vehicle.online ? JL("متصل", "Connected") : JL("بانتظار الاتصال", "Waiting for connection")))
                statusRow(JL("وقت التشغيل", "Uptime"), journeyUptimeText(fresh.map { Int($0.uptimeMs / 1000) } ?? Int(vehicle.uptimeSeconds)))
                statusRow(JL("طاقة الريموت", "Remote power"), fresh.map { $0.remotePower ? JL("مشتغلة", "On") : JL("مطفأة", "Off") } ?? (!vehicle.online ? JL("غير متاح", "Unavailable") : (vehicle.remotePowered ? JL("مشتغلة", "On") : JL("مطفأة", "Off"))))
                statusRow(JL("أجهزة المالك", "Owner devices"), fresh.map { JL("\($0.owners) / 10 مسجّل", "\($0.owners) / 10 registered") } ?? (vehicle.ownerStateKnown ? JL("\(vehicle.authorizedPhoneCount) / 10 مسجّل", "\(vehicle.authorizedPhoneCount) / 10 registered") : JL("بانتظار البورد", "Waiting for the board")))
                if let fresh {
                    statusRow(JL("آيفونات متصلة", "Connected phones"), "\(fresh.phones) / 3")
                    statusRow(JL("طلبات موافقة معلّقة", "Pending approval requests"), "\(fresh.pending)")
                    statusRow(JL("فصلات BLE", "BLE disconnections"), "\(fresh.disconnections)")
                    statusRow(JL("إعادة الإعلان", "Advertising recovery"), "\(fresh.advRetries)")
                    statusRow(JL("نسخة البورد", "Board firmware"), fresh.version)
                    if !fresh.gpioEnabled {
                        Label(JL("نسخة فحص: مخارج الريموت غير مفعّلة", "Bench mode: remote outputs disabled"),
                              systemImage: "shield.slash")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
              }
            }
            Section {
              DisclosureGroup(JL("صحة البورد", "Board health")) {
                if vehicle.espTemperatureC != nil { statusRow(JL("حرارة شريحة البورد", "Board chip temperature"), vehicle.online ? vehicle.espTemperatureC.map { String(format: "%.1f °C", $0) } ?? "—" : "—") }
                if vehicle.bleTemperatureC != nil {
                    statusRow(JL("حرارة قطعة البلوتوث", "Bluetooth module temperature"), vehicle.online ? vehicle.bleTemperatureC.map { String(format: "%.1f °C", $0) } ?? "—" : "—")
                }
                statusRow(JL("بطارية البورد", "Board battery"), vehicle.online && vehicle.espBatteryPercent != nil ? String(format: "%.0f%% · %.2f V", vehicle.espBatteryPercent ?? 0, vehicle.espBatteryVoltage ?? 0) : JL("غير متاحة — تحتاج حساس بطارية", "Unavailable — battery gauge required"))
                if vehicle.online, vehicle.espBatteryPercent != nil, let power = vehicle.espBatteryPowerState {
                    HStack {
                        Label(power == 1 ? JL("يشحن من الكهرباء الخارجية", "Charging from external power")
                              : power == 2 ? JL("ممتلئة · تعمل على الكهرباء الخارجية", "Full · running on external power")
                              : JL("تعمل على البطارية", "Running on battery"),
                              systemImage: power == 1 ? "bolt.fill" : power == 2 ? "powerplug.fill" : "battery.75")
                            .foregroundStyle(power == 0 ? Color.orange : Color.green)
                            .font(.subheadline)
                        Spacer()
                        if let rate = vehicle.espBatteryRate, abs(rate) >= 0.5 {
                            Text(String(format: "%+.1f%%/h", rate)).font(.caption).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
                Text(!vehicle.online || vehicle.espTemperatureC == nil ? JL("بانتظار قراءة حرارة فعلية", "Waiting for a live temperature reading") : vehicle.espThermalLevel >= 2 ? JL("حرارة مرتفعة جداً؛ افحص التهوية والتغذية", "Very high temperature; check ventilation and power") : vehicle.espThermalLevel == 1 ? JL("حرارة مرتفعة؛ افحص التهوية", "High temperature; check ventilation") : JL("الحرارة دون حد التنبيه", "Temperature below warning threshold"))
                    .foregroundStyle(vehicle.online && vehicle.espTemperatureC != nil && vehicle.espThermalLevel > 0 ? Color.orange : Color.secondary)
                statusRow(JL("حد التنبيه المحفوظ", "Saved warning threshold"), fresh != nil ? JL("غير مدعوم بإصدار فحص FRESH", "Not supported by FRESH bench firmware") : (vehicle.espTempWarningC.map { "\($0) °C" } ?? JL("بانتظار البورد", "Waiting for the board")))
                statusRow(JL("بداية تنبيه الحرارة", "Temperature warning starts at"), "\(Int(tempWarningC)) °C")
                Slider(value: $tempWarningC, in: 35...75, step: 1, onEditingChanged: { editing in
                    if editing { tempWarningDirty = true; tempSaveStatus = "" }
                }).disabled(fresh != nil || !vehicle.online || vehicle.espTempWarningC == nil || pendingTempWarning != nil)
                Button(JL("حفظ حد التنبيه على البورد", "Save warning threshold to the board")) { saveTempWarning() }
                    .disabled(!vehicle.online || vehicle.espTempWarningC == nil || pendingTempWarning != nil || Int(tempWarningC) == vehicle.espTempWarningC)
                if !tempSaveStatus.isEmpty { Text(tempSaveStatus).font(.footnote) }
                Text(JL("الافتراضي 50°C؛ التصعيد عند 80°C. هذه حرارة الشريحة، وليست حرارة البطارية أو المقصورة.", "Default 50°C; escalation at 80°C. This is chip temperature, not battery or cabin temperature.")).font(.caption)
                if vehicle.online && vehicle.espResetReason == 9 {
                    Text(JL("آخر إعادة تشغيل: هبوط تغذية (Brownout)، وليس إثباتاً لعطل حراري.", "Last reset: brownout; this does not prove a thermal fault.")).foregroundStyle(.orange)
                }
              }
            }
            Section {
              DisclosureGroup(JL("تشخيص البورد الكامل", "Full board diagnostics")) {
                Button {
                    guard let deviceID else { return }
                    _ = mqtt.requestFullDiagnostics(for: deviceID, via: .bluetooth)
                } label: {
                    Label(JL("سحب التشخيص عبر البلوتوث", "Download diagnostics via Bluetooth"),
                          systemImage: "antenna.radiowaves.left.and.right")
                }
                .disabled(deviceID == nil || mqtt.diagnosticTransferBusy)
                Button {
                    guard let deviceID else { return }
                    _ = mqtt.requestFullDiagnostics(for: deviceID, via: .cloud)
                } label: {
                    Label(JL("سحب التشخيص عبر الإنترنت", "Download diagnostics via Internet"),
                          systemImage: "icloud.and.arrow.down")
                }
                .disabled(deviceID == nil || mqtt.diagnosticTransferBusy)
                if mqtt.diagnosticTransferBusy {
                    ProgressView(mqtt.diagnosticTransferStatus)
                }
                if !mqtt.diagnosticTransferStatus.isEmpty {
                    Text(mqtt.diagnosticTransferStatus)
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if !mqtt.fullDiagnosticReport.isEmpty {
                    Button(JL("نسخ ملف التشخيص", "Copy diagnostics"), systemImage: "doc.on.doc") {
                        UIPasteboard.general.string = mqtt.fullDiagnosticReport
                    }
                    ShareLink(item: mqtt.fullDiagnosticReport) {
                        Label(JL("مشاركة ملف التشخيص", "Share diagnostics"),
                              systemImage: "square.and.arrow.up")
                    }
                    Text(mqtt.fullDiagnosticReport)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
                Text(JL("اختَر البلوتوث للفحص المحلي أو الإنترنت للفحص عن بُعد. كل مسار مستقل ولا يتحول تلقائياً إلى الثاني.",
                        "Choose Bluetooth for local diagnostics or Internet for remote diagnostics. Each route is independent and never silently switches."))
                    .font(.caption).foregroundStyle(.secondary)
              }
            }
            Section {
              DisclosureGroup(JL("OBD عبر BLE", "OBD over BLE")) {
                statusRow(JL("قطعة OBD", "OBD adapter"), vehicle.obdConnected ? JL("متصلة", "Connected") : JL("بانتظار الاتصال", "Waiting for connection"))
                statusRow(JL("السرعة", "Speed"), speedUnit == "mph" ? "\(Int((Double(vehicle.speedKph) * 0.621371).rounded())) mph" : "\(vehicle.speedKph) km/h")
                statusRow(JL("الردود/ث", "Responses/s"), "\(vehicle.obdResponseRate)")
                statusRow(JL("آخر حدث", "Last event"), vehicle.lastEvent)
              }
            }
            Section {
              DisclosureGroup(JL("إعدادات محفوظة على البورد", "Settings saved on the board")) {
                settingSlider(JL("نبضة زر الريموت", "Remote button pulse"), value: $pulseMs, range: 100...2000, suffix: "ms")
                settingSlider(JL("انتظار تشغيل الريموت", "Remote wake delay"), value: $wakeDelayMs, range: 100...5000, suffix: "ms")
                settingSlider(JL("فصل طاقة الريموت", "Remote power off delay"), value: $powerOffDelayMs, range: 200...10000, suffix: "ms")
                HStack {
                    Text(JL("سطوع شاشة HUD", "HUD brightness"))
                    Spacer()
                    Stepper("\(Int(hudBrightness))", value: $hudBrightness, in: 0...7)
                        .labelsHidden()
                    Text("\(Int(hudBrightness))")
                        .foregroundStyle(.secondary)
                }
                Button(JL("حفظ الإعدادات على البورد", "Save settings to the board"), systemImage: "square.and.arrow.down") { saveSettings() }
                    .disabled(deviceID == nil)
              }
            }
            Section {
              DisclosureGroup(JL("الحماية والطاقة", "Security and power")) {
                Toggle(JL("وضع الصيانة", "Maintenance mode"), isOn: $maintenanceMode)
                    .onChange(of: maintenanceMode) { enabled in setMaintenance(enabled) }
                Picker(JL("توفير الطاقة", "Power saving"), selection: $powerSaveMode) {
                    Text(JL("إلغاء", "Cancel")).tag(0)
                    Text(JL("يدوي", "Manual")).tag(1)
                    Text(JL("تلقائي", "Automatic")).tag(2)
                }
                .pickerStyle(.segmented)
                if powerSaveMode == 2 {
                    settingSlider(JL("بدء التوفير بعد", "Start saving after"), value: $powerSaveIdleMinutes, range: 1...720, suffix: JL("دقيقة", "minutes"))
                }
                Button(JL("حفظ وضع الطاقة", "Save power mode"), systemImage: "battery.75percent") { savePowerMode() }
                    .disabled(deviceID == nil)
                Button(JL("إضافة بطاقة NFC الآن", "Add NFC card now"), systemImage: "wave.3.right.circle.fill") { send(.nfcEnroll) }
                    .disabled(deviceID == nil)
                Button(JL("حذف بطاقة NFC", "Delete NFC card"), systemImage: "trash") { send(.nfcForget) }
                    .disabled(deviceID == nil)
              }
            }
            Section {
              DisclosureGroup(JL("تحديث Firmware", "Firmware update")) {
                Button(JL("اختيار ملف firmware.bin من الآيفون", "Choose firmware.bin from iPhone"), systemImage: "doc.badge.plus") {
                    showingFirmwareImporter = true
                }
                if !updateStatus.isEmpty {
                    Text(updateStatus)
                        .font(.footnote)
                        .foregroundStyle(selectedFirmwareData == nil ? .orange : .green)
                }
                if !selectedFirmwareName.isEmpty {
                    Text("\(selectedFirmwareName) · \(selectedFirmwareBytes) bytes")
                    Text("SHA-256: \(selectedFirmwareSHA256)")
                        .font(.caption2)
                        .textSelection(.enabled)
                        .font(.footnote)
                    Text(JL("تم اختيار الملف فقط. النقل المباشر عبر MQTT يحتاج دعم استقبال OTA بالفيرموير قبل تفعيل الإرسال.", "File selected only. MQTT OTA streaming requires board firmware receiver support before transmission can be enabled."))
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }

                Button(JL("إرسال الملف عبر الإنترنت MQTT", "Send file over Internet MQTT"), systemImage: "arrow.up.doc") {
                    guard let data = selectedFirmwareData, let deviceID else { return }
                    updateStatus = mqtt.beginFirmwareTransfer(data, to: deviceID)
                        ? JL("تم إرسال طلب بدء OTA؛ بانتظار موافقة البورد", "OTA negotiation sent; waiting for the board approval")
                        : mqtt.firmwareTransferStatus
                }
                .disabled(deviceID == nil || selectedFirmwareData == nil || mqtt.firmwareTransferBusy || mqtt.connection != .connected)
                if mqtt.firmwareTransferBusy {
                    ProgressView(value: mqtt.firmwareTransferProgress)
                    Button(JL("إلغاء النقل", "Cancel transfer"), role: .cancel) {
                        mqtt.cancelFirmwareTransfer()
                    }
                }
                if !mqtt.firmwareTransferStatus.isEmpty {
                    Text(mqtt.firmwareTransferStatus).font(.footnote)
                }
                TextField(JL("رابط HTTPS لملف firmware.bin", "HTTPS URL for firmware.bin"), text: $firmwareURL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                Button(JL("تحديث عبر 4G من الرابط", "Update via 4G from URL"), systemImage: "antenna.radiowaves.left.and.right") {
                    updateThrough4G()
                }
                .disabled(deviceID == nil || !isValidFirmwareURL)
                Text(JL("يقبل رابط HTTPS مباشر أو رابط Cloudflare R2 موقّع بعد firmware.bin. إرسال الرابط لا يعني نجاح التنزيل أو التثبيت.", "The update URL must provide a directly downloadable firmware.bin. The board downloads it through its cellular connection, then restarts."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
              }
            }
            Section {
                Text(JL("الإعدادات تحفظ داخل البورد، لذلك تبقى بعد فصل الكهرباء ولا تحتاج كمبيوتر.", "Settings are stored on the board and remain after power loss. No computer is required."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
.listRowBackground(JourneyRowBackground())
}
        .journeyThemedList()
        .fileImporter(isPresented: $showingFirmwareImporter, allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }
                selectedFirmwareData = nil
                selectedFirmwareName = ""
                selectedFirmwareBytes = 0
                selectedFirmwareSHA256 = ""
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                guard url.pathExtension.lowercased() == "bin" else {
                    updateStatus = JL("اختار ملف BIN الخاص بالبورد", "Select a board firmware .bin file")
                    return
                }
                do {
                    let values = try url.resourceValues(forKeys: [.fileSizeKey])
                    let count = values.fileSize ?? 0
                    guard (262_144...3_145_728).contains(count) else {
                        updateStatus = JL("حجم الفيرموير خارج الحدود المتوقعة", "Firmware size outside expected range")
                        return
                    }
                    let firmwareData = try Data(contentsOf: url)
                    guard count == 0 || firmwareData.count == count else {
                        updateStatus = JL("حجم الملف غير متطابق", "Firmware size mismatch")
                        return
                    }
                    guard firmwareData.first == 0xE9 else {
                        updateStatus = JL("ملف BIN ليس فيرموير البورد صالح", "Invalid board firmware BIN")
                        return
                    }
                    selectedFirmwareSHA256 = SHA256.hash(data: firmwareData).map { String(format: "%02x", $0) }.joined()
                    selectedFirmwareData = firmwareData
                    selectedFirmwareName = url.lastPathComponent
                    selectedFirmwareBytes = firmwareData.count
                    updateStatus = JL("تم اختيار الملف؛ جاهز لطلب النقل عبر MQTT عند اتصال البورد", "Firmware selected; ready to negotiate MQTT transfer when the board is online")
                } catch {
                    updateStatus = JL("تعذر قراءة الملف", "Could not read selected file")
                }
            case .failure:
                updateStatus = JL("تعذر اختيار الملف", "Could not select file")
            }
        }
        .onAppear { loadSettings(); syncTempWarning() }
        .onChange(of: vehicle.espTempWarningC) { _ in syncTempWarning() }
    }

    private var boardHero: some View {
        let good = vehicle.online && vehicle.obdConnected && vehicle.espThermalLevel == 0
        let title = !vehicle.online ? JL("القطعة غير متصلة", "The module is offline")
            : vehicle.espThermalLevel > 0 ? JL("حرارة القطعة مرتفعة", "The module is running hot")
            : !vehicle.obdConnected ? JL("قطعة OBD غير متصلة", "The OBD adapter is not connected")
            : JL("القطعة تمام", "The module is fine")
        let note = !vehicle.online ? JL("تأكد من الشريحة والإنترنت، أو اقترب من السيارة.", "Check the SIM and the internet, or go near the car.")
            : JL("متصلة بالتطبيق", "Connected to the app")
        return StatusHeroCard(good: good, title: title, note: note)
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
    }

    private func captureDiagnostics() {
        guard let deviceID else { return }
        let v = mqtt.state(for: deviceID)
        let stamp = ISO8601DateFormatter().string(from: Date())
        let value: (Bool) -> String = { $0 ? "YES" : "NO" }
        let report: [String] = [
            "JOURNEY board TELEMETRY DIAGNOSTICS",
            "Captured: \(stamp)",
            "Device: \(deviceID)",
            "NOTE: Latest received telemetry, NOT raw board serial output.",
            "",
            "[CONNECTIVITY]",
            "BLE: \(mqtt.bluetoothStatus)",
            "MQTT: \(mqtt.connection.title)",
            "Telemetry source: MQTT ONLY (BLE local controls/events)",
            "Last cloud telemetry age: \(mqtt.cloudTelemetryAge(for: deviceID).map { String(format: "%.1f seconds", $0) } ?? "NEVER RECEIVED")",
            "Board online: \(value(v.online))",
            "Cloud connected: \(value(v.cloudConnected))",
            "Internet route: \(v.internetRoute)",
            "Cellular enabled: \(value(v.cellularEnabled))",
            "Cellular registered: \(value(v.cellularRegistered))",
            "Cellular attached: \(value(v.cellularDataAttached))",
            "Cellular status: \(v.cellularStatus)",
            "Cellular network: \(v.cellularNetwork)",
            "Cellular signal: \(v.cellularSignalDBm) dBm",
            "BLE RSSI: \(v.bluetoothRSSI) dBm",
            "",
            "[board]",
            "Firmware: \(v.firmwareVersion)",
            "Uptime: \(v.uptimeSeconds) s",
            "Reset reason: \(v.espResetReason)",
            "Temperature: \(v.espTemperatureC.map { String(format: "%.2f C", $0) } ?? "N/A")",
            "BLE module temperature: \(v.bleTemperatureC.map { String(format: "%.2f C", $0) } ?? "N/A")",
            "BLE module firmware: \(v.bleFirmwareVersion.isEmpty ? "N/A" : v.bleFirmwareVersion)",
            "Battery voltage: \(v.espBatteryVoltage.map { String(format: "%.2f V", $0) } ?? "N/A")",
            "Battery percent: \(v.espBatteryPercent.map { String(format: "%.1f%%", $0) } ?? "N/A")",
            "Battery power state: \(v.espBatteryPowerState.map { ["on battery", "charging", "full on external power"][$0] } ?? "N/A") rate=\(v.espBatteryRate.map { String(format: "%.1f%%/h", $0) } ?? "N/A")",
            "Thermal level: \(v.espThermalLevel)",
            "Sleeping: \(value(v.espSleeping))",
            "Remote powered: \(value(v.remotePowered))",
            "Owner state known: \(value(v.ownerStateKnown))",
            "Registered owner phones: \(v.authorizedPhoneCount)",
            "",
            "[OBD / CAN]",
            "Adapter: \(v.obdAdapterName)",
            "Connected: \(value(v.obdConnected))",
            "Status: \(v.obdStatus)",
            "CAN awake: \(value(v.canAwake))",
            "Ignition: \(v.ignitionState)",
            "Responses/s: \(v.obdResponseRate)",
            "Total responses: \(v.obdTotalResponses)",
            "Last reply: \(v.obdLastReply)",
            "Read diagnostics: \(v.readDiagnostics)",
            "RPM: \(v.rpm) (valid=\(value(v.rpmValid)))",
            "Speed: \(v.speedKph) km/h (valid=\(value(v.speedValid)))",
            "Coolant: \(v.coolantC) C (valid=\(value(v.coolantValid)))",
            "Vehicle battery: \(v.batteryVoltage) V",
            "Fuel: \(v.fuelLevelPercent)% (valid=\(value(v.fuelLevelValid)))",
            "DTC: \(v.diagnosticCodes.joined(separator: ", "))",
            "",
            "[BODY / EVENTS]",
            "Doors valid: \(value(v.doorsValid))",
            "Door known mask: \(v.doorKnownMask)",
            "Door open mask: \(v.doorOpenMask)",
            "Lights valid: \(value(v.lightsValid))",
            "Turns valid: \(value(v.turnsValid))",
            "Last event: \(v.lastEvent)",
            "Event type: \(v.vehicleEventType)",
            "Event text: \(v.vehicleEventText)",
            "",
            "[GPS]",
            "Valid: \(value(v.gpsValid))",
            "Coordinates: \(v.gpsValid ? "\(v.latitude), \(v.longitude)" : "N/A")"
        ]
        diagnosticReport = report.joined(separator: "\n")
        diagnosticMessage = JL("تم التقاط أحدث بيانات متوفرة. انسخ التقرير وأرسله للفحص.", "Latest available telemetry captured. Copy the report to share.")
    }

    private func statusRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
    }

    private func settingSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, suffix: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(title); Spacer(); Text("\(Int(value.wrappedValue)) \(suffix)").foregroundStyle(.secondary) }
            Slider(value: value, in: range, step: 50)
        }
    }

    private func loadSettings() {
        pulseMs = Double(vehicle.remotePulseMs)
        wakeDelayMs = Double(vehicle.remoteWakeDelayMs)
        powerOffDelayMs = Double(vehicle.remotePowerOffDelayMs)
        hudBrightness = Double(vehicle.hudBrightness)
        maintenanceMode = vehicle.maintenanceMode
        powerSaveMode = vehicle.powerSaveMode
        powerSaveIdleMinutes = Double(vehicle.powerSaveIdleMinutes)
    }

    private func syncTempWarning() {
        guard let saved = vehicle.espTempWarningC else { return }
        if pendingTempWarning == saved {
            pendingTempWarning = nil
            tempWarningDirty = false
            tempSaveStatus = JL("أكد البورد حفظ حد التنبيه", "The board confirmed the saved warning threshold")
        }
        if !tempWarningDirty && pendingTempWarning == nil { tempWarningC = Double(saved) }
    }

    private func saveTempWarning() {
        guard let deviceID, vehicle.online, vehicle.espTempWarningC != nil else { return }
        let target = Int(tempWarningC)
        let settings = ESPRuntimeSettings(espTempWarningC: target)
        guard mqtt.sendESPSettings(settings, to: deviceID) else {
            tempSaveStatus = JL("تعذر الإرسال؛ تحقق من الاتصال", "Could not send; check the connection")
            return
        }
        pendingTempWarning = target
        tempSaveStatus = JL("تم الإرسال؛ بانتظار تأكيد البورد", "Sent; waiting for board confirmation")
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 10_000_000_000)
            if pendingTempWarning == target {
                pendingTempWarning = nil
                tempSaveStatus = JL("لم يصل تأكيد؛ تحقق من الاتصال وأعد المحاولة", "No confirmation received; check the connection and retry")
            }
        }
    }

    private func saveSettings() {
        guard let deviceID else { return }
        let settings = ESPRuntimeSettings(remotePulseMs: Int(pulseMs), remoteWakeDelayMs: Int(wakeDelayMs), remotePowerOffDelayMs: Int(powerOffDelayMs), hudBrightness: Int(hudBrightness))
        updateStatus = mqtt.sendESPSettings(settings, to: deviceID) ? JL("تم إرسال الإعدادات إلى البورد", "Settings sent to the board") : JL("تعذر إرسال الإعدادات", "Could not send settings")
    }

    private var isValidFirmwareURL: Bool {
        let trimmed = firmwareURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: trimmed),
              parts.scheme?.lowercased() == "https",
              let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil,
              parts.path.lowercased().hasSuffix("/firmware.bin") else { return false }
        // Signed R2 links use query parameters after the .bin path.
        return true
    }

    private func updateThrough4G() {
        guard let deviceID else { return }
        guard isValidFirmwareURL else {
            updateStatus = JL("الرابط غير صالح: يجب أن يكون HTTPS ومساره firmware.bin", "Invalid URL: HTTPS and firmware.bin path required")
            return
        }
        updateStatus = mqtt.sendFirmwareURL(firmwareURL.trimmingCharacters(in: .whitespacesAndNewlines), to: deviceID)
            ? JL("تم إرسال أمر التحديث؛ انتظر تأكيد البورد قبل اعتبار التحديث ناجحاً", "OTA command sent; wait for board confirmation before treating update as successful")
            : JL("تعذر إرسال رابط التحديث", "Could not send update URL")
    }

    private func setMaintenance(_ enabled: Bool) {
        send(.maintenanceMode, maintenanceMode: enabled)
    }

    private func savePowerMode() {
        guard let deviceID else { return }
        let command = VehicleCommand(action: .powerSave, powerSave: PowerSaveSettings(mode: powerSaveMode, idleMinutes: Int(powerSaveIdleMinutes)))
        updateStatus = mqtt.sendESPCommand(command, to: deviceID) ? JL("تم حفظ وضع توفير الطاقة", "Power saving mode saved") : JL("تعذر حفظ وضع الطاقة", "Could not save power mode")
    }

    private func send(_ action: BenchAction, maintenanceMode: Bool? = nil) {
        guard let deviceID else { return }
        let command = VehicleCommand(action: action, maintenanceMode: maintenanceMode)
        updateStatus = mqtt.sendESPCommand(command, to: deviceID) ? JL("تم إرسال الأمر إلى البورد", "Command sent to the board") : JL("تعذر إرسال الأمر", "Could not send command")
    }
}

private struct OBDStatusView: View {
    @EnvironmentObject private var mqtt: MQTTService
    let vehicle: VehicleState
    let deviceID: String?
    @StateObject private var faceID = FaceIDAuthenticator()
    @State private var clearConfirmation = false
    @State private var statusMessage = ""

    // 2.4.250: the page answers "is the car all right?" first; the technical
    // readings are folded away at the bottom.
    @ObservedObject private var care = CarCareStore.shared
    @State private var openCodes: Set<String> = []
    @State private var showManual = false
    @State private var showPast = false
    @State private var showDetails = false

    var body: some View {
        ZStack {
            JourneyWallpaperView()

            ScrollView {
                VStack(spacing: 12) {
                    Text(JL("فحص السيارة", "Car check")).font(.title3.bold())
                    hero
                    ForEach(codes, id: \.self) { code in
                        VStack(alignment: .leading, spacing: 4) {
                            codeCard(code)
                            if timesSeen(code) > 0 {
                                Text(JL("رجع! مسجل قبل \(timesSeen(code)) مرة", "Back again: \(timesSeen(code)) earlier in the history"))
                                    .font(.caption2.bold()).foregroundStyle(.orange).padding(.horizontal, 6)
                            }
                            if let since = seenAt(code, in: vehicle.dtcSince) {
                                Text(JL("موجود من ", "Present since ") + since)
                                    .font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 6)
                            }
                        }
                    }
                    clearCard
                    readingsCard
                    if let deviceID { WorkshopReportButton(deviceID: deviceID) }
                    foldedCard
                    if !statusMessage.isEmpty {
                        Text(JLStored(statusMessage)).font(.caption).foregroundStyle(JourneyTheme.accent)
                    }
                }
                .padding()
                .padding(.top, 4)
                .padding(.bottom, 120)
            }
        }
    }

    /// Every code once, whichever lists it is in.
    private var codes: [String] {
        var seen = Set<String>()
        return (vehicle.diagnosticCodes + vehicle.pendingCodes + vehicle.permanentCodes).filter { seen.insert($0).inserted }
    }
    private var scanned: Bool { vehicle.obdDtcAgeSec >= 0 }

    private var heroTitle: String {
        if vehicle.obdDtcBusy { return JL("جاري الفحص…", "Scanning…") }
        switch codes.count {
        case 0: return scanned ? JL("السيارة سليمة", "The car is fine") : JL("ما صار فحص بعد", "Not scanned yet")
        case 1: return JL("أكو عطل واحد", "1 fault")
        case 2: return JL("أكو عطلين", "2 faults")
        default: return JL("أكو \(codes.count) أعطال", "\(codes.count) faults")
        }
    }
    private var heroColor: Color { !codes.isEmpty ? .orange : scanned ? .green : .gray }
    private var heroNote: String {
        if let failure = failureText { return failure }
        if scanned { return JL("آخر فحص ", "Last scan ") + ageText(vehicle.obdDtcAgeSec) }
        if !vehicle.obdConnected { return JL("بانتظار قطعة OBD", "Waiting for the OBD adapter") }
        return JL("شغّل السويج ودوس افحص", "Turn the ignition on and scan")
    }

    private var hero: some View {
        VStack(spacing: 10) {
            Image(systemName: !codes.isEmpty ? "exclamationmark" : scanned ? "checkmark" : "questionmark")
                .font(.system(size: 28, weight: .heavy))
                .frame(width: 56, height: 56)
                .background(Color.white.opacity(0.16), in: Circle())
            Text(heroTitle).font(.title2.bold())
            Text(heroNote).font(.footnote).opacity(0.85).multilineTextAlignment(.center)
            Button { scanTroubleCodes() } label: {
                Text(JL("افحص هسه", "Scan now"))
                    .font(.headline)
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.95), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(deviceID == nil || vehicle.obdDtcBusy || !vehicle.obdConnected)
            .opacity(deviceID == nil || vehicle.obdDtcBusy || !vehicle.obdConnected ? 0.5 : 1)
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity)
        .background {
            // Dark underneath, so the white text reads on the light theme too.
            ZStack {
                RoundedRectangle(cornerRadius: 22).fill(Color.black.opacity(0.55))
                RoundedRectangle(cornerRadius: 22)
                    .fill(LinearGradient(colors: [heroColor.opacity(0.75), heroColor.opacity(0.35)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            }
        }
    }

    private func codeCard(_ raw: String) -> some View {
        let e = TroubleCodeDictionary.describe(raw)
        let open = openCodes.contains(raw)
        let tint: Color = e.severity == .urgent ? .red : e.severity == .check ? .orange : .blue
        var kinds: [String] = []
        if vehicle.diagnosticCodes.contains(raw) { kinds.append(JL("مخزن", "Stored")) }
        if vehicle.pendingCodes.contains(raw) { kinds.append(JL("معلق", "Pending")) }
        if vehicle.permanentCodes.contains(raw) { kinds.append(JL("دائم", "Permanent")) }
        return Button {
            if open { openCodes.remove(raw) } else { openCodes.insert(raw) }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(e.code).font(.headline.monospacedDigit())
                    Spacer()
                    Text(kinds.joined(separator: " · "))
                        .font(.caption2.bold())
                        .foregroundStyle(tint)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(tint.opacity(0.15), in: Capsule())
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(.secondary)
                }
                Text(e.title).font(.subheadline)
                if open {
                    Divider()
                    Text(e.advice).font(.caption).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(JourneyTheme.card, in: RoundedRectangle(cornerRadius: 16))
            .overlay(alignment: .leading) {
                Capsule().fill(tint).frame(width: 4).padding(.vertical, 12)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var clearCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let auto = vehicle.dtcAuto {
                Toggle(JL("امسح الأخطاء من تنطفي السيارة", "Clear codes when the engine stops"),
                       isOn: Binding(get: { auto }, set: { setAutoClear($0) }))
                    .font(.subheadline)
                Text(JL("تنحفظ قبل المسح ويوصلك إشعار.", "They are recorded first and you get a notification."))
                    .font(.caption).foregroundStyle(.secondary)
                Divider()
            }
            DisclosureGroup(JL("المسح اليدوي", "Clear by hand"), isExpanded: $showManual) {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle(JL("أفهم أن المسح قد يطفي اللمبة مؤقتاً", "I understand clearing may temporarily turn off the warning lamp"), isOn: $clearConfirmation)
                        .font(.caption)
                    Button(vehicle.obdClearInProgress ? JL("جاري مسح الأخطاء…", "Clearing trouble codes…") : JL("مسح أخطاء السيارة", "Clear vehicle trouble codes"), systemImage: "trash.slash") {
                        clearTroubleCodes()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(deviceID == nil || !vehicle.rpmValid || vehicle.simulatedEngineRunning || !clearConfirmation || vehicle.obdClearInProgress)
                    if vehicle.simulatedEngineRunning {
                        Text(JL("أطفئ المحرك أولاً؛ المسح مقفول أثناء التشغيل.", "Stop the engine first. Clearing is blocked while running."))
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
                .padding(.top, 8)
            }
            .font(.subheadline)
        }
        .padding(14)
        .background(JourneyTheme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var readingsCard: some View {
        VStack(spacing: 12) {
            if let f = care.fuelShown(vehicle) {
                let liters = Int((Double(f.percent) / 100 * care.tankLiters).rounded())
                reading("fuelpump.fill", JL("البانزين", "Fuel"),
                        "\(f.percent)% · " + JL("حوالي \(liters) لتر", "about \(liters) L"))
            } else {
                reading("fuelpump.fill", JL("البانزين", "Fuel"), JL("ينقرا من يشتغل المحرك", "Read once the engine runs"))
            }
            reading("minus.plus.batteryblock.fill", JL("البطارية", "Battery"),
                    vehicle.batteryVoltage > 0 ? String(format: "%.1f V", vehicle.batteryVoltage) : "—")
            reading("powerplug.fill", JL("قطعة OBD", "OBD adapter"),
                    vehicle.obdConnected ? JL("متصلة", "Connected") : JL("بانتظار الاتصال", "Waiting"),
                    color: vehicle.obdConnected ? .green : .orange)
        }
        .padding(14)
        .background(JourneyTheme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private func reading(_ icon: String, _ title: String, _ value: String, color: Color = .secondary) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(JourneyTheme.accent).frame(width: 24)
            Text(title)
            Spacer()
            Text(value).monospacedDigit().foregroundStyle(color)
        }
        .font(.subheadline)
    }

    /// "epoch|stored|pending;…", newest first.
    private var pastClears: [String] { vehicle.dtcLog.split(separator: ";").map(String.init) }

    private var foldedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            DisclosureGroup(isExpanded: $showPast) {
                VStack(alignment: .leading, spacing: 10) {
                    if !vehicle.dtcHist.isEmpty {
                        ForEach(Array(vehicle.dtcHist.split(separator: ";").map(String.init).enumerated()), id: \.offset) { item in
                            pastCode(item.element)
                        }
                    } else {
                        if pastClears.isEmpty {
                            Text(JL("ماكو سجل", "Nothing yet")).font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(pastClears, id: \.self) { entry in
                            pastClear(entry)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            } label: {
                Label(JL("سجل الأخطاء", "Fault history"), systemImage: "clock.arrow.circlepath")
            }
            Divider()
            DisclosureGroup(isExpanded: $showDetails) {
                technicalRows.padding(.top, 8)
            } label: {
                Label(JL("تفاصيل فنية", "Technical details"), systemImage: "gearshape.fill")
            }
        }
        .font(.subheadline)
        .padding(14)
        .background(JourneyTheme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    /// How many times a code is in the history.
    private func timesSeen(_ code: String) -> Int {
        vehicle.dtcHist.split(separator: ";").filter {
            let parts = $0.split(separator: "|", omittingEmptySubsequences: false)
            return parts.count >= 4 && parts[1] == code
        }.count
    }

    /// One code that went away: "end|code|since|c or s".
    @ViewBuilder private func pastCode(_ entry: String) -> some View {
        let parts = entry.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        if parts.count >= 4 {
            let e = TroubleCodeDictionary.describe(parts[1])
            VStack(alignment: .leading, spacing: 3) {
                Text("\(e.code) — \(e.title)").font(.subheadline.bold())
                if timesSeen(parts[1]) > 1 {
                    Text(JL("تكرر \(timesSeen(parts[1])) مرات", "\(timesSeen(parts[1])) times in the history"))
                        .font(.caption.bold()).foregroundStyle(.orange)
                }
                if !clearedTime(parts[2]).isEmpty {
                    Text(JL("ظهر ", "First seen ") + clearedTime(parts[2])).font(.caption).foregroundStyle(.secondary)
                }
                Text((parts[3] == "c" ? JL("انمسح ", "Cleared ") : JL("راح وحده ", "Went by itself ")) + clearedTime(parts[0]))
                    .font(.caption).foregroundStyle(parts[3] == "c" ? Color.secondary : Color.green)
            }
        }
    }

    @ViewBuilder private func pastClear(_ entry: String) -> some View {
        let parts = entry.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        if parts.count >= 3 {
            var seen = Set<String>()
            let list = (parts[1] + "," + parts[2]).split(separator: ",").map(String.init).filter { seen.insert($0).inserted }
            VStack(alignment: .leading, spacing: 4) {
                Text(JL("انمسحت ", "Cleared ") + clearedTime(parts[0])).font(.subheadline.bold())
                ForEach(list, id: \.self) { raw in
                    let e = TroubleCodeDictionary.describe(raw)
                    Text("\(e.code) — \(e.title)").font(.caption).foregroundStyle(.secondary)
                    if parts.count > 3, let since = seenAt(raw, in: parts[3]) {
                        Text(JL("ظهر ", "First seen ") + since).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var technicalRows: some View {
        VStack(alignment: .leading, spacing: 8) {
            obdRow(JL("الحالة", "Status"), obdStatusArabic(vehicle.obdStatus))
            obdRow(JL("الردود بالثانية", "Responses per second"), "\(vehicle.obdResponseRate)")
            obdRow(JL("فحص PIDs", "PID scan"), vehicle.obdStandardScanComplete ? JL("اكتمل: \(vehicle.obdSupportedPids) مدعوم", "Complete: \(vehicle.obdSupportedPids) supported") : "\(vehicle.obdScanProgress)% — \(vehicle.obdScannedPids)/\(vehicle.obdSupportedPids)")
            obdRow(JL("PID الحالي", "Current PID"), vehicle.obdCurrentPid.isEmpty ? "—" : vehicle.obdCurrentPid)
            obdRow(JL("مجموع الردود", "Total responses"), "\(vehicle.obdTotalResponses)")
            obdRow(JL("صلاحية المحرك", "Engine reading"), vehicle.rpmValid ? JL("صالحة", "Valid") : JL("غير متاحة", "Unavailable"))
            obdRow(JL("الأبواب", "Doors"), vehicle.doorsValid ? (vehicle.simulatedDoorsOpen ? JL("مفتوحة", "Open") : JL("مغلقة", "Closed")) : "—")
            obdRow(JL("الإضاءة", "Lights"), !vehicle.lightsValid ? "—" : vehicle.lightsAuto ? JL("أوتو", "AUTO") : vehicle.headlightsOn ? JL("ضوء كامل", "Headlights") : vehicle.parkingLightsOn ? JL("ضوء خفيف", "Parking") : JL("طافي", "OFF"))
            obdRow(JL("الإشارات", "Turn signals"), vehicle.turnsValid ? "L:\(vehicle.leftSignalOn ? 1 : 0) R:\(vehicle.rightSignalOn ? 1 : 0)" : "—")
            Text(vehicle.readDiagnostics).font(.caption.monospaced()).textSelection(.enabled)
            obdRow("RPM", vehicle.rpmValid ? "\(vehicle.rpm)" : "—")
            obdRow(JL("الكير", "Gear"), vehicle.gearSelectorValid ? vehicle.gearSelector : "—")
            obdRow(JL("السرعة", "Speed"), !vehicle.speedValid ? "—" : UserDefaults.standard.string(forKey: "journey.settings.speedUnit") == "mph" ? "\(Int((Double(vehicle.speedKph) * 0.621371).rounded())) mph" : "\(vehicle.speedKph) km/h")
            obdRow(JL("فولت البطارية", "Battery voltage"), vehicle.batteryVoltage > 0 ? String(format: "%.2f V", vehicle.batteryVoltage) : "—")
            obdRow(JL("حالة السويتش / ACC", "Ignition / ACC status"), ignitionStateArabic(vehicle.ignitionState))
            obdRow(JL("حالة CAN", "CAN status"), vehicle.canAwake ? JL("صاحي", "Awake") : JL("نايم / بانتظار الاستيقاظ", "Asleep / Waiting to wake"))
            obdRow(JL("آخر رد", "Last response"), vehicle.obdLastReply.isEmpty ? "—" : vehicle.obdLastReply)
            obdRow(JL("القطعة", "Adapter"), vehicle.obdAdapterName.isEmpty ? "KONNWEI" : vehicle.obdAdapterName)
            Text(JL("البورد يرسل طلبات OBD القياسية للقراءة فقط عبر BLE؛ أوامر التحكم غير مستخدمة، ومسح الأخطاء لا يتم إلا بتأكيدك أو بمفتاح المسح من تنطفي السيارة.", "The board sends standard read-only OBD requests over BLE. Control commands are not used. Codes are cleared only when you confirm it, or by the engine-off switch."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var failureText: String? {
        switch vehicle.obdDtcResult {
        case "no_reply": return JL("كمبيوتر السيارة ما رد. شغّل السويج (أو المحرك) وعيد الفحص.", "The car computer did not reply. Turn the ignition on and scan again.")
        case "timeout": return JL("انتهى الوقت بدون رد. عيد الفحص.", "Timed out. Scan again.")
        case "link_lost": return JL("انقطعت قطعة OBD أثناء الفحص.", "The OBD adapter disconnected during the scan.")
        default: return nil
        }
    }

    /// The date a code was first seen, from "P0365=epoch,…".
    private func seenAt(_ code: String, in list: String) -> String? {
        for item in list.split(separator: ",") {
            let pair = item.split(separator: "=")
            guard pair.count == 2, pair[0] == code else { continue }
            let text = clearedTime(String(pair[1]))
            return text.isEmpty ? nil : text
        }
        return nil
    }

    private func clearedTime(_ epoch: String) -> String {
        guard let seconds = TimeInterval(epoch), seconds > 0 else { return "" }
        return Date(timeIntervalSince1970: seconds).formatted(date: .abbreviated, time: .shortened)
    }

    private func ageText(_ seconds: Int) -> String {
        if seconds < 60 { return JL("قبل لحظات", "just now") }
        if seconds < 3600 { return JL("قبل \(seconds / 60) دقيقة", "\(seconds / 60) min ago") }
        if seconds < 86400 { return JL("قبل \(seconds / 3600) ساعة", "\(seconds / 3600) h ago") }
        return JL("قبل \(seconds / 86400) يوم", "\(seconds / 86400) days ago")
    }

    private func scanTroubleCodes() {
        guard let deviceID else { return }
        let command = VehicleCommand(action: .obdScanDTC)
        statusMessage = mqtt.sendESPCommand(command, to: deviceID) ? JL("بدأ فحص أخطاء OBD.", "OBD trouble code scan started.") : JL("تعذر إرسال طلب فحص الأخطاء", "Could not send code scan request")
    }

    private func setAutoClear(_ on: Bool) {
        guard let deviceID else { return }
        let command = VehicleCommand(action: .obdDtcAuto, dtcAutoClear: on)
        if !mqtt.sendESPCommand(command, to: deviceID) { statusMessage = JL("تعذر الإرسال", "Could not send") }
    }

    private func clearTroubleCodes() {
        guard let deviceID, clearConfirmation, !vehicle.simulatedEngineRunning else { return }
        Task {
            guard await faceID.authenticate(reason: JL("تأكيد مسح أخطاء OBD لسيارة Sayarti IQ", "Confirm clearing Sayarti IQ OBD trouble codes")) else {
                statusMessage = faceID.lastError ?? JL("لم يتم تأكيد Face ID", "Face ID was not confirmed")
                return
            }
            let command = VehicleCommand(action: .obdClearDTC, obdClearConfirmed: true)
            statusMessage = mqtt.sendESPCommand(command, to: deviceID) ? JL("أُرسل طلب المسح؛ سيتم فحص الأكواد من جديد.", "Clear request sent. Codes will be scanned again.") : JL("تعذر إرسال أمر المسح", "Could not send clear command")
        }
    }


    private func ignitionStateArabic(_ raw: String) -> String {
        switch raw {
        case "ENGINE_RUNNING": return JL("المحرك شغال", "Engine running")
        case "IGN_ON": return JL("IGN/ACC صاحي — المحرك طافي", "IGN/ACC awake — Engine off")
        case "OFF_OR_SLEEP": return JL("طافي / CAN نايم", "Off / CAN asleep")
        default: return JL("غير معروف", "Unknown")
        }
    }

    private func obdStatusArabic(_ raw: String) -> String {
        switch raw {
        case "waiting_for_saved_adapter", "waiting": return JL("بانتظار القطعة الأساسية", "Waiting for primary adapter")
        case "connecting_saved_adapter", "connecting": return JL("جاري الاتصال بـ KONNWEI", "Connecting to KONNWEI")
        case "initializing_elm327": return JL("تهيئة ELM327", "Initializing ELM327")
        case "connecting_ecu": return JL("الاتصال بكمبيوتر السيارة", "Connecting to vehicle ECU")
        case "reading_vin": return JL("قراءة رقم الشاصي VIN", "Reading VIN")
        case "scanning_supported_pids": return JL("فحص PIDs المدعومة", "Scanning supported PIDs")
        case "reading_standard_pids": return JL("قراءة بيانات السيارة", "Reading vehicle data")
        case "reading_dtc_stored": return JL("فحص الأخطاء المخزنة", "Scanning stored codes")
        case "reading_dtc_pending": return JL("فحص الأخطاء المعلقة", "Scanning pending codes")
        case "reading_dtc_permanent": return JL("فحص الأخطاء الدائمة", "Scanning permanent codes")
        case "dtc_scan_complete": return JL("اكتمل فحص الأخطاء", "Code scan complete")
        case "clearing_dtc": return JL("جاري مسح الأخطاء", "Clearing codes")
        case "adapter_searching": return JL("بحث يدوي عن قطع BLE", "Manual BLE adapter search")
        case "adapter_search_complete": return JL("اكتمل البحث اليدوي", "Manual search complete")
        case "adapter_not_found": return JL("لم يتم العثور على القطعة", "Adapter not found")
        case "obd_waiting_reply": return JL("بانتظار رد OBD", "Waiting for OBD response")
        case "waiting_for_can": return JL("KONNWEI متصلة — بانتظار CAN", "KONNWEI connected — Waiting for CAN")
        case "probing_can": return JL("فحص استيقاظ CAN", "Checking CAN wake-up")
        case "can_awake_reading_vin": return JL("CAN اشتغل — قراءة VIN", "CAN awake — Reading VIN")
        case "obd_live": return JL("متصل — قراءة مباشرة", "Connected — Live readings")
        case "dtc_scan_requested": return JL("بدء فحص الأخطاء", "Starting code scan")
        case "obd_adapter_no_response_reconnecting", "obd_no_response_reconnecting": return JL("انقطع رد القطعة — إعادة اتصال", "Adapter stopped responding — Reconnecting")
        case "ecu_handshake_invalid": return JL("رد ECU غير صالح", "Invalid ECU response")
        case "vin_invalid_no_advance": return JL("VIN غير صالح — توقف الفحص", "Invalid VIN — Scan stopped")
        case "default_adapter_restored": return JL("KONNWEI هي القطعة الأساسية", "KONNWEI is the primary adapter")
        default: return raw.replacingOccurrences(of: "_", with: " ")
        }
    }

    private func obdRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).font(.subheadline).monospacedDigit().multilineTextAlignment(.trailing)
        }
    }
}

struct VehicleMapView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var mqtt: MQTTService
    let vehicle: VehicleState
    let vehicleName: String
    let deviceID: String?
    @State private var region: MKCoordinateRegion
    @State private var locationName = JL("بانتظار GPS", "Waiting for GPS")
    @State private var expandedMap = false
    // 2.4.119: phone location + walking route on the streets to the car.
    @StateObject private var phone = PhoneLocationProvider()
    @State private var position: MapCameraPosition = .automatic
    @State private var route: MKRoute?
    @State private var routeFrom: CLLocation?
    @State private var routeTo: CLLocation?
    // 2.4.122: trip history (trail, stops, trips list) and follow-the-car.
    @ObservedObject private var tripStore = TripStore.shared
    @State private var selectedTrip: Trip?
    @State private var showTrips = false
    @State private var follow = true
    // 2.4.225: the zoom the driver chose is kept, and the map turns with the car.
    @State private var zoomDistance: Double = 900
    @State private var travelHeading: Double = 0
    @State private var mapHeading: Double = 0
    @Namespace private var mapScope
    @AppStorage(GoogleLiveMap.keyName) private var googleKey = ""
    // 2.4.278: one map for both phones, with search and routes; the traffic
    // button goes back to Apple's (or Google's) map.
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage("journey.map.traffic") private var trafficMap = false
    @State private var showSearch = false
    @State private var destination: MapPlace?
    @State private var navRoute: NavRoute?
    @State private var walkRoute: NavRoute?
    @State private var routedAt = Date.distantPast
    @State private var carRequest = 0
    @State private var phoneRequest = 0

    init(vehicle: VehicleState, vehicleName: String, deviceID: String?) {
        self.vehicle = vehicle
        self.vehicleName = vehicleName
        self.deviceID = deviceID
        let coordinate = CLLocationCoordinate2D(
            latitude: vehicle.gpsValid ? vehicle.latitude : 30.5154,
            longitude: vehicle.gpsValid ? vehicle.longitude : 47.8213
        )
        _region = State(initialValue: MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)
        ))
    }

    private var points: [VehicleMapPoint] {
        guard vehicle.gpsValid else { return [] }
        return [VehicleMapPoint(
            coordinate: CLLocationCoordinate2D(latitude: vehicle.latitude, longitude: vehicle.longitude)
        )]
    }

    var body: some View {
        GeometryReader { geometry in
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    mapCommandButton(JL("فتح", "Unlock"), icon: "lock.open.fill", tint: JourneyTheme.icon(.green)) { send(.unlock) }
                    mapCommandButton(JL("قفل", "Lock"), icon: "lock.fill", tint: JourneyTheme.icon(.blue)) { send(.lock) }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

                ZStack(alignment: .topLeading) {
                    liveMap(showName: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .simultaneousGesture(TapGesture().onEnded { expandedMap = true })

                    VStack(alignment: .leading, spacing: 8) {
                        Label(
                            vehicle.gpsValid ? JL("الموقع الحي", "Live location") : JL("بانتظار GPS", "Waiting for GPS"),
                            systemImage: vehicle.gpsValid ? "location.fill" : "location.slash.fill"
                        )
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(.black.opacity(0.78), in: Capsule())

                        if let walkText {
                            Label(walkText, systemImage: "figure.walk")
                                .font(.caption.bold().monospacedDigit())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.black.opacity(0.78), in: Capsule())
                        }

                        if vehicle.speedValid {
                            Text("\(vehicle.speedKph) كم/س")
                                .font(.caption.bold().monospacedDigit())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.black.opacity(0.78), in: Capsule())
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(12)
                }
                .frame(height: max(geometry.size.height - 76, 250))
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(alignment: .topTrailing) { mapColumn(row: true).padding(.trailing, 12).padding(.top, 14) }
                .padding(.horizontal, 8)
                .padding(.bottom, 4)
                .overlay(alignment: .bottomLeading) {
                    HStack(spacing: 8) {
                        Button { showTrips = true } label: {
                            Label(JL("الرحلات", "Trips"), systemImage: "point.topleft.down.to.point.bottomright.curvepath.fill")
                                .font(.caption.bold())
                                .padding(11)
                                .background(.black.opacity(0.78), in: Capsule())
                        }
                        if selectedTrip != nil {
                            Button { selectedTrip = nil } label: {
                                Label(JL("الموقع الحي", "Live"), systemImage: "dot.radiowaves.left.and.right")
                                    .font(.caption.bold())
                                    .padding(11)
                                    .background(.green.opacity(0.85), in: Capsule())
                            }
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(18)
                }
                .overlay(alignment: .bottomTrailing) {
                    Button { expandedMap = true } label: {
                        Label(JL("تكبير الخريطة", "Expand map"), systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.caption.bold())
                            .padding(11)
                            .background(.black.opacity(0.78), in: Capsule())
                    }
                    .foregroundStyle(.white)
                    .padding(18)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Color.black)
        .fullScreenCover(isPresented: $expandedMap) {
            NavigationStack {
                liveMap(showName: false)
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .topTrailing) { mapColumn(row: false).padding(.trailing, 12).padding(.top, 8) }
                .sheet(isPresented: $showSearch) { searchSheet }
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(JL("إغلاق", "Close")) { expandedMap = false }
                    }
                }
            }
        }
        .task(id: "\(vehicle.latitude),\(vehicle.longitude),\(vehicle.gpsValid)") {
            await resolveLocationName()
        }
        // 2.4.115: follow the car. The region was set once when the map
        // opened, so the marker moved but the map stayed where it was.
        .onChange(of: "\(vehicle.latitude),\(vehicle.longitude),\(vehicle.gpsValid)") { _ in
            followCar()
            Task { await refreshRoute() }
        }
        .onChange(of: selectedTrip) { trip in
            if trip != nil { follow = false; withAnimation { position = .automatic } } else { follow = true; followCar() }
        }
        .sheet(isPresented: $showTrips) {
            TripsSheet(deviceID: deviceKey, selected: $selectedTrip)
                .environmentObject(mqtt)
        }
        .sheet(isPresented: $showSearch) { searchSheet }
        .onChange(of: phone.location) { _ in
            Task { await refreshRoute(); await keepOnRoute() }
        }
        .onAppear { phone.start(); openMap() }
        .onDisappear { phone.stop() }
    }


    private struct OtherCar: Identifiable {
        let id: String
        let name: String
        let coordinate: CLLocationCoordinate2D
    }

    /// 2.4.257: the rest of the saved cars, where each one is or was last seen.
    private var otherCars: [OtherCar] {
        _ = tripStore.revision
        return CarProfiles.all.compactMap { car in
            guard !car.deviceID.isEmpty, car.deviceID != deviceKey else { return nil }
            let s = mqtt.state(for: car.deviceID)
            guard OwnerEntry.mapsAllowed(s.ownerList) else { return nil }
            let here: CLLocationCoordinate2D
            if s.gpsValid && s.latitude != 0 {
                here = CLLocationCoordinate2D(latitude: s.latitude, longitude: s.longitude)
            } else if let last = tripStore.allPoints(car.deviceID).last {
                here = last.coordinate
            } else {
                return nil
            }
            return OtherCar(id: car.deviceID, name: CarProfiles.name(car.deviceID), coordinate: here)
        }
    }

    /// With more than one car the map opens wide enough to show them all.
    private func openMap() {
        if otherCars.isEmpty {
            followCar()
        } else {
            follow = false
            position = .automatic
        }
    }

    /// 2.4.270: goes to the car and follows it.
    private func showCar() {
        selectedTrip = nil
        follow = true
        carRequest += 1
        followCar()
    }

    private var searchSheet: some View {
        PlaceSearchView(near: carCoordinate ?? phone.location?.coordinate) { place in
            destination = place
            navRoute = nil
            follow = false
            Task { await makeRoute() }
        }
    }

    /// Where the driver is now: the phone, or the car without a phone fix.
    private var here: CLLocationCoordinate2D? { phone.location?.coordinate ?? carCoordinate }

    @MainActor
    private func makeRoute() async {
        guard let destination, let from = here else { return }
        routedAt = Date()
        trafficMap = false
        let found = await PlaceService.route(from: from, to: destination.coordinate)
        if self.destination == destination, let found { navRoute = found }
    }

    /// A new road route after leaving the old one, at most every 30 seconds.
    @MainActor
    private func keepOnRoute() async {
        guard destination != nil, let from = here, Date().timeIntervalSince(routedAt) > 30 else { return }
        if let navRoute, navRoute.nearest(from).meters < 70 { return }
        await makeRoute()
    }

    @ViewBuilder
    private var navigationCard: some View {
        if let destination {
            let left = here.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude)
                .distance(from: CLLocation(latitude: destination.lat, longitude: destination.lon)) }
            VStack(alignment: .leading, spacing: 6) {
                if let left, left < 40 {
                    Text(JL("وصلت", "You have arrived")).font(.headline)
                } else if let navRoute {
                    if let here, let turn = navRoute.next(here) {
                        Label("\(PlaceService.distanceText(turn.meters)) • \(turn.text)", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                            .font(.subheadline.bold())
                    }
                    Text(PlaceService.summary(navRoute)).font(.caption.monospacedDigit())
                } else {
                    Text(JL("دا يحسب الطريق…", "Working out the route…")).font(.caption)
                }
                HStack(spacing: 10) {
                    Text(destination.name).font(.caption).lineLimit(1)
                    Spacer()
                    Button(JL("بالصوت", "Voice")) { openOutside(destination) }
                    Button(JL("إلغاء", "Cancel"), role: .destructive) { self.destination = nil; navRoute = nil; showCar() }
                }
                .font(.caption.bold())
            }
            .padding(12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 10)
            .padding(.bottom, 62)
        }
    }

    /// Spoken guidance is left to the phone's map apps.
    private func openOutside(_ place: MapPlace) {
        let google = URL(string: "comgooglemaps://?daddr=\(place.lat),\(place.lon)&directionsmode=driving")!
        if UIApplication.shared.canOpenURL(google) {
            UIApplication.shared.open(google)
        } else if let apple = URL(string: "http://maps.apple.com/?daddr=\(place.lat),\(place.lon)&dirflg=d") {
            UIApplication.shared.open(apple)
        }
    }

    /// 2.4.274: the buttons and the speed limit share one edge and one size.
    /// Side by side on the small map, stacked on the full screen one.
    private func mapColumn(row: Bool) -> some View {
        let layout = row ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
        return VStack(alignment: .trailing, spacing: 10) {
            layout {
                roundButton(follow ? "car.fill" : "car", follow ? .green : .white,
                            JL("موقع السيارة", "Car location"), showCar)
                roundButton("location.fill", .white, JL("موقعي", "My location"), showPhone)
                roundButton("magnifyingglass", .white, JL("بحث عن مكان", "Search for a place")) { showSearch = true }
                roundButton("car.2.fill", trafficMap ? .orange : .white, JL("خريطة الزحمة", "Traffic map")) {
                    trafficMap.toggle()
                    if follow { followCar() }
                }
            }
            if vehicle.roadLimit > 0 {
                Text("\(vehicle.roadLimit)")
                    .font(.headline.bold())
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background(.white, in: Circle())
                    .overlay(Circle().strokeBorder(.red, lineWidth: 5))
            }
        }
    }

    private func roundButton(_ icon: String, _ tint: Color, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .background(.ultraThinMaterial, in: Circle())
        }
        .accessibilityLabel(label)
    }

    /// Looks at the phone, and leaves it there until the car button is pressed.
    private func showPhone() {
        follow = false
        phoneRequest += 1
        withAnimation {
            if let me = phone.location {
                position = .camera(MapCamera(centerCoordinate: me.coordinate, distance: min(max(zoomDistance, 300), 5000)))
            } else {
                position = .userLocation(fallback: .automatic)
            }
        }
    }

    private var carCoordinate: CLLocationCoordinate2D? {
        guard vehicle.gpsValid else { return nil }
        return CLLocationCoordinate2D(latitude: vehicle.latitude, longitude: vehicle.longitude)
    }

    @ViewBuilder
    private func liveMap(showName: Bool) -> some View {
        Group {
            if !trafficMap {
                vectorMap(showName: showName)
            } else if mapsKey.isEmpty {
                appleMap(showName: showName)
            } else {
                GoogleLiveMap(apiKey: mapsKey, car: carCoordinate, course: vehicle.gpsCourse,
                              moving: vehicle.gpsSpeed >= 5,
                              tint: vehicle.online && vehicle.rpmValid
                                  ? (vehicle.simulatedEngineRunning ? .systemGreen : .systemYellow) : .systemGray,
                              trips: shownTrips.map { $0.points.map(\.coordinate) },
                              stops: shownStops.map(\.coordinate),
                              selected: selectedTrip != nil, follow: follow,
                              others: otherCars.map { ($0.name, $0.coordinate) })
            }
        }
        .overlay(alignment: .bottom) {
            if let selectedTrip {
                TripStatsBar(deviceID: deviceKey, trips: [selectedTrip])
                    .padding(8)
            } else {
                navigationCard
            }
        }
    }

    private func vectorMap(showName: Bool) -> some View {
        VectorLiveMap(car: carCoordinate, carName: vehicleName, course: vehicle.gpsCourse,
                      moving: vehicle.gpsSpeed >= 5,
                      tint: vehicle.online && vehicle.rpmValid
                          ? (vehicle.simulatedEngineRunning ? .systemGreen : .systemYellow) : .systemGray,
                      trips: shownTrips.map { $0.points.map(\.coordinate) },
                      stops: shownStops.map(\.coordinate),
                      selected: selectedTrip != nil, follow: follow,
                      others: otherCars.map { ($0.name, $0.coordinate) },
                      route: destination != nil ? (navRoute?.points ?? []) : (walkRoute?.points ?? []),
                      destination: destination, carRequest: carRequest, phoneRequest: phoneRequest,
                      dark: colorScheme == .dark, compassTop: showName ? 124 : 172,
                      onUserMove: { follow = false })
    }

    /// The walk from the phone to the car, from whichever map is showing.
    private var walkText: String? {
        if trafficMap { return route.map { routeText($0) } }
        return walkRoute.map { PlaceService.summary($0) }
    }

    private var mapsKey: String { GoogleLiveMap.builtInKey.isEmpty ? googleKey : GoogleLiveMap.builtInKey }

    @ViewBuilder
    private func appleMap(showName: Bool) -> some View {
        Map(position: $position, scope: mapScope) {
            UserAnnotation()
            // 2.4.126: draw only real trips, not the GPS wandering while parked.
            ForEach(shownTrips) { trip in
                MapPolyline(coordinates: trip.points.map(\.coordinate))
                    .stroke(selectedTrip == nil ? Color.orange : Color.purple,
                            style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            }
            if let first = selectedTrip?.points.first {
                Annotation("", coordinate: first.coordinate, anchor: .center) {
                    Circle().fill(.green).frame(width: 14, height: 14).overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
            ForEach(shownStops) { stop in
                Annotation(stopLabel(stop), coordinate: stop.coordinate, anchor: .bottom) {
                    Image(systemName: "parkingsign.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.white, JourneyTheme.icon(.blue))
                }
            }
            if let route {
                MapPolyline(route.polyline)
                    .stroke(JourneyTheme.highlight, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
            }
            ForEach(otherCars) { other in
                Annotation(other.name, coordinate: other.coordinate, anchor: .center) {
                    Image(systemName: "car.fill")
                        .font(.title3)
                        .foregroundStyle(.white)
                        .padding(9)
                        .background(JourneyTheme.icon(.blue), in: Circle())
                        .overlay(Circle().stroke(.white, lineWidth: 2))
                }
            }
            if let car = carCoordinate {
                Annotation(showName || !otherCars.isEmpty ? vehicleName : "", coordinate: car, anchor: .center) {
                    Image(systemName: vehicle.gpsSpeed >= 5 ? "location.north.fill" : "car.fill")
                    // Annotations stay upright on screen, so subtract the map's own turn.
                    .rotationEffect(.degrees(vehicle.gpsSpeed >= 5 ? vehicle.gpsCourse - mapHeading : 0))
                    .font(.title2)
                    .foregroundStyle(.white)
                    .padding(10)
                    .background(
                        vehicle.online && vehicle.rpmValid
                            ? (vehicle.simulatedEngineRunning ? Color.green : Color.yellow)
                            : Color.gray,
                        in: Circle()
                    )
                }
            }
        }
        .mapStyle(.standard(showsTraffic: true))
        .mapControls { }
        .overlay(alignment: .topTrailing) {
            MapCompass(scope: mapScope)
                .padding(.trailing, 12)
                .padding(.top, showName ? 124 : 172)
        }
        .mapScope(mapScope)
        // 2.4.269: a finger on the map stops the following, so the next position
        // from the car no longer undoes the driver's zoom or pan.
        .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in if follow { follow = false } })
        .simultaneousGesture(MagnifyGesture().onChanged { _ in if follow { follow = false } })
        .onMapCameraChange(frequency: .continuous) { _ in
            if follow && position.positionedByUser { follow = false }
        }
        .onMapCameraChange(frequency: .onEnd) { context in
            mapHeading = context.camera.heading
            // Only a pinch by the user changes the zoom that following keeps.
            if position.positionedByUser { zoomDistance = context.camera.distance }
        }
    }

    private var deviceKey: String { deviceID ?? "" }

    /// The selected trip, or today's trail when following the car live.
    private var shownPoints: [TrackPoint] {
        _ = tripStore.revision
        if let selectedTrip { return selectedTrip.points }
        guard !deviceKey.isEmpty else { return [] }
        return tripStore.points(deviceKey, on: Date())
    }

    private var shownTrips: [Trip] {
        _ = tripStore.revision
        if let selectedTrip { return [selectedTrip] }
        guard !deviceKey.isEmpty else { return [] }
        return tripStore.analyse(tripStore.points(deviceKey, on: Date())).trips
    }

    private var shownStops: [TripStop] {
        _ = tripStore.revision
        guard !deviceKey.isEmpty else { return [] }
        let day = selectedTrip?.start ?? Date()
        let all = tripStore.analyse(tripStore.points(deviceKey, on: day)).stops
        guard let selectedTrip else { return all }
        return all.filter { $0.end >= selectedTrip.start.addingTimeInterval(-60) && $0.start <= selectedTrip.end.addingTimeInterval(60) }
    }

    private func stopLabel(_ stop: TripStop) -> String {
        let f = DateFormatter(); f.dateFormat = "h:mm a"
        return "\(f.string(from: stop.start)) • \(TripsSheet.durationText(stop.duration))"
    }

    @MainActor
    private func followCar() {
        guard follow, selectedTrip == nil, let car = carCoordinate else { return }
        // Following always starts close to the car, even after looking from far away.
        zoomDistance = min(max(zoomDistance, 300), 5000)
        // Parked GPS has no real course, so the last driving direction stays.
        if vehicle.gpsSpeed >= 5 { travelHeading = vehicle.gpsCourse }
        withAnimation(.easeInOut(duration: 0.9)) {
            position = .camera(MapCamera(centerCoordinate: car, distance: zoomDistance, heading: travelHeading))
        }
    }

    /// Walking route on the streets from the phone to the car. Recomputed only
    /// when either end moved more than 25 m, so MapKit is not asked every second.
    @MainActor
    private func refreshRoute() async {
        guard let car = carCoordinate, let me = phone.location else {
            route = nil
            return
        }
        let to = CLLocation(latitude: car.latitude, longitude: car.longitude)
        if let routeFrom, let routeTo, route != nil || walkRoute != nil,
           me.distance(from: routeFrom) < 25, to.distance(from: routeTo) < 25 { return }
        routeFrom = me; routeTo = to
        if me.distance(from: to) < 15 { route = nil; walkRoute = nil; return }
        if !trafficMap {
            // Apple's route data stays on Apple's map.
            guard !PlaceService.key.isEmpty else { walkRoute = nil; return }
            walkRoute = await PlaceService.route(from: me.coordinate, to: car, walking: me.distance(from: to) <= 3000)
            route = nil
            routeFrom = walkRoute == nil ? nil : me
            return
        }
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: me.coordinate))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: car))
        request.transportType = me.distance(from: to) > 3000 ? .automobile : .walking
        let response = try? await MKDirections(request: request).calculate()
        route = response?.routes.first
    }

    private func routeText(_ route: MKRoute) -> String {
        let meters = route.distance
        let distance = meters >= 1000 ? String(format: JL("%.1f كم", "%.1f km"), meters / 1000) : String(format: JL("%.0f م", "%.0f m"), meters)
        let minutes = max(1, Int((route.expectedTravelTime / 60).rounded()))
        return "\(distance) • \(minutes) \(JL("دقيقة", "min"))"
    }

    @MainActor
    private func resolveLocationName() async {
        guard vehicle.gpsValid else {
            locationName = JL("بانتظار GPS", "Waiting for GPS")
            return
        }
        let location = CLLocation(latitude: vehicle.latitude, longitude: vehicle.longitude)
        let placemarks = try? await CLGeocoder().reverseGeocodeLocation(location)
        guard let mark = placemarks?.first else {
            locationName = JL("موقع السيارة الحالي", "Current vehicle location")
            return
        }
        let parts = [mark.name, mark.subLocality, mark.locality].compactMap { $0 }.filter { !$0.isEmpty }
        locationName = parts.isEmpty ? JL("موقع السيارة الحالي", "Current vehicle location") : Array(NSOrderedSet(array: parts)).compactMap { $0 as? String }.joined(separator: JL("، ", ", "))
    }

    private func send(_ command: BenchAction) {
        guard let deviceID else { return }
        mqtt.send(command, to: deviceID)
    }

    private func mapCommandButton(_ title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 54)
                .foregroundStyle(tint)
                .background(tint.opacity(0.13), in: RoundedRectangle(cornerRadius: 17))
                .overlay(RoundedRectangle(cornerRadius: 17).stroke(tint.opacity(0.30)))
        }
        .buttonStyle(.plain)
        .disabled(deviceID == nil)
    }

    private func mapStatus(_ title: String, icon: String, active: Bool) -> some View {
        Label(title, systemImage: icon)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .foregroundStyle(active ? JourneyTheme.highlight : JourneyTheme.ink.opacity(0.64))
            .background(active ? JourneyTheme.highlight.opacity(0.13) : JourneyTheme.ink.opacity(0.055), in: Capsule())
    }
}

/// A live map preview replacing the old launcher and NFC management cards.
/// It uses the actual GPS coordinates as soon as the ESP publishes them, and
/// keeps a Basra Corniche preview while the receiver is waiting for a fix.
private struct VehicleMapEntryCard: View {
    let vehicle: VehicleState
    let openMap: () -> Void
    @State private var region: MKCoordinateRegion
    @State private var locationName = JL("بانتظار GPS", "Waiting for GPS")

    init(vehicle: VehicleState, openMap: @escaping () -> Void) {
        self.vehicle = vehicle
        self.openMap = openMap
        let coordinate = CLLocationCoordinate2D(
            latitude: vehicle.gpsValid ? vehicle.latitude : 30.5154,
            longitude: vehicle.gpsValid ? vehicle.longitude : 47.8213
        )
        _region = State(initialValue: MKCoordinateRegion(
            center: coordinate,
            span: MKCoordinateSpan(latitudeDelta: 0.008, longitudeDelta: 0.008)
        ))
    }

    private var points: [VehicleMapPoint] {
        guard vehicle.gpsValid else { return [] }
        return [VehicleMapPoint(
            coordinate: CLLocationCoordinate2D(latitude: vehicle.latitude, longitude: vehicle.longitude)
        )]
    }

    var body: some View {
        Button(action: openMap) {
            ZStack(alignment: .bottomLeading) {
                Map(coordinateRegion: $region, interactionModes: [], annotationItems: points) { point in
                    MapAnnotation(coordinate: point.coordinate) {
                        Image(systemName: "car.fill")
                            .font(.caption.bold())
                            .foregroundStyle(.white)
                            .padding(7)
                            .background(JourneyTheme.highlight, in: Circle())
                            .shadow(color: .black.opacity(0.35), radius: 4)
                    }
                }
                .allowsHitTesting(false)
                .saturation(0.82)

                LinearGradient(
                    colors: [.black.opacity(0.05), .black.opacity(0.76)],
                    startPoint: .top,
                    endPoint: .bottom
                )

                HStack(spacing: 11) {
                    Image(systemName: vehicle.gpsValid ? "location.fill" : "map.fill")
                        .font(.title3.bold())
                        .foregroundStyle(JourneyTheme.accent)
                        .frame(width: 42, height: 42)
                        .background(.black.opacity(0.48), in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(JL("الخريطة والتعقّب", "Map and tracking"))
                            .font(.headline)
                            .foregroundStyle(.white)
                        Text(vehicle.gpsValid ? locationName : JL("بانتظار موقع السيارة من GPS", "Waiting for vehicle GPS location"))
                            .font(.caption)
                            .foregroundStyle(JourneyTheme.ink.opacity(0.76))
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.left")
                        .font(.caption.bold())
                        .foregroundStyle(JourneyTheme.ink.opacity(0.72))
                }
                .padding(14)
            }
            .frame(height: 126)
            .clipShape(RoundedRectangle(cornerRadius: 21))
            .overlay(RoundedRectangle(cornerRadius: 21).stroke(JourneyTheme.highlight.opacity(0.38), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(JL("الخريطة والتعقّب", "Map and tracking"))
        .task(id: "\(vehicle.latitude),\(vehicle.longitude),\(vehicle.gpsValid)") {
            await resolveLocationName()
        }
        // 2.4.115: follow the car. The region was set once when the map
        // opened, so the marker moved but the map stayed where it was.
        .onChange(of: "\(vehicle.latitude),\(vehicle.longitude),\(vehicle.gpsValid)") { _ in
            guard vehicle.gpsValid else { return }
            withAnimation(.easeInOut(duration: 0.8)) {
                region.center = CLLocationCoordinate2D(latitude: vehicle.latitude, longitude: vehicle.longitude)
            }
        }
    }

    @MainActor
    private func resolveLocationName() async {
        guard vehicle.gpsValid else {
            locationName = JL("بانتظار GPS", "Waiting for GPS")
            return
        }
        let location = CLLocation(latitude: vehicle.latitude, longitude: vehicle.longitude)
        let placemarks = try? await CLGeocoder().reverseGeocodeLocation(location)
        guard let mark = placemarks?.first else {
            locationName = JL("موقع السيارة الحالي", "Current vehicle location")
            return
        }
        let parts = [mark.name, mark.subLocality, mark.locality].compactMap { $0 }.filter { !$0.isEmpty }
        locationName = parts.isEmpty ? JL("موقع السيارة الحالي", "Current vehicle location") : Array(NSOrderedSet(array: parts)).compactMap { $0 as? String }.joined(separator: JL("، ", ", "))
    }
}

private struct VehicleMapPoint: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
}

private struct KeylessEntrySettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var mqtt: MQTTService
    let deviceID: String

    @AppStorage("journey.keyless.enabled") private var enabled = true
    @AppStorage("journey.keyless.unlockDistance") private var unlockDistance = 1.5
    @AppStorage("journey.keyless.lockDistance") private var lockDistance = 4.0
    @AppStorage("journey.keyless.unlockHold") private var unlockHold = 4.0
    @AppStorage("journey.keyless.lockDelay") private var lockDelay = 3.0
    @AppStorage("journey.keyless.keepRemotePowered") private var keepRemotePowered = true
    // 2.4.89: calibration measured from the ESP's own reading (0 = not set).
    @AppStorage("journey.keyless.calNearRssi") private var calNearRssi = 0
    @AppStorage("journey.keyless.calFarRssi") private var calFarRssi = 0
    @State private var calibrating: CalibrationTarget?
    @State private var calibrationSamples: [Int] = []
    @State private var calibrationNote = ""

    private enum CalibrationTarget { case unlock, lock }

    private var liveEspRssi: Int? { mqtt.vehicles[deviceID]?.espSeenRssi }

    private var effectiveLockDistance: Double {
        max(lockDistance, unlockDistance + 1.0)
    }

    var body: some View {
        NavigationStack {
            Form { Group {
                Section {
                    Toggle(JL("تفعيل الدخول الذكي", "Enable smart entry"), isOn: $enabled)
                        .tint(JourneyTheme.accent)
                    Text(JL("عند الاتصال الآمن بالبورد: يفتح عند الاقتراب ويقفل بعد الابتعاد.", "With a secure board connection, unlock on approach and lock after departure."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Label(JL("مفتاح الآيفون", "iPhone key"), systemImage: "iphone.radiowaves.left.and.right")
                }

                Section(JL("مسافات تقريبية", "Approximate distances")) {
                    settingSlider(title: JL("مسافة الفتح", "Unlock distance"), value: $unlockDistance, range: 0.5...3.0, step: 0.5, tint: JourneyTheme.icon(.green))
                    settingSlider(title: JL("مسافة القفل", "Lock distance"), value: $lockDistance, range: 2.0...8.0, step: 0.5, tint: JourneyTheme.icon(.orange))
                    Text(JL("القفل مضبوط على \(String(format: "%.1f", effectiveLockDistance)) م أو أكثر حتى لا يفتح ويقفل بسرعة.", "Lock distance is set to \(String(format: "%.1f", effectiveLockDistance)) m or more to prevent rapid locking and unlocking."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                calibrationSection

                Section(JL("ثبات الإشارة", "Signal stability")) {
                    settingSlider(title: JL("تثبيت القرب قبل الفتح", "Confirm proximity before unlock"), value: $unlockHold, range: 2.0...8.0, step: 1.0, suffix: JL(" ث", " s"), tint: JourneyTheme.highlight)
                    settingSlider(title: JL("تأخير القفل بعد الابتعاد", "Lock delay after departure"), value: $lockDelay, range: 0.0...30.0, step: 1.0, suffix: JL(" ث", " s"), tint: JourneyTheme.icon(.orange))
                }

                Section(JL("ريموت السيارة الاحتياطي", "Spare vehicle remote")) {
                    Toggle(JL("يبقى الريموت مفعّل أثناء وجود الآيفون", "Keep remote powered while iPhone is nearby"), isOn: $keepRemotePowered)
                        .tint(JourneyTheme.accent)
                    Text(JL("عند الاقتراب: البورد يشغّل 3.3V للريموت، ينتظر ثانية، ثم ينفذ الفتح. عند الابتعاد: يقفل أولاً، ينتظر ثانيتين، ثم يفصل تغذية الريموت.", "On approach, the board supplies 3.3V to the remote, waits one second, then unlocks. On departure, it locks first, waits two seconds, then cuts remote power."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Label(JL("يبقى مفتاح السيارة موجوداً أثناء وقوفك داخلها، فلا ينفصل الريموت مباشرة بعد الفتح.", "The vehicle key remains available while you are inside. Remote power is not cut immediately after unlocking."), systemImage: "key.fill")
                        .font(.footnote)
                        .foregroundStyle(JourneyTheme.accent)
                }

                Section {
                    Label(JL("المسافة تقديرية لأن BLE تقيس قوة الإشارة، وتتأثر بالجدران ومكان الهاتف. فعّلها بعد اختبارها حول السيارة.", "Distance is approximate because BLE measures signal strength and is affected by walls and phone placement. Enable after testing around the vehicle."), systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
            }
.listRowBackground(JourneyRowBackground())
}
            .journeyThemedList()
            .navigationTitle(JL("الدخول الذكي", "Smart entry"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(JL("إلغاء", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(JL("حفظ وإرسال", "Save and send")) { save() }
                }
            }
            .onChange(of: unlockDistance) { value in
                if lockDistance < value + 1.0 { lockDistance = value + 1.0 }
            }
        }
    }

    @ViewBuilder
    private var calibrationSection: some View {
        Section {
            HStack {
                Text(JL("قراءة البورد الآن", "Board reading now"))
                Spacer()
                Text(liveEspRssi.map { "\($0) dBm" } ?? "—")
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(liveEspRssi == nil ? .secondary : JourneyTheme.accent)
            }
            calibrationRow(title: JL("مسافة الفتح", "Unlock point"), value: calNearRssi, target: .unlock, tint: JourneyTheme.icon(.green))
            calibrationRow(title: JL("مسافة القفل", "Lock point"), value: calFarRssi, target: .lock, tint: JourneyTheme.icon(.orange))
            if !calibrationNote.isEmpty {
                Text(calibrationNote).font(.footnote).foregroundStyle(.orange)
            }
            if calNearRssi != 0 || calFarRssi != 0 {
                Button(JL("مسح المعايرة", "Clear calibration"), role: .destructive) {
                    calNearRssi = 0; calFarRssi = 0; calibrationNote = ""
                }
            }
        } header: {
            Label(JL("معايرة حسب لوحتك", "Calibrate to your board"), systemImage: "scope")
        } footer: {
            Text(JL("قف على المسافة اللي تريد تفتح بيها ودوس «سجّل»، وبعدين على مسافة القفل. يقيس 12 ثانية من قراءة البورد الحقيقية. بعدها دوس «حفظ وإرسال».", "Stand where you want it to unlock and tap Record, then at the lock distance. It averages 12 s of the board's real reading. Then tap Save and send."))
        }
    }

    private func calibrationRow(title: String, value: Int, target: CalibrationTarget, tint: Color) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(value == 0 ? JL("غير معاير", "Not calibrated") : "\(value) dBm")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(value == 0 ? .secondary : tint)
            }
            Spacer()
            if calibrating == target {
                ProgressView()
                Text("\(calibrationSamples.count)/12").font(.caption.monospacedDigit())
            } else {
                Button(JL("سجّل", "Record")) { startCalibration(target) }
                    .buttonStyle(.bordered)
                    .tint(tint)
                    .disabled(calibrating != nil || liveEspRssi == nil)
            }
        }
    }

    private func startCalibration(_ target: CalibrationTarget) {
        calibrating = target
        calibrationSamples = []
        calibrationNote = ""
        Task { @MainActor in
            for _ in 0..<12 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if let rssi = liveEspRssi { calibrationSamples.append(rssi) }
            }
            defer { calibrating = nil }
            guard calibrationSamples.count >= 3 else {
                calibrationNote = JL("ما وصلت قراءات كافية من البورد. تأكد إن البلوتوث متصل.", "Not enough board readings. Make sure Bluetooth is connected.")
                return
            }
            let avg = Int((Double(calibrationSamples.reduce(0, +)) / Double(calibrationSamples.count)).rounded())
            switch target {
            case .unlock: calNearRssi = min(-40, max(-95, avg))
            case .lock: calFarRssi = min(-44, max(-100, avg))
            }
            if calNearRssi != 0, calFarRssi != 0, calFarRssi > calNearRssi - 4 {
                calFarRssi = max(-100, calNearRssi - 6)
                calibrationNote = JL("مسافة القفل قريبة من مسافة الفتح؛ صارت \(calFarRssi) حتى ما يفتح ويقفل بسرعة.", "Lock point was too close to the unlock point; set to \(calFarRssi).")
            }
        }
    }

    private func settingSlider(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        suffix: String = JL(" م", " m"),
        tint: Color
    ) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title)
                Spacer()
                Text(JL("\(String(format: suffix == " م" ? "%.1f" : "%.0f", value.wrappedValue))\(suffix)", "\(String(format: suffix == " م" ? "%.1f" : "%.0f", value.wrappedValue))\(suffix)"))
                    .font(.subheadline.bold().monospacedDigit())
                    .foregroundStyle(tint)
            }
            Slider(value: value, in: range, step: step)
                .tint(tint)
        }
        .padding(.vertical, 3)
    }

    private func save() {
        lockDistance = effectiveLockDistance
        let config = KeylessEntryConfig(
            enabled: enabled,
            unlockDistanceMeters: unlockDistance,
            lockDistanceMeters: effectiveLockDistance,
            unlockHoldSeconds: Int(unlockHold),
            lockDelaySeconds: Int(lockDelay),
            keepRemotePoweredWhilePresent: keepRemotePowered,
            remoteWakeDelaySeconds: 1,
            remotePowerOffDelaySeconds: 2,
            nearRssi: (calNearRssi != 0 && calFarRssi != 0) ? calNearRssi : nil,
            farRssi: (calNearRssi != 0 && calFarRssi != 0) ? calFarRssi : nil
        )
        _ = mqtt.sendKeylessConfig(config, to: deviceID)
        dismiss()
    }
}

/// Import-mode file picker: iOS puts a copy of the chosen file in the app.
private struct BackupFilePicker: UIViewControllerRepresentable {
    let picked: (URL) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(picked: picked) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json, .data], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let picked: (URL) -> Void
        init(picked: @escaping (URL) -> Void) { self.picked = picked }
        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            if let url = urls.first { picked(url) }
        }
    }
}

private struct MQTTSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var mqtt: MQTTService
    @EnvironmentObject private var devices: DeviceStore

    @State private var host = ""
    @State private var port = "8883"
    @State private var username = ""
    @State private var password = ""
    @State private var errorText: String?
    @State private var cellularEnabled = false
    @State private var cellularAPN = "internet"
    @State private var cellularUsername = ""
    @State private var cellularPassword = ""
    @State private var cellularSimPin = ""
    @State private var cellularMessage: String?
    @State private var espCloudUser = ""
    @State private var espCloudPassword = ""
    @State private var espCloudMessage: String?

    @AppStorage("journey.settings.appearance") private var appearance = "dark"
    @AppStorage(HomeTheme.key) private var homeThemeName = HomeTheme.classic.rawValue
    @AppStorage("journey.settings.textSize") private var textSize = "normal"
    @AppStorage("journey.settings.language") private var language = "ar"
    @AppStorage("journey.settings.languageMode") private var languageMode = "system"
    private var languageChoice: Binding<String> {
        Binding(get: { languageMode == "system" ? "system" : language },
                set: { value in
                    languageMode = value == "system" ? "system" : "manual"
                    language = value == "system" ? JourneyI18n.deviceLanguage() : value
                })
    }
    @AppStorage("journey.settings.speedUnit") private var speedUnit = "kmh"
    @AppStorage("journey.settings.temperatureUnit") private var temperatureUnit = "c"
    @AppStorage("journey.settings.notifyEngine") private var notifyEngine = true
    @AppStorage("journey.settings.notifyKeyless") private var notifyKeyless = true
    @AppStorage("journey.settings.backgroundAlive") private var backgroundAlive = true
    @AppStorage("journey.settings.notifyLocks") private var notifyLocks = true
    @AppStorage("journey.settings.notifyOBD") private var notifyOBD = false
    @AppStorage("journey.settings.notifyTheft") private var notifyTheft = true
    @AppStorage("journey.settings.notifyLeave") private var notifyLeave = true
    @AppStorage("journey.settings.monthlyReport") private var monthlyReport = true
    @State private var showingRestoreResult = false
    @State private var showingRestore = false
    @State private var backupMessage = ""
    @State private var exportURL: URL?
    @AppStorage("journey.settings.developerMode") private var developerMode = false
    @AppStorage("journey.demo.enabled") private var demoEnabled = false

    private func tr(_ ar: String, _ en: String) -> String { JL(ar, en) }

    // 2.4.252: the long form is split into groups.
    private enum Group_: String, CaseIterable, Identifiable {
        case look, car, alerts, board, backup
        var id: String { rawValue }
        var title: String {
            switch self {
            case .look: return JL("الشكل واللغة", "Look and language")
            case .car: return JL("السيارة والقراءات", "Vehicle and readings")
            case .alerts: return JL("التنبيهات", "Alerts")
            case .board: return JL("القطعة والاتصال", "Module and connection")
            case .backup: return JL("النسخ الاحتياطي", "Backup")
            }
        }
        var icon: String {
            switch self {
            case .look: return "paintpalette.fill"
            case .car: return "car.fill"
            case .alerts: return "bell.badge.fill"
            case .board: return "cpu"
            case .backup: return "externaldrive.badge.icloud"
            }
        }
        var words: String {
            switch self {
            case .look: return "ثيم مظهر خط لغة ترتيب الرئيسية خلفية ويدجت theme language font home wallpaper widget"
            case .car: return "سرعة حرارة وحدة فولت speed temperature unit"
            case .alerts: return "اشعارات إشعارات تنبيه محرك قفل سرقة تقرير notifications theft report"
            case .board: return "شريحة 4G انترنت إنترنت سيرفر مطور تحديث APN SIM PIN MQTT cellular server update developer"
            case .backup: return "نسخة احتياطية استرجاع backup restore"
            }
        }
    }
    @State private var group: Group_?
    @State private var search = ""

    private var groupRows: some View {
        Section {
            TextField(JL("دوّر بالإعدادات", "Search settings"), text: $search)
                .autocorrectionDisabled()
            ForEach(Group_.allCases.filter { search.isEmpty || ($0.title + " " + $0.words).localizedCaseInsensitiveContains(search) }) { g in
                Button { group = g; search = "" } label: {
                    HStack {
                        Label(g.title, systemImage: g.icon)
                        Spacer()
                        Image(systemName: "chevron.forward").font(.caption).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var selectedDeviceID: String? { devices.selectedDevice?.deviceID }
    private var vehicle: VehicleState {
        guard let id = selectedDeviceID else { return VehicleState() }
        return mqtt.state(for: id)
    }
    var body: some View {
        NavigationStack {
            Form { Group {
                if group == nil {
                    groupRows
                } else {
                    Button { group = nil } label: {
                        Label(JL("كل الإعدادات", "All settings"), systemImage: "chevron.backward")
                    }
                }
                if group == .look {
                Section {
                    NavigationLink { ThemePickerView() } label: {
                        HStack {
                            Text(JL("ثيم التطبيق", "App theme"))
                            Spacer()
                            Text((HomeTheme(rawValue: homeThemeName) ?? .classic).title).foregroundStyle(JourneyTheme.accent).lineLimit(1)
                        }
                    }
                    if (HomeTheme(rawValue: homeThemeName) ?? .classic) == .classic {
                        Picker(JL("المظهر", "Appearance"), selection: $appearance) {
                            Text(JL("داكن", "Dark")).tag("dark")
                            Text(JL("فاتح", "Light")).tag("light")
                            Text(JL("حسب النظام", "System")).tag("system")
                        }
                    }
                    Picker(JL("حجم الخط", "Text size"), selection: $textSize) {
                        Text(JL("صغير", "Small")).tag("small")
                        Text(JL("عادي", "Normal")).tag("normal")
                        Text(JL("كبير", "Large")).tag("large")
                        Text(JL("أكبر", "Extra large")).tag("xlarge")
                    }
                    Picker(JL("اللغة", "Language"), selection: languageChoice) {
                        Text(JL("لغة الجهاز", "Device language")).tag("system")
                        Text(JL("العربية", "العربية")).tag("ar")
                        Text("English").tag("en")
                        Text("کوردی").tag("ckb")
                        Text("فارسی").tag("fa")
                        Text("Türkçe").tag("tr")
                        Text("Español").tag("es")
                        Text("Deutsch").tag("de")
                        Text("Français").tag("fr")
                    }
                    Button(JL("تغيير اللغة من إعدادات الآيفون", "Change language in iPhone Settings")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                } header: {
                    Label(JL("المظهر واللغة", "Appearance and language"), systemImage: "paintbrush.pointed.fill")
                }

                Section {
                    NavigationLink {
                        HomeLayoutView()
                    } label: {
                        Label(JL("ترتيب الرئيسية", "Arrange home"), systemImage: "arrow.up.arrow.down")
                    }
                }

                JourneyWallpaperSettingsSection()
                JourneyWidgetSettingsSection()

                }
                if group == .car {
                Section {
                    Picker(JL("وحدة السرعة", "Speed unit"), selection: $speedUnit) {
                        Text("km/h").tag("kmh")
                        Text("mph").tag("mph")
                    }
                    Picker(JL("درجة الحرارة", "Temperature"), selection: $temperatureUnit) {
                        Text("°C").tag("c")
                        Text("°F").tag("f")
                    }
                    Text(language == "en" ? "Battery voltage is read automatically by the board firmware; there is no fake local switch." : JL("فولت البطارية يُقرأ تلقائياً من Firmware البورد؛ ماكو مفتاح محلي وهمي.", "Battery voltage is read automatically by board firmware. There is no simulated local switch."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Label(JL("السيارة والقراءات", "Vehicle and readings"), systemImage: "car.fill")
                }

                }
                if group == .alerts {
                Section {
                    Toggle(JL("الإشعارات والتطبيق مسدود", "Notifications while closed"), isOn: $backgroundAlive)
                        .onChange(of: backgroundAlive) { _, _ in BackgroundKeepAlive.shared.apply() }
                    Text(JL("يبقى التطبيق متصل بالسيرفر بالخلفية حتى توصلك الإشعارات وأنت بعيد. يحتاج إذن الموقع «دائماً»، ويصرف بطارية قليلة. إذا سحبت التطبيق وسديته يوقف لحد ما تفتحه.",
                            "Keeps the app connected in the background so notifications arrive when you are away. Needs Always location access and uses a little battery. Swiping the app away stops it until you open it again."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Button {
                        UIPasteboard.general.string = BackgroundLog.shared.text
                    } label: {
                        Label(JL("نسخ سجل الخلفية", "Copy background log"), systemImage: "doc.on.doc")
                    }
                    Toggle(JL("تشغيل وإطفاء المحرك", "Engine start and stop"), isOn: $notifyEngine)
                    Toggle(JL("الاقتراب والابتعاد", "Approach and departure"), isOn: $notifyKeyless)
                    Toggle(JL("القفل والفتح", "Lock and unlock"), isOn: $notifyLocks)
                    Toggle(JL("حالة OBD", "OBD status"), isOn: $notifyOBD)
                    Toggle(JL("تنبيه السرقة", "Theft alerts"), isOn: $notifyTheft)
                    Text(JL("ينبهك إذا انفتح باب والسيارة مقفولة، أو اشتغلت وتلفونك مو قريب، أو تحركت أكثر من 200 متر وهي طافية.",
                            "Alerts you if a door opens while locked, the engine starts without your phone nearby, or the car moves over 200 m while off."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle(JL("تذكير بعد الإطفاء", "Reminder after switching off"), isOn: $notifyLeave)
                    Text(JL("إذا طفيت السيارة وبقى الضوء شغال دقيقة، أو باب مفتوح دقيقتين، أو السيارة مو مقفولة 10 دقايق.",
                            "If the lights stay on a minute after switching off, a door stays open two minutes, or the car stays unlocked for 10 minutes."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Toggle(JL("التقرير الشهري", "Monthly report"), isOn: $monthlyReport)
                    Text(JL("أول كل شهر يوصلك ملخص الشهر الفات: المسافة والمشاوير والبانزين والبطارية والصيانة.",
                            "At the start of each month: last month's distance, trips, fuel, battery and service."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Label(JL("مضافة حماية من إشعار إطفاء كاذب أثناء الحركة ومن تكرار إشعار الاقتراب.", "Includes protection against false engine-off notifications while moving and repeated approach notifications."), systemImage: "checkmark.shield.fill")
                        .font(.footnote)
                        .foregroundStyle(.green)
                } header: {
                    Label(JL("الإشعارات", "Notifications"), systemImage: "bell.badge.fill")
                }

                }
                if group == .backup {
                Section {
                    Button {
                        exportURL = JourneyBackup.makeBackup(into: FileManager.default.temporaryDirectory)
                    } label: {
                        Label(JL("صدّر نسخة احتياطية", "Export a backup"), systemImage: "square.and.arrow.up")
                    }
                    if let exportURL {
                        ShareLink(item: exportURL) {
                            Label(JL("احفظها (iCloud Drive أو أي مكان)", "Save it (iCloud Drive or anywhere)"), systemImage: "icloud.and.arrow.up")
                        }
                    }
                    Button { showingRestore = true } label: {
                        Label(JL("استرجع من نسخة", "Restore from a backup"), systemImage: "arrow.counterclockwise.icloud")
                    }
                    // 2.4.188: the picker copies the file into the app. The "open
                    // in place" picker behind .fileImporter never hands the file
                    // to an app signed with an outside certificate.
                    .sheet(isPresented: $showingRestore) {
                        BackupFilePicker { url in
                            showingRestore = false
                            backupMessage = JourneyBackup.restore(from: url)
                            showingRestoreResult = true
                        }
                        .ignoresSafeArea()
                    }
                    .alert(JL("النسخ الاحتياطي", "Backup"), isPresented: $showingRestoreResult) {
                        Button(JL("تمام", "OK"), role: .cancel) {}
                    } message: {
                        Text(backupMessage)
                    }
                    if !backupMessage.isEmpty {
                        Text(backupMessage).font(.footnote).foregroundStyle(.green)
                    }
                    Text(backupLine).font(.footnote).foregroundStyle(.secondary)
                } header: {
                    Label(JL("النسخ الاحتياطي", "Backup"), systemImage: "externaldrive.badge.icloud")
                }

                }
                if group == .board {
                Section {
                    Toggle(JL("تشغيل الشريحة / 4G", "Enable cellular / 4G"), isOn: $cellularEnabled)
                        .tint(.green)
                        .onChange(of: cellularEnabled) { _, enabled in
                            if !enabled { setCellularEnabled(false) }
                        }

                    HStack {
                        Label(cellularStatusText(vehicle.cellularStatus),
                              systemImage: vehicle.cellularRegistered ? "antenna.radiowaves.left.and.right" : "simcard")
                            .foregroundStyle(vehicle.cellularRegistered ? .green : .secondary)
                        Spacer()
                        if vehicle.cellularRegistered {
                            Text(vehicle.cellularNetwork)
                                .font(.caption.bold())
                                .foregroundStyle(.green)
                        }
                    }

                    if vehicle.cellularSignalDBm > -120 {
                        LabeledContent(JL("قوة الإشارة", "Signal strength"), value: "\(vehicle.cellularSignalDBm) dBm")
                    }
                    LabeledContent(JL("تسجيل الشبكة", "Network registration"), value: vehicle.cellularRegistered ? JL("مسجل", "Registered") : JL("غير مسجل", "Not registered"))
                    LabeledContent(JL("بيانات الإنترنت", "Internet data"), value: vehicle.cellularDataAttached ? JL("متصلة", "Connected") : JL("غير متصلة", "Disconnected"))
                    LabeledContent(JL("مسار الإنترنت", "Internet route"), value: vehicle.internetRoute == "CELLULAR" ? JL("الشريحة", "Cellular") : JL("غير متصل", "Disconnected"))
                        .foregroundStyle(vehicle.internetRoute == "CELLULAR" ? .green : .secondary)

                    TextField("APN", text: $cellularAPN)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField(JL("اسم مستخدم APN - اختياري", "APN username — Optional"), text: $cellularUsername)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(JL("كلمة مرور APN - اختيارية", "APN password — Optional"), text: $cellularPassword)
                    SecureField(JL("SIM PIN - إذا الشريحة تحتاجه", "SIM PIN — If required"), text: $cellularSimPin)
                        .keyboardType(.numberPad)

                    HStack {
                        Button {
                            saveCellular()
                        } label: {
                            Label(JL("حفظ واتصال", "Save and connect"), systemImage: "simcard.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(!cellularEnabled || cellularAPN.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedDeviceID == nil)

                        Spacer()

                        Button {
                            testCellular()
                        } label: {
                            Label(JL("فحص", "Test"), systemImage: "waveform.path.ecg")
                        }
                        .disabled(selectedDeviceID == nil)
                    }

                    Button(role: .destructive) {
                        forgetCellular()
                    } label: {
                        Label(JL("مسح إعدادات الشريحة", "Clear cellular settings"), systemImage: "trash")
                    }
                    .disabled(selectedDeviceID == nil)

                    if let cellularMessage {
                        Text(JLStored(cellularMessage))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }

                    Text(JL("الـAPN الافتراضي مضبوط على internet. اسم المستخدم وكلمة المرور وSIM PIN اختيارية حسب شركة الشريحة.", "Default APN is internet. Username, password and SIM PIN are optional depending on the carrier."))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Label(JL("الشريحة والـ4G", "Cellular and 4G"), systemImage: "simcard.fill")
                }

                Section {
                    Toggle(JL("وضع المطور", "Developer mode"), isOn: $developerMode)
                    if developerMode {
                        LabeledContent(JL("حالة BLE", "BLE status"), value: JLStored(mqtt.bluetoothStatus))
                        LabeledContent("MQTT", value: mqtt.connection.title)
                        Text(JL("وضع المطور للـLogs وCAN/OBD والفحص، ولا يغيّر مخارج السيارة وحده.", "Developer mode shows logs and CAN/OBD diagnostics. It does not change vehicle outputs by itself."))
                            .font(.footnote)
                            .foregroundStyle(.orange)
                    }
                } header: {
                    Label(JL("التشخيص وCAN", "Diagnostics and CAN"), systemImage: "waveform.path.ecg.rectangle.fill")
                }

                Section(JL("اتصال MQTT المشفّر", "Encrypted MQTT connection")) {
                    TextField(JL("عنوان السيرفر", "Server address"), text: $host)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField(JL("المنفذ", "Port"), text: $port)
                        .keyboardType(.numberPad)
                    TextField(JL("اسم المستخدم", "Username"), text: $username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(JL("كلمة المرور", "Password"), text: $password)
                    Label(JL("TLS فقط، وكلمة المرور محفوظة في Keychain داخل الآيفون.", "TLS only. The password is stored in the iPhone Keychain."), systemImage: "lock.shield.fill")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Text(JL("نفس عنوان السيرفر والمنفذ اللي فوق، بس بمستخدم البورد. يوصل للجهاز بالبلوتوث فقط، ومن المالك فقط.", "Same server address and port as above, with the board's own user. Sent to the device over Bluetooth only, by the owner only."))
                        .font(.footnote).foregroundStyle(.secondary)
                    TextField(JL("مستخدم البورد", "Board username"), text: $espCloudUser)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField(JL("كلمة مرور البورد", "Board password"), text: $espCloudPassword)
                    Button(JL("إرسال إعدادات السيرفر للجهاز", "Send server settings to the device"), systemImage: "server.rack") { sendCloudToESP() }
                        .disabled(selectedDeviceID == nil || espCloudUser.isEmpty || espCloudPassword.isEmpty || host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let espCloudMessage {
                        Text(espCloudMessage).font(.footnote).foregroundStyle(.secondary)
                    }
                    if !vehicle.cloudConnected {
                        Text(JL("حالة السيرفر بالجهاز: غير متصل", "Device server status: not connected")).font(.footnote).foregroundStyle(.orange)
                    } else {
                        Text(JL("حالة السيرفر بالجهاز: متصل", "Device server status: connected")).font(.footnote).foregroundStyle(.green)
                    }
                } header: {
                    Label(JL("سيرفر البورد", "Board server"), systemImage: "antenna.radiowaves.left.and.right")
                }

                Section {
                    NavigationLink {
                        SettingsAboutView(vehicle: vehicle)
                    } label: {
                        Label(JL("النظام والتحديث", "System and updates"), systemImage: "gearshape.2.fill")
                    }
                }

                }
                if let errorText {
                    Section { Text(JLStored(errorText)).foregroundStyle(.red) }
                }
            }
.listRowBackground(JourneyRowBackground())
}
            .journeyThemedList()
            .id(language)
            .navigationTitle(JL("الإعدادات", "Settings"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(JL("إلغاء", "Cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(JL("حفظ", "Save")) { save() }
                }
            }
            .onAppear {
                let saved = mqtt.settings
                host = saved.host
                port = String(saved.port)
                username = saved.username
                password = saved.password
                cellularEnabled = vehicle.cellularEnabled
                if !vehicle.cellularAPN.isEmpty { cellularAPN = vehicle.cellularAPN }
            }
        }
    }

    private func setCellularEnabled(_ enabled: Bool) {
        guard let id = selectedDeviceID else { return }
        let settings = ESPCellularSettings(
            enabled: enabled,
            apn: cellularAPN,
            username: cellularUsername,
            password: cellularPassword,
            simPin: cellularSimPin,
            hotspotEnabled: false,
            hotspotSSID: "",
            hotspotPassword: ""
        )
        _ = mqtt.sendESPCommand(VehicleCommand(action: .cellularConfig, cellularSettings: settings), to: id)
        cellularMessage = enabled ? JL("تم إرسال أمر تشغيل الشريحة", "Cellular enable command sent") : JL("تم إرسال أمر إطفاء بيانات الشريحة", "Cellular data disable command sent")
    }

    private func sendCloudToESP() {
        guard let id = selectedDeviceID else { return }
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let portValue = Int(port), portValue > 0 else {
            espCloudMessage = JL("رقم المنفذ غير صحيح", "Invalid port number"); return
        }
        let settings = ESPCloudSettings(host: cleanHost, port: portValue,
                                        username: espCloudUser.trimmingCharacters(in: .whitespacesAndNewlines),
                                        password: espCloudPassword)
        let ok = mqtt.sendESPCommand(VehicleCommand(action: .cloudConfig, cloudSettings: settings), to: id)
        espCloudMessage = ok ? JL("انرسلت بالبلوتوث. الجهاز يحفظها ويتصل بالسيرفر خلال ثواني.", "Sent over Bluetooth. The device saves them and connects within seconds.")
                             : JL("لازم يكون الآيفون متصل بالجهاز بالبلوتوث", "The iPhone must be connected to the device over Bluetooth")
        if ok { espCloudPassword = "" }
    }

    private func saveCellular() {
        let apn = cellularAPN.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apn.isEmpty else {
            cellularMessage = JL("أدخل APN", "Enter APN")
            return
        }
        guard let id = selectedDeviceID else {
            cellularMessage = JL("ماكو البورد محدد", "No board selected")
            return
        }
        cellularEnabled = true
        let settings = ESPCellularSettings(
            enabled: true,
            apn: apn,
            username: cellularUsername,
            password: cellularPassword,
            simPin: cellularSimPin,
            hotspotEnabled: false,
            hotspotSSID: "",
            hotspotPassword: ""
        )
        _ = mqtt.sendESPCommand(VehicleCommand(action: .cellularConfig, cellularSettings: settings), to: id)
        cellularMessage = JL("تم حفظ إعدادات الشريحة وجاري الفحص", "Cellular settings saved; checking connection")
    }

    private func testCellular() {
        guard let id = selectedDeviceID else { return }
        _ = mqtt.sendESPCommand(VehicleCommand(action: .cellularTest), to: id)
        cellularMessage = JL("جاري فحص الشريحة والشبكة", "Checking modem and network")
    }

    private func forgetCellular() {
        guard let id = selectedDeviceID else { return }
        _ = mqtt.sendESPCommand(VehicleCommand(action: .cellularForget), to: id)
        cellularEnabled = false
        cellularAPN = "internet"
        cellularUsername = ""
        cellularPassword = ""
        cellularSimPin = ""
        cellularMessage = JL("تم إرسال أمر مسح إعدادات الشريحة", "Clear cellular settings command sent")
    }

    private var backupLine: String {
        var t = JL("سجل البانزين والصيانة والبطارية والرحلات ينحفظ نسخة كل يوم بتطبيق «الملفات» ← على الـ iPhone ← Sayarti IQ ← Backups، ويدخل بنسخة iCloud للتلفون.",
                   "Fuel, service, battery and trips are copied daily to Files › On My iPhone › Sayarti IQ › Backups, and included in the iPhone's iCloud backup.")
        if let d = JourneyBackup.lastBackupAt {
            let f = DateFormatter(); f.dateStyle = .medium; f.timeStyle = .short
            t += JL("\nآخر نسخة: ", "\nLast backup: ") + f.string(from: d)
        }
        return t
    }

    private func cellularStatusText(_ status: String) -> String {
        switch status {
        case "ready": return JL("الشريحة جاهزة", "Modem ready")
        case "registered": return JL("مسجلة على الشبكة", "Registered on network")
        case "data_attached": return JL("الإنترنت متصل", "Internet connected")
        case "checking": return JL("جاري الفحص", "Checking")
        case "pin_required": return JL("تحتاج SIM PIN", "SIM PIN required")
        case "sim_missing": return JL("الشريحة غير موجودة", "SIM missing")
        case "registration_failed": return JL("فشل تسجيل الشبكة", "Network registration failed")
        case "data_failed": return JL("فشل اتصال البيانات", "Data connection failed")
        case "disabled": return JL("الشريحة مطفأة", "Cellular off")
        default: return JL("بانتظار الفحص", "Waiting for check")
        }
    }

    private func save() {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanHost.isEmpty {
            dismiss()
            return
        }
        guard let value = UInt16(port), value > 0 else {
            errorText = JL("رقم المنفذ غير صحيح", "Invalid port number")
            return
        }
        mqtt.saveSettings(host: cleanHost, port: value, username: username, password: password)
        mqtt.connect()
        dismiss()
    }
}

/// The three versions that must match each other, always shown as one block.
struct JourneyVersionRows: View {
    let vehicle: VehicleState
    let mainOverride: String?

    static var appVersion: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
        return "\(short) (\(build))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(JL("الإصدارات", "Versions"), systemImage: "square.stack.3d.up.fill")
                .font(.subheadline.weight(.semibold))
            row(JL("التطبيق", "App"), Self.appVersion, icon: "iphone")
            if !vehicle.bleFirmwareVersion.isEmpty {
                row(JL("قطعة البلوتوث", "Bluetooth board"), vehicle.online ? vehicle.bleFirmwareVersion : "—", icon: "antenna.radiowaves.left.and.right")
            }
            row(vehicle.bleFirmwareVersion.isEmpty ? JL("فيرموير البورد", "Board firmware") : JL("اللوحة الرئيسية", "Main board"),
                mainOverride ?? (vehicle.online && !vehicle.firmwareVersion.isEmpty ? vehicle.firmwareVersion : "—"),
                icon: "cpu")
        }
        .padding(.vertical, 4)
    }

    private func row(_ title: String, _ value: String, icon: String) -> some View {
        HStack {
            Label(title, systemImage: icon).font(.subheadline)
            Spacer()
            Text(value).font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
        }
        .padding(.leading, 12)
    }
}

private struct SettingsAboutView: View {
    let vehicle: VehicleState
    var body: some View {
        List { Group {
            Section("Sayarti IQ") {
                JourneyVersionRows(vehicle: vehicle, mainOverride: nil)
            }
            Section(JL("التحديث", "Updates")) {
                Label(JL("تحديث البورد عبر OTA يبقى من صفحة الفحص/الصيانة.", "Board OTA updates are available on the diagnostics and maintenance page."), systemImage: "arrow.triangle.2.circlepath")
                Label(JL("إعدادات الواجهة تُحفظ محلياً وتبقى بعد إعادة تشغيل التطبيق.", "Interface settings are saved locally and remain after restarting the app."), systemImage: "internaldrive.fill")
            }
        }
.listRowBackground(JourneyRowBackground())
}
        .journeyThemedList()
        .navigationTitle(JL("النظام والتحديث", "System and updates"))
    }
}

#Preview {
    ContentView()
        .environmentObject(MQTTService())
        .environmentObject(ProximityMonitor())
        .environmentObject(DeviceStore())
}


// This home-screen simulator deliberately owns only local AppStorage values.
// No live ESP, MQTT, NFC or vehicle commands are triggered by these controls.
private struct JourneyIsolatedDemoView: View {
    @EnvironmentObject private var mqtt: MQTTService
    @EnvironmentObject private var devices: DeviceStore
    @State private var showingSettings = false
    @AppStorage("journey.demo.enabled") private var enabled = false
    @AppStorage("journey.demo.locked") private var locked = true
    @AppStorage("journey.demo.engine") private var engine = false
    @AppStorage("journey.demo.driverDoor") private var driverDoor = false
    @AppStorage("journey.demo.passengerDoor") private var passengerDoor = false
    @AppStorage("journey.demo.rearDriverDoor") private var rearDriverDoor = false
    @AppStorage("journey.demo.rearPassengerDoor") private var rearPassengerDoor = false
    @AppStorage("journey.demo.trunk") private var trunk = false
    @AppStorage("journey.demo.hood") private var hood = false
    @AppStorage("journey.demo.leftTurn") private var leftTurn = false
    @AppStorage("journey.demo.rightTurn") private var rightTurn = false
    @AppStorage("journey.demo.headlights") private var headlights = false

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    // Existing full-front car artwork is driven by these synthetic readings.
    // The normal vehicle state never participates in the demo visualisation.
    private var visualState: VehicleState {
        var state = VehicleState()
        state.online = true
        state.simulatedLocked = locked
        state.simulatedEngineRunning = engine
        state.rpmValid = true
        state.rpm = engine ? 850 : 0
        state.doorsValid = true
        state.doorKnownMask = 0x7E
        if driverDoor { state.doorOpenMask |= 0x02 }
        if passengerDoor { state.doorOpenMask |= 0x04 }
        if rearDriverDoor { state.doorOpenMask |= 0x08 }
        if rearPassengerDoor { state.doorOpenMask |= 0x10 }
        if hood { state.doorOpenMask |= 0x20 }
        if trunk { state.doorOpenMask |= 0x40 }
        state.lightsValid = true
        state.headlightsOn = headlights
        state.parkingLightsValid = true
        state.parkingLightsOn = headlights
        state.turnsValid = true
        state.leftSignalOn = leftTurn
        state.rightSignalOn = rightTurn
        return state
    }

    // A single change observer refreshes the widget for all demo controls.
    private var visualKey: String {
        [locked, engine, driverDoor, passengerDoor, rearDriverDoor,
         rearPassengerDoor, trunk, hood, leftTurn, rightTurn, headlights]
            .map { $0 ? "1" : "0" }.joined()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SAYARTI IQ")
                        .font(.system(size: 23, weight: .black, design: .rounded))
                        .tracking(3)
                    Text(JL("المحاكاة على الشاشة الرئيسية", "Home screen simulator"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Label("DEMO", systemImage: "testtube.2")
                    .font(.caption.bold())
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(.orange.opacity(0.12), in: Capsule())
                Button { showingSettings = true } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.title3)
                        .frame(width: 40, height: 40)
                }
                .accessibilityLabel(JL("إعدادات Sayarti IQ", "Sayarti IQ settings"))
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(JourneyTheme.surface.opacity(0.95))

            ScrollView {
                VStack(spacing: 14) {
                    VStack(spacing: 6) {
                        CarVisualView(
                            state: visualState,
                            demoDriverRearOpen: rearDriverDoor,
                            demoHoodOpen: hood
                        )
                        .padding(.horizontal, -9)
                        .animation(.easeInOut(duration: 0.18), value: visualKey)

                        HStack(spacing: 8) {
                            stateChip(
                                locked ? JL("مقفلة", "Locked") : JL("مفتوحة", "Unlocked"),
                                icon: locked ? "lock.fill" : "lock.open.fill",
                                active: !locked
                            )
                            stateChip(
                                engine ? JL("المحرك يعمل", "Engine running") : JL("المحرك مطفأ", "Engine off"),
                                icon: "engine.combustion.fill",
                                active: engine
                            )
                        }
                    }

                    VStack(spacing: 10) {
                        Text(JL("التحكم التجريبي", "Demo controls"))
                            .font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        HStack(spacing: 8) {
                            actionButton(JL("فتح القفل", "Unlock"), icon: "lock.open.fill", active: !locked) {
                                locked = false
                            }
                            actionButton(JL("قفل", "Lock"), icon: "lock.fill", active: locked) {
                                locked = true
                            }
                            actionButton(engine ? JL("إطفاء", "Stop") : JL("تشغيل", "Start"),
                                         icon: "engine.combustion.fill", active: engine) {
                                engine.toggle()
                            }
                        }

                        Text(JL("الأبواب والصندوق", "Doors and liftgate"))
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity, alignment: .leading)
                        LazyVGrid(columns: columns, spacing: 8) {
                            toggleButton(JL("باب السائق", "Driver"), icon: "car.side", value: $driverDoor)
                            toggleButton(JL("باب الراكب", "Passenger"), icon: "car.side", value: $passengerDoor)
                            toggleButton(JL("خلف السائق", "Rear driver"), icon: "car.side", value: $rearDriverDoor)
                            toggleButton(JL("خلف الراكب", "Rear passenger"), icon: "car.side", value: $rearPassengerDoor)
                            toggleButton(JL("الصندوق", "Liftgate"), icon: "shippingbox", value: $trunk)
                            toggleButton(JL("البنيد", "Hood"), icon: "wrench.adjustable", value: $hood)
                        }

                        Text(JL("الإضاءة والإشارات", "Lights and signals"))
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity, alignment: .leading)
                        LazyVGrid(columns: columns, spacing: 8) {
                            toggleButton(JL("الأيت والبروجكتر", "Lights"), icon: "lightbulb.fill", value: $headlights)
                            toggleButton(JL("إشارة يسار", "Left turn"), icon: "arrow.turn.up.left", value: $leftTurn)
                            toggleButton(JL("إشارة يمين", "Right turn"), icon: "arrow.turn.up.right", value: $rightTurn)
                            actionButton(JL("فلشر", "Hazards"), icon: "hazardsign.fill",
                                         active: leftTurn && rightTurn) {
                                let newValue = !(leftTurn && rightTurn)
                                leftTurn = newValue
                                rightTurn = newValue
                            }
                        }
                    }
                    .padding(14)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))

                    Label(
                        JL("وضع تجربة فقط: صورة السيارة تتغير، ولا تنرسل أي أوامر للبورد.", "Simulation only: the car image reacts without sending commands to the board."),
                        systemImage: "checkmark.shield.fill"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)

                    Button {
                        enabled = false
                    } label: {
                        Label(JL("رجوع للوضع الرسمي", "Return to live mode"), systemImage: "arrow.uturn.backward.circle.fill")
                            .font(.subheadline.bold())
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                }
                .padding(.horizontal, 14)
                .padding(.top, 7)
                .padding(.bottom, 20)
            }
        }
        .onAppear { mqtt.syncSelectedWidget(force: true) }
        .onChange(of: visualKey) { _, _ in
            mqtt.syncSelectedWidget(force: true)
        }
        .sheet(isPresented: $showingSettings) {
            MQTTSettingsView()
                .environmentObject(mqtt)
                .environmentObject(devices)
        }
    }

    private func stateChip(_ title: String, icon: String, active: Bool) -> some View {
        Label(title, systemImage: icon)
            .font(.caption.bold())
            .foregroundStyle(active ? JourneyTheme.highlight : JourneyTheme.ink)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(JourneyTheme.surface.opacity(0.85), in: Capsule())
    }

    private func toggleButton(_ title: String, icon: String, value: Binding<Bool>) -> some View {
        actionButton(title, icon: icon, active: value.wrappedValue) {
            value.wrappedValue.toggle()
        }
    }

    private func actionButton(_ title: String, icon: String, active: Bool,
                              action: @escaping () -> Void) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.18)) { action() }
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 19, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(active ? JL("شغّال", "ON") : JL("مطفأ", "OFF"))
                    .font(.system(size: 9, weight: .bold))
                    .opacity(0.7)
            }
            .foregroundStyle(active ? JourneyTheme.highlight : JourneyTheme.ink)
            .frame(maxWidth: .infinity, minHeight: 69)
            .padding(.horizontal, 4)
            .background(active ? JourneyTheme.highlight.opacity(0.18) : JourneyTheme.surface.opacity(0.85),
                        in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13)
                .stroke(active ? JourneyTheme.highlight.opacity(0.6) : JourneyTheme.ink.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

/// v2.4.110: uptime as days, hours, minutes and seconds (largest units only).
func journeyUptimeText(_ totalSeconds: Int) -> String {
    let t = max(0, totalSeconds)
    let d = t / 86400, h = (t % 86400) / 3600, m = (t % 3600) / 60, sec = t % 60
    var ar: [String] = [], en: [String] = []
    if d > 0 { ar.append("\(d) يوم"); en.append("\(d)d") }
    if h > 0 || d > 0 { ar.append("\(h) ساعة"); en.append("\(h)h") }
    if m > 0 || h > 0 || d > 0 { ar.append("\(m) دقيقة"); en.append("\(m)m") }
    if d == 0 { ar.append("\(sec) ثانية"); en.append("\(sec)s") }
    return JL(ar.joined(separator: " و"), en.joined(separator: " "))
}


/// 2.4.119: the phone's own location for the map (when-in-use only).
final class PhoneLocationProvider: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var location: CLLocation?
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 10
    }

    func start() {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        manager.startUpdatingLocation()
    }

    func stop() { manager.stopUpdatingLocation() }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last, last.horizontalAccuracy >= 0, last.horizontalAccuracy < 100 else { return }
        DispatchQueue.main.async { self.location = last }
    }
}

