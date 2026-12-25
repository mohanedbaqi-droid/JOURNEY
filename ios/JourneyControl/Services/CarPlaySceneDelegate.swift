import CarPlay
import Combine
import SwiftUI
import UIKit

/// CarPlay "Driving Task" screen, one page:
///   1. a live drawing of the car (doors, hood, trunk, headlights, lock),
///   2. Lock / Unlock,
///   3. live vehicle data.
///
/// CarPlay allows only Apple's templates for this category, so the car
/// drawing is a rendered image inside a list row; CarPlay decides its size.
/// The scene appears in the car only once the app is signed with the
/// `com.apple.developer.carplay-driving-task` entitlement Apple grants on request.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var cancellables = Set<AnyCancellable>()
    private var lastSignature = ""
    private let rootTemplate = CPListTemplate(title: "Sayarti IQ", sections: [])

    // MARK: - Scene

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        interfaceController.setRootTemplate(rootTemplate, animated: false, completion: nil)
        refresh(force: true)
        MQTTService.shared.$vehicles
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh(force: false) }
            .store(in: &cancellables)
        MQTTService.shared.$bluetoothStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh(force: false) }
            .store(in: &cancellables)
    }

    // MARK: Full-screen dashboard (needs the com.apple.developer.carplay-maps entitlement)

    private var dashboard: CarDashboardViewController?
    private var window: CPWindow?

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController,
                                  to window: CPWindow) {
        self.interfaceController = interfaceController
        self.window = window
        let vc = CarDashboardViewController()
        window.rootViewController = vc
        dashboard = vc

        let map = CPMapTemplate()
        map.automaticallyHidesNavigationBar = false
        let lockBar = CPBarButton(title: JL("قفل", "Lock")) { [weak self] _ in self?.send(.lock) }
        let unlockBar = CPBarButton(title: JL("فتح", "Unlock")) { [weak self] _ in self?.confirmUnlock() }
        map.leadingNavigationBarButtons = [lockBar]
        map.trailingNavigationBarButtons = [unlockBar]
        let lockButton = CPMapButton { [weak self] _ in self?.send(.lock) }
        lockButton.image = UIImage(systemName: "lock.fill")?.withTintColor(.systemBlue, renderingMode: .alwaysOriginal)
        let unlockButton = CPMapButton { [weak self] _ in self?.confirmUnlock() }
        unlockButton.image = UIImage(systemName: "lock.open.fill")?.withTintColor(.systemGreen, renderingMode: .alwaysOriginal)
        map.mapButtons = [lockButton, unlockButton]
        interfaceController.setRootTemplate(map, animated: false, completion: nil)

        updateDashboard()
        MQTTService.shared.$vehicles
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateDashboard() }
            .store(in: &cancellables)
        MQTTService.shared.$bluetoothStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateDashboard() }
            .store(in: &cancellables)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnect interfaceController: CPInterfaceController,
                                  from window: CPWindow) {
        cancellables.removeAll()
        self.interfaceController = nil
        self.window = nil
        dashboard = nil
    }

    private func updateDashboard() {
        guard let dashboard else { return }
        guard let deviceID else { dashboard.model = nil; return }
        let s = MQTTService.shared.state(for: deviceID)
        dashboard.carModel.state = s
        dashboard.model = CarDashboardModel(
            car: CarDrawingState(doorsKnown: s.doorsValid,
                                 doorMask: s.doorsValid ? s.doorOpenMask : 0,
                                 headlights: s.lightsValid && s.headlightsOn,
                                 locked: s.doorsValid ? s.simulatedLocked : nil,
                                 engineRunning: s.rpmValid && s.rpm > 0),
            lock: s.doorsValid ? (s.simulatedLocked ? JL("مقفلة", "Locked") : JL("مفتوحة", "Unlocked")) : "—",
            doors: !s.doorsValid ? "—" : (s.doorOpenMask == 0 ? JL("مسدودة", "Closed") : JL("باب مفتوح", "Door open")),
            engine: !s.rpmValid ? "—" : (s.rpm > 0 ? JL("شغال", "Running") : JL("طافي", "Off")),
            rpm: s.rpmValid ? "\(s.rpm)" : "—",
            speed: s.speedValid ? "\(s.speedKph) " + JL("كم/س", "km/h") : "—",
            gear: s.gearSelectorValid ? s.gearSelector : "—",
            coolant: s.coolantValid ? "\(s.coolantC)°C" : "—",
            battery: s.batteryVoltage > 0 ? String(format: "%.1f V", s.batteryVoltage) : "—",
            lights: !s.lightsValid ? "—" : (s.headlightsOn ? JL("شغالة", "On") : JL("طافية", "Off")),
            link: MQTTService.shared.bluetoothStatus)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        cancellables.removeAll()
        self.interfaceController = nil
    }

    // MARK: - Content

    private var deviceID: String? { DeviceStore().selectedDevice?.deviceID }

    private func refresh(force: Bool) {
        guard let deviceID else {
            rootTemplate.updateSections([CPListSection(items: [
                CPListItem(text: JL("لا توجد سيارة", "No car"), detailText: JL("أضف السيارة من تطبيق الآيفون", "Add the car in the iPhone app"))
            ])])
            return
        }
        let s = MQTTService.shared.state(for: deviceID)
        let link = MQTTService.shared.bluetoothStatus

        let car = CarDrawingState(
            doorsKnown: s.doorsValid,
            doorMask: s.doorsValid ? s.doorOpenMask : 0,
            headlights: s.lightsValid && s.headlightsOn,
            locked: s.doorsValid ? s.simulatedLocked : nil,
            engineRunning: s.rpmValid && s.rpm > 0)

        let lockText = car.locked.map { $0 ? JL("مقفلة", "Locked") : JL("مفتوحة", "Unlocked") } ?? JL("حالة القفل غير معروفة", "Lock state unknown")
        let doorsText = !s.doorsValid ? "—" : (s.doorOpenMask == 0 ? JL("الأبواب مسدودة", "Doors closed") : JL("باب مفتوح", "Door open"))
        let lightsText = !s.lightsValid ? "—" : (s.headlightsOn ? JL("الأضوية شغالة", "Lights on") : JL("الأضوية طافية", "Lights off"))
        let rpmText = s.rpmValid ? "\(s.rpm)" : "—"
        let speedText = s.speedValid ? "\(s.speedKph) " + JL("كم/س", "km/h") : "—"
        let coolantText = s.coolantValid ? "\(s.coolantC)°C" : "—"
        let batteryText = s.batteryVoltage > 0 ? String(format: "%.1f V", s.batteryVoltage) : "—"
        let gearText = s.gearSelectorValid && !s.gearSelector.isEmpty ? s.gearSelector : "P"
        let engineText = !s.rpmValid ? "—" : (s.rpm > 0 ? JL("المحرك شغال", "Engine running") : JL("المحرك طافي", "Engine off"))

        // CarPlay rate-limits template updates: rebuild only on a visible change.
        let signature = [car.signature, lockText, doorsText, lightsText, rpmText, speedText,
                         coolantText, batteryText, gearText, engineText, link].joined(separator: "|")
        guard force || signature != lastSignature else { return }
        lastSignature = signature

        // 1) Live car drawing.
        let size = CPListItem.maximumImageSize
        let carItem = CPListItem(text: lockText,
                                 detailText: "\(doorsText) • \(lightsText) • \(engineText)",
                                 image: CarDrawing.render(car, size: size))
        carItem.handler = { _, done in done() }

        // 2) Controls.
        let lockItem = CPListItem(text: JL("قفل الأبواب", "Lock doors"), detailText: nil,
                                  image: UIImage(systemName: "lock.fill")?.withTintColor(.systemBlue, renderingMode: .alwaysOriginal))
        lockItem.handler = { [weak self] _, done in self?.send(.lock); done() }
        let unlockItem = CPListItem(text: JL("فتح الأبواب", "Unlock doors"), detailText: JL("يطلب تأكيد", "Asks to confirm"),
                                    image: UIImage(systemName: "lock.open.fill")?.withTintColor(.systemGreen, renderingMode: .alwaysOriginal))
        unlockItem.handler = { [weak self] _, done in self?.confirmUnlock(); done() }

        // 3) Data.
        func row(_ title: String, _ detail: String, _ symbol: String) -> CPListItem {
            let item = CPListItem(text: title, detailText: detail, image: UIImage(systemName: symbol))
            item.handler = { _, done in done() }
            return item
        }

        rootTemplate.updateSections([
            CPListSection(items: [carItem]),
            CPListSection(items: [lockItem, unlockItem], header: JL("التحكم", "Controls"), sectionIndexTitle: nil),
            CPListSection(items: [
                row(JL("الدورات RPM", "Engine RPM"), rpmText, "gauge.with.dots.needle.33percent"),
                row(JL("السرعة", "Speed"), speedText, "speedometer"),
                row(JL("الكير", "Gear"), gearText, "car.side"),
                row(JL("حرارة المحرك", "Coolant temperature"), coolantText, "thermometer.medium"),
                row(JL("فولتية البطارية", "Battery voltage"), batteryText, "minus.plus.batteryblock"),
                row(JL("الاتصال", "Connection"), link, "antenna.radiowaves.left.and.right")
            ], header: JL("بيانات السيارة", "Vehicle data"), sectionIndexTitle: nil)
        ])
    }

    // MARK: - Commands

    private func send(_ action: BenchAction) {
        guard let deviceID else { return }
        if !MQTTService.shared.send(action, to: deviceID) {
            showAlert(JL("ما وصل الأمر — تأكد من الاتصال بالسيارة", "Command not sent — check the car connection"))
        }
    }

    /// Unlocking from the car screen asks once more, so a stray tap while
    /// driving never opens the doors.
    private func confirmUnlock() {
        let alert = CPAlertTemplate(titleVariants: [JL("فتح الأبواب؟", "Unlock the doors?")], actions: [
            CPAlertAction(title: JL("فتح", "Unlock"), style: .default) { [weak self] _ in
                self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
                self?.send(.unlock)
            },
            CPAlertAction(title: JL("إلغاء", "Cancel"), style: .cancel) { [weak self] _ in
                self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
            }
        ])
        interfaceController?.presentTemplate(alert, animated: true, completion: nil)
    }

    private func showAlert(_ text: String) {
        let alert = CPAlertTemplate(titleVariants: [text], actions: [
            CPAlertAction(title: JL("حسناً", "OK"), style: .cancel) { [weak self] _ in
                self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
            }
        ])
        interfaceController?.presentTemplate(alert, animated: true, completion: nil)
    }
}

