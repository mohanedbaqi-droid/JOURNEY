import CarPlay
import Combine
import UIKit

/// CarPlay "Driving Task" screen: lock / unlock and live vehicle data.
///
/// The scene only appears in the car once the app is signed with the
/// `com.apple.developer.carplay-driving-task` entitlement that Apple grants on
/// request. Without it this class is never instantiated and changes nothing.
@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var cancellables = Set<AnyCancellable>()
    private var lastSignature = ""

    private lazy var controlTemplate: CPInformationTemplate = {
        let template = CPInformationTemplate(title: "JOURNEY", layout: .leading, items: [], actions: [])
        template.tabTitle = "التحكم"
        template.tabImage = UIImage(systemName: "lock.fill")
        return template
    }()

    private lazy var dataTemplate: CPListTemplate = {
        let template = CPListTemplate(title: "بيانات السيارة", sections: [])
        template.tabTitle = "السيارة"
        template.tabImage = UIImage(systemName: "car.fill")
        return template
    }()

    // MARK: - Scene

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        let tabs = CPTabBarTemplate(templates: [controlTemplate, dataTemplate])
        interfaceController.setRootTemplate(tabs, animated: false, completion: nil)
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

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        cancellables.removeAll()
        self.interfaceController = nil
    }

    // MARK: - Content

    private var deviceID: String? { DeviceStore().selectedDevice?.deviceID }

    private func refresh(force: Bool) {
        guard let deviceID else {
            controlTemplate.items = [CPInformationItem(title: "لا توجد سيارة", detail: "أضف السيارة من تطبيق الآيفون")]
            controlTemplate.actions = []
            dataTemplate.updateSections([])
            return
        }
        let s = MQTTService.shared.state(for: deviceID)
        let link = MQTTService.shared.bluetoothStatus

        let lockText = s.doorsValid ? (s.simulatedLocked ? "🔒 مقفلة" : "🔓 مفتوحة") : "—"
        let doorsText = s.doorsValid ? (s.simulatedDoorsOpen ? "باب مفتوح" : "مسدودة") : "—"
        let engineText = s.rpmValid ? (s.rpm > 0 ? "شغال" : "طافي") : "—"
        let rpmText = s.rpmValid ? "\(s.rpm)" : "—"
        let speedText = s.speedValid ? "\(s.speedKph) كم/س" : "—"
        let coolantText = s.coolantValid ? "\(s.coolantC)°C" : "—"
        let batteryText = s.batteryVoltage > 0 ? String(format: "%.1f V", s.batteryVoltage) : "—"
        let gearText = s.gearSelectorValid ? s.gearSelector : "—"
        let lightsText = s.lightsValid ? (s.headlightsOn ? "شغالة" : "طافية") : "—"

        // Rebuild only when something visible changed: CarPlay rate-limits updates.
        let signature = [lockText, doorsText, engineText, rpmText, speedText, coolantText,
                         batteryText, gearText, lightsText, link].joined(separator: "|")
        guard force || signature != lastSignature else { return }
        lastSignature = signature

        controlTemplate.items = [
            CPInformationItem(title: "حالة القفل", detail: lockText),
            CPInformationItem(title: "الأبواب", detail: doorsText),
            CPInformationItem(title: "المحرك", detail: engineText),
            CPInformationItem(title: "الاتصال", detail: link)
        ]
        controlTemplate.actions = [
            CPTextButton(title: "قفل", textStyle: .confirm) { [weak self] _ in self?.send(.lock) },
            CPTextButton(title: "فتح", textStyle: .normal) { [weak self] _ in self?.confirmUnlock() }
        ]

        func row(_ title: String, _ detail: String, _ symbol: String) -> CPListItem {
            let item = CPListItem(text: title, detailText: detail, image: UIImage(systemName: symbol))
            item.handler = { _, done in done() }
            return item
        }
        dataTemplate.updateSections([
            CPListSection(items: [
                row("الدورات RPM", rpmText, "gauge.with.dots.needle.33percent"),
                row("السرعة", speedText, "speedometer"),
                row("القير", gearText, "car.side"),
                row("حرارة المحرك", coolantText, "thermometer.medium"),
                row("فولتية البطارية", batteryText, "minus.plus.batteryblock"),
                row("الأضوية", lightsText, "headlight.low.beam"),
                row("الأبواب", doorsText, "car.side.front.open")
            ])
        ])
    }

    // MARK: - Commands

    private func send(_ action: BenchAction) {
        guard let deviceID else { return }
        let ok = MQTTService.shared.send(action, to: deviceID)
        if !ok { showAlert("ما وصل الأمر — تأكد من الاتصال بالسيارة") }
    }

    /// Unlocking from the car screen asks once more, so a stray tap while
    /// driving never opens the doors.
    private func confirmUnlock() {
        let alert = CPAlertTemplate(titleVariants: ["فتح الأبواب؟"], actions: [
            CPAlertAction(title: "فتح", style: .default) { [weak self] _ in
                self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
                self?.send(.unlock)
            },
            CPAlertAction(title: "إلغاء", style: .cancel) { [weak self] _ in
                self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
            }
        ])
        interfaceController?.presentTemplate(alert, animated: true, completion: nil)
    }

    private func showAlert(_ text: String) {
        let alert = CPAlertTemplate(titleVariants: [text], actions: [
            CPAlertAction(title: "حسناً", style: .cancel) { [weak self] _ in
                self?.interfaceController?.dismissTemplate(animated: true, completion: nil)
            }
        ])
        interfaceController?.presentTemplate(alert, animated: true, completion: nil)
    }
}
