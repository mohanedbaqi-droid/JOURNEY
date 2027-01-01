import AVFoundation

/// 2.4.283: the turns, spoken in the app. The routing service has no Arabic,
/// so the words are made here from the kind of each turn.
final class NavigationVoice: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = NavigationVoice()
    static let mutedKey = "journey.nav.muted"
    private let speaker = AVSpeechSynthesizer()
    private var said = Set<String>()

    override init() {
        super.init()
        speaker.delegate = self
    }

    static func words(_ type: String, exit: Int?) -> String {
        switch type {
        case "SlightRight": return JL("ميّل لليمين", "Bear right")
        case "Right": return JL("لف يمين", "Turn right")
        case "SharpRight": return JL("لف يمين حاد", "Turn sharp right")
        case "SlightLeft": return JL("ميّل لليسار", "Bear left")
        case "Left": return JL("لف يسار", "Turn left")
        case "SharpLeft": return JL("لف يسار حاد", "Turn sharp left")
        case "TurnAroundRight", "TurnAroundLeft": return JL("استدير وارجع", "Make a U-turn")
        case "ExitRight": return JL("اطلع من المخرج على اليمين", "Take the exit on the right")
        case "ExitLeft": return JL("اطلع من المخرج على اليسار", "Take the exit on the left")
        case "StayRight": return JL("خليك على اليمين", "Keep right")
        case "StayLeft": return JL("خليك على اليسار", "Keep left")
        case "Merge", "MergeRight", "MergeLeft": return JL("ادخل على الشارع", "Merge")
        case "Roundabout":
            if let exit { return JL("بالفلكة اطلع من المخرج رقم", "At the roundabout take exit") + " \(exit)" }
            return JL("ادخل الفلكة", "Enter the roundabout")
        case "FerryEnter", "FerryExit": return JL("العبّارة", "Ferry")
        case "DestinationReached", "DestinationReachedRight", "DestinationReachedLeft": return JL("توصل وجهتك", "You reach your destination")
        default: return JL("استمر للأمام", "Continue straight")
        }
    }

    func reset() {
        said = []
        speaker.stopSpeaking(at: .immediate)
    }

    /// Said once well before a turn and once at it.
    func turn(_ text: String, meters: Double, step: Int) {
        if meters <= 45 {
            say("\(step)-near", text)
            said.insert("\(step)-far")
        } else if meters <= 320 {
            let rounded = max(50, Int((meters / 50).rounded()) * 50)
            say("\(step)-far", JL("بعد", "In") + " \(rounded) " + JL("متر،", "metres,") + " " + text)
        }
    }

    func say(_ key: String, _ text: String) {
        guard !said.contains(key) else { return }
        said.insert(key)
        guard !UserDefaults.standard.bool(forKey: Self.mutedKey) else { return }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let words = AVSpeechUtterance(string: text)
        words.voice = AVSpeechSynthesisVoice(language: JL("ar", "en") == "ar" ? "ar-SA" : "en-US")
        speaker.speak(words)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        guard !synthesizer.isSpeaking else { return }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