// MARK: - Car drawing

struct CarDrawingState {
    var doorsKnown: Bool
    var doorMask: Int          // 0x02 FL, 0x04 FR, 0x08 RL, 0x10 RR, 0x20 hood, 0x40 trunk
    var headlights: Bool
    var locked: Bool?
    var engineRunning: Bool
    var signature: String { "\(doorsKnown)\(doorMask)\(headlights)\(String(describing: locked))\(engineRunning)" }
}

/// Top view of the car, nose up. Open doors swing out in red, hood/trunk
/// turn red, headlights glow when on, a lock badge sits on the roof.
enum CarDrawing {
    static func render(_ car: CarDrawingState, size: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let g = ctx.cgContext
            let w = size.width, h = size.height
            let bodyW = w * 0.42, bodyH = h * 0.84
            let body = CGRect(x: (w - bodyW) / 2, y: (h - bodyH) / 2, width: bodyW, height: bodyH)
            let red = UIColor.systemRed, line = UIColor(white: 0.85, alpha: 1)
            func open(_ bit: Int) -> Bool { car.doorsKnown && car.doorMask & bit != 0 }

            // Headlight beams.
            if car.headlights {
                g.setFillColor(UIColor.systemYellow.withAlphaComponent(0.35).cgColor)
                for x in [body.minX + bodyW * 0.18, body.maxX - bodyW * 0.18] {
                    g.move(to: CGPoint(x: x, y: body.minY + 2))
                    g.addLine(to: CGPoint(x: x - bodyW * 0.22, y: 0))
                    g.addLine(to: CGPoint(x: x + bodyW * 0.22, y: 0))
                    g.closePath(); g.fillPath()
                }
            }

            // Body.
            let bodyPath = UIBezierPath(roundedRect: body, cornerRadius: bodyW * 0.28)
            UIColor(white: 0.18, alpha: 1).setFill(); bodyPath.fill()
            line.setStroke(); bodyPath.lineWidth = 1.2; bodyPath.stroke()

            // Hood and trunk.
            let hood = CGRect(x: body.minX + 2, y: body.minY + 2, width: bodyW - 4, height: bodyH * 0.2)
            let trunk = CGRect(x: body.minX + 2, y: body.maxY - bodyH * 0.14 - 2, width: bodyW - 4, height: bodyH * 0.14)
            (open(0x20) ? red : UIColor(white: 0.28, alpha: 1)).setFill()
            UIBezierPath(roundedRect: hood, cornerRadius: bodyW * 0.22).fill()
            (open(0x40) ? red : UIColor(white: 0.28, alpha: 1)).setFill()
            UIBezierPath(roundedRect: trunk, cornerRadius: bodyW * 0.18).fill()

            // Glass.
            UIColor(red: 0.35, green: 0.6, blue: 0.8, alpha: 0.7).setFill()
            UIBezierPath(roundedRect: CGRect(x: body.minX + bodyW * 0.14, y: body.minY + bodyH * 0.24,
                                             width: bodyW * 0.72, height: bodyH * 0.12), cornerRadius: 3).fill()
            UIBezierPath(roundedRect: CGRect(x: body.minX + bodyW * 0.16, y: body.minY + bodyH * 0.72,
                                             width: bodyW * 0.68, height: bodyH * 0.08), cornerRadius: 3).fill()

            // Headlight lamps.
            (car.headlights ? UIColor.systemYellow : UIColor(white: 0.55, alpha: 1)).setFill()
            for x in [body.minX + bodyW * 0.1, body.maxX - bodyW * 0.28] {
                UIBezierPath(roundedRect: CGRect(x: x, y: body.minY + 1, width: bodyW * 0.18, height: 3),
                             cornerRadius: 1.5).fill()
            }

            // Doors: a line along each side; an open door swings out in red.
            let doorLen = bodyH * 0.2
            let doors: [(bit: Int, left: Bool, y: CGFloat)] = [
                (0x02, true, body.minY + bodyH * 0.38), (0x04, false, body.minY + bodyH * 0.38),
                (0x08, true, body.minY + bodyH * 0.58), (0x10, false, body.minY + bodyH * 0.58)
            ]
            for d in doors {
                let hingeX = d.left ? body.minX : body.maxX
                let p = UIBezierPath()
                p.move(to: CGPoint(x: hingeX, y: d.y))
                if open(d.bit) {
                    let dx = (d.left ? -1 : 1) * doorLen * 0.7
                    p.addLine(to: CGPoint(x: hingeX + dx, y: d.y + doorLen * 0.7))
                    red.setStroke(); p.lineWidth = 3
                } else {
                    p.addLine(to: CGPoint(x: hingeX, y: d.y + doorLen))
                    line.setStroke(); p.lineWidth = 1.5
                }
                p.lineCapStyle = .round; p.stroke()
            }

            // Lock badge on the roof.
            if let locked = car.locked {
                let symbol = UIImage(systemName: locked ? "lock.fill" : "lock.open.fill")?
                    .withTintColor(locked ? .systemBlue : .systemGreen, renderingMode: .alwaysOriginal)
                let s = bodyW * 0.42
                symbol?.draw(in: CGRect(x: body.midX - s / 2, y: body.minY + bodyH * 0.45, width: s, height: s))
            }
        }
    }
}

