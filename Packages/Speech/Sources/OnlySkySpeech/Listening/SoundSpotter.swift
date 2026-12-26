import AVFoundation
import SoundAnalysis
import Synchronization

/// A sound that can be waited for (a clap, the doorbell) and what Apple's classifier, on the Mac, calls it.
public struct SoundTarget: Equatable, Sendable {
    public let name: String
    /// Any of these is it.
    let classes: [String]
    /// The least the classifier must be sure of one of them, 0 to 1, on two looks close to each other: one look alone takes a word or
    /// a chair for anything.
    let confidence: Double
    let window: Window

    /// How much audio one look has. A clap is lost in a second of room, a bell is not told from a beep in half of one.
    enum Window: Double, CaseIterable, Sendable {
        case short = 0.5
        case long = 0.975
    }

    // Measured on recorded tones, on made-up claps and on read sentences, where none of these goes over 0.25. A clap is often called a slap.
    static let all: [SoundTarget] = [
        .init(name: "clap", classes: ["clapping", "applause", "slap_smack"], confidence: 0.35, window: .short),
        .init(name: "finger_snap", classes: ["finger_snapping"], confidence: 0.4, window: .short),
        .init(name: "knock", classes: ["knock"], confidence: 0.45, window: .short),
        .init(name: "doorbell", classes: ["door_bell"], confidence: 0.6, window: .long),
        .init(name: "phone", classes: ["telephone", "telephone_bell_ringing", "ringtone"], confidence: 0.6, window: .long),
        .init(name: "alarm", classes: ["alarm_clock", "smoke_detector", "civil_defense_siren"], confidence: 0.5, window: .long),
        .init(name: "beep", classes: ["beep", "reverse_beeps"], confidence: 0.5, window: .long),
        .init(name: "dog", classes: ["dog_bark"], confidence: 0.6, window: .long),
        .init(name: "cat", classes: ["cat_meow"], confidence: 0.6, window: .long),
        .init(name: "whistle", classes: ["whistling"], confidence: 0.6, window: .long),
        .init(name: "baby_crying", classes: ["baby_crying"], confidence: 0.6, window: .long),
        .init(name: "glass_breaking", classes: ["glass_breaking"], confidence: 0.6, window: .long),
        .init(name: "car_horn", classes: ["car_horn"], confidence: 0.7, window: .long),
    ]

    public static func named(_ name: String) -> SoundTarget? { all.first { $0.name == name } }
}

/// What tells sounds apart: one look (`report`) for every window of the audio it is given.
protocol SoundClassifying {
    typealias Report = (SoundTarget.Window, _ confidences: [String: Double], _ at: TimeInterval) -> Void
    init(windows: [SoundTarget.Window], report: @escaping Report) throws
    func analyze(_ samples: [Float])
}

/// Listens for some sounds in the audio the continuous listener already has. Nothing is kept: the audio goes through the classifier and is
/// gone. Its work has its own queue, so that the words never wait for it.
final class SoundSpotter: @unchecked Sendable {
    private let targets: [SoundTarget]
    private let heard: @Sendable (String) -> Void
    private let classifier: any SoundClassifying.Type
    private let queue = DispatchQueue(label: "local.onlysky.sounds", qos: .utility)
    // On `queue` only.
    private var running: (any SoundClassifying)?
    private var hasFailed = false
    private var hits: [String: TimeInterval] = [:]

    init(_ targets: [SoundTarget], classifier: any SoundClassifying.Type = AppleSoundClassifier.self, heard: @escaping @Sendable (String) -> Void) {
        self.targets = targets
        self.classifier = classifier
        self.heard = heard
    }

    func hear(_ samples: [Float]) {
        queue.async { [weak self] in
            guard let self, !hasFailed else { return }
            do {
                let running = try self.running ?? classifier.init(windows: SoundTarget.Window.allCases.filter { window in self.targets.contains { $0.window == window } }) { [weak self] in
                    self?.look($0, $1, at: $2)
                }
                self.running = running
                running.analyze(samples)
            } catch {
                hasFailed = true
                speechLog.error("Sounds cannot be told apart (\(String(reflecting: type(of: error)), privacy: .public))")
            }
        }
    }

    /// The audio is interrupted: what comes next has nothing to do with what was heard.
    func reset() {
        queue.async { [weak self] in
            self?.running = nil
            self?.hits = [:]
        }
    }

    private func look(_ window: SoundTarget.Window, _ confidences: [String: Double], at time: TimeInterval) {
        for target in targets where target.window == window {
            guard target.classes.contains(where: { confidences[$0, default: 0] >= target.confidence }) else { continue }
            if let before = hits[target.name], time - before <= window.rawValue {
                hits[target.name] = nil
                heard(target.name)
            } else {
                hits[target.name] = time
            }
        }
    }
}

/// `SNClassifySoundRequest`: Apple's own model, part of macOS, run on the Mac.
final class AppleSoundClassifier: NSObject, SoundClassifying, SNResultsObserving {
    private let analyzer: SNAudioStreamAnalyzer
    private let format: AVAudioFormat
    private let report: Report
    private var requests: [(window: SoundTarget.Window, request: SNClassifySoundRequest)] = []
    private var position: AVAudioFramePosition = 0
    private static let classes = Set(SoundTarget.all.flatMap(\.classes))

    struct NoFormat: Error {}

    init(windows: [SoundTarget.Window], report: @escaping Report) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: VADContinuousListener.sampleRate, channels: 1) else { throw NoFormat() }
        self.format = format
        self.report = report
        analyzer = SNAudioStreamAnalyzer(format: format)
        super.init()
        for window in windows {
            let request = try SNClassifySoundRequest(classifierIdentifier: .version1)
            request.windowDuration = CMTime(seconds: window.rawValue, preferredTimescale: CMTimeScale(VADContinuousListener.sampleRate))
            request.overlapFactor = 0.5
            // Before `add`, which may already report.
            requests.append((window, request))
            try analyzer.add(request, withObserver: self)
        }
    }

    func analyze(_ samples: [Float]) {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)), let channel = buffer.floatChannelData?[0] else { return }
        samples.withUnsafeBufferPointer { source in
            guard let base = source.baseAddress else { return }
            channel.update(from: base, count: samples.count)
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        analyzer.analyze(buffer, atAudioFramePosition: position)
        position += AVAudioFramePosition(samples.count)
    }

    func request(_ request: any SNRequest, didProduce result: any SNResult) {
        guard let result = result as? SNClassificationResult, let window = requests.first(where: { $0.request === request })?.window else { return }
        var confidences: [String: Double] = [:]
        for found in result.classifications where Self.classes.contains(found.identifier) { confidences[found.identifier] = found.confidence }
        report(window, confidences, result.timeRange.start.seconds)
    }
}