// MARK: - Full-screen dashboard

struct CarDashboardModel: Equatable {
    var car: CarDrawingState
    var lock, doors, engine, rpm, speed, gear, coolant, battery, lights, link: String
    static func == (a: Self, b: Self) -> Bool {
        a.car.signature == b.car.signature &&
        [a.lock, a.doors, a.engine, a.rpm, a.speed, a.gear, a.coolant, a.battery, a.lights, a.link] ==
        [b.lock, b.doors, b.engine, b.rpm, b.speed, b.gear, b.coolant, b.battery, b.lights, b.link]
    }
}

/// The car drawn large on one side, live readings on the other. Lock and
/// Unlock are CarPlay map buttons and bar buttons, because a CarPlay window
/// does not receive taps.
final class CarDashboardViewController: UIViewController {
    var model: CarDashboardModel? {
        didSet { if model != oldValue { dashView.model = model } }
    }
    /// The same car model the iPhone app shows (doors, lights, signals).
    let carModel = CarPlayCarModel()
    private let dashView = CarDashboardView()
    private lazy var carHost = UIHostingController(rootView: CarPlayCarView(model: carModel))

    override func loadView() { view = dashView }

    override func viewDidLoad() {
        super.viewDidLoad()
        carHost.view.backgroundColor = .clear
        addChild(carHost)
        view.addSubview(carHost.view)
        carHost.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        carHost.view.frame = dashView.carFrame
    }
}

@MainActor
final class CarPlayCarModel: ObservableObject {
    @Published var state: VehicleState?
}

private struct CarPlayCarView: View {
    @ObservedObject var model: CarPlayCarModel
    var body: some View {
        if let state = model.state {
            JourneySelectedCarView(state: state)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
        }
    }
}

final class CarDashboardView: UIView {
    var model: CarDashboardModel? { didSet { setNeedsDisplay() } }

    /// Left side: the iPhone app's car model is placed here.
    var carFrame: CGRect {
        let area = bounds.inset(by: safeAreaInsets).insetBy(dx: 12, dy: 10)
        return CGRect(x: area.minX, y: area.minY, width: area.width * 0.55, height: area.height)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        let area = bounds.inset(by: safeAreaInsets).insetBy(dx: 12, dy: 10)
        guard let g = UIGraphicsGetCurrentContext() else { return }
        let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                            colors: [UIColor(white: 0.10, alpha: 1).cgColor, UIColor.black.cgColor] as CFArray,
                            locations: [0, 1])!
        g.drawLinearGradient(bg, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: bounds.height), options: [])

        guard let m = model else {
            draw(JL("لا توجد سيارة — أضفها من تطبيق الآيفون", "No car — add it in the iPhone app"), in: area, size: 18, color: .lightGray, align: .center)
            return
        }

        // Car on the left: the iPhone app's model sits on top of this view.
        let carRect = carFrame

        // Readings on the right.
        let panel = CGRect(x: carRect.maxX + 14, y: area.minY, width: area.maxX - carRect.maxX - 14, height: area.height)
        let rows: [(String, String, UIColor)] = [
            (JL("القفل", "Lock"), m.lock, m.car.locked == true ? .systemBlue : (m.car.locked == false ? .systemGreen : .white)),
            (JL("الأبواب", "Doors"), m.doors, m.car.doorMask != 0 ? .systemRed : .white),
            (JL("المحرك", "Engine"), m.engine, m.car.engineRunning ? .systemGreen : .white),
            (JL("الدورات", "Revs"), m.rpm, .white),
            (JL("السرعة", "Speed"), m.speed, .white),
            (JL("الكير", "Gear"), m.gear, .white),
            (JL("الحرارة", "Temperature"), m.coolant, .white),
            (JL("البطارية", "Battery"), m.battery, .white),
            (JL("الأضوية", "Lights"), m.lights, m.car.headlights ? .systemYellow : .white),
            (JL("الاتصال", "Connection"), m.link, .lightGray)
        ]
        let rowH = panel.height / CGFloat(rows.count)
        let fontSize = max(11, min(20, rowH * 0.5))
        for (i, r) in rows.enumerated() {
            let y = panel.minY + CGFloat(i) * rowH
            let line = CGRect(x: panel.minX, y: y, width: panel.width, height: rowH)
            draw(r.0, in: line, size: fontSize, color: UIColor(white: 0.6, alpha: 1), align: .right)
            draw(r.1, in: line, size: fontSize, color: r.2, align: .left, bold: true)
            if i < rows.count - 1 {
                g.setFillColor(UIColor(white: 0.2, alpha: 1).cgColor)
                g.fill(CGRect(x: panel.minX, y: y + rowH - 0.5, width: panel.width, height: 0.5))
            }
        }
    }

    private func draw(_ text: String, in rect: CGRect, size: CGFloat, color: UIColor,
                      align: NSTextAlignment, bold: Bool = false) {
        let p = NSMutableParagraphStyle(); p.alignment = align
        let font = bold ? UIFont.systemFont(ofSize: size, weight: .semibold) : UIFont.systemFont(ofSize: size)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: p]
        let h = font.lineHeight
        (text as NSString).draw(in: CGRect(x: rect.minX, y: rect.midY - h / 2, width: rect.width, height: h),
                                withAttributes: attrs)
    }
}
