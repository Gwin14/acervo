import AcervoDesign
import AcervoKit
import AVFoundation
#if os(macOS)
import AppKit
#endif
import MediaPlayer
import Observation

/// Native audio for podcasts, songs previews and feed episodes.
@Observable
final class Player {
    struct Track: Equatable {
        var id: UUID
        var card: CardModel
        var url: URL
        var isPreview: Bool
        /// Feed entries keep their progress under their own key.
        var entryKey: String?
    }

    private(set) var track: Track?
    private(set) var isPlaying = false
    private(set) var isBuffering = false
    private(set) var time = 0.0
    private(set) var duration = 0.0
    var rate: Float = 1 { didSet { if isPlaying { player.rate = rate }; updateNowPlaying() } }

    @ObservationIgnored var onProgress: ((UUID, Double) -> Void)?
    @ObservationIgnored var onEntryProgress: ((String, Double) -> Void)?
    @ObservationIgnored private let player = AVPlayer()
    @ObservationIgnored private var observers: [Any] = []
    @ObservationIgnored private var statusObservation: NSKeyValueObservation?
    @ObservationIgnored private var lastReport = 0.0

    init() {
        observers.append(player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated { self?.tick(t.seconds) }
        })
        statusObservation = player.observe(\.timeControlStatus) { [weak self] p, _ in
            let status = p.timeControlStatus
            Task { @MainActor in
                self?.isPlaying = status != .paused
                self?.isBuffering = status == .waitingToPlayAtSpecifiedRate
                self?.updateNowPlaying()
            }
        }
        observers.append(NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.finished() }
        })
        wireRemote()
    }

    var progress: Double { duration > 0 ? min(1, time / duration) : 0 }

    func isPlaying(_ id: UUID) -> Bool { isPlaying && track?.id == id }

    func toggle(_ item: Item) {
        guard let address = item.meta.audioURL, let url = URL(string: address) else { return }
        if track?.id == item.id { toggle(); return }
        play(Track(id: item.id, card: CardModel(item), url: url, isPreview: item.meta.audioIsPreview ?? false), from: item.meta.audioIsPreview == true ? 0 : item.progress)
    }

    func play(_ t: Track, from fraction: Double = 0) {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: t.isPreview ? .default : .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        track = t
        time = 0
        duration = Double(t.card.meta.durationSeconds ?? 0)
        if t.isPreview { duration = 30 }
        let item = AVPlayerItem(url: t.url)
        item.audioTimePitchAlgorithm = .timeDomain
        player.replaceCurrentItem(with: item)
        player.playImmediately(atRate: t.isPreview ? 1 : rate)
        isPlaying = true
        Task {
            if let d = try? await item.asset.load(.duration).seconds, d.isFinite, track == t {
                duration = d
                if fraction > 0.01, fraction < 0.97 { seek(to: d * fraction) }
                updateNowPlaying()
            }
        }
    }

    func toggle() {
        guard track != nil else { return }
        if isPlaying { player.pause(); report(force: true) } else {
            if progress > 0.995 { seek(to: 0) }
            player.playImmediately(atRate: track?.isPreview == true ? 1 : rate)
        }
    }

    func seek(to seconds: Double) {
        let target = max(0, min(seconds, duration > 0 ? duration : seconds))
        time = target
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        updateNowPlaying()
    }

    func skip(_ s: Double) { seek(to: time + s) }

    func stop() {
        report(force: true)
        player.pause()
        player.replaceCurrentItem(with: nil)
        track = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private func tick(_ t: Double) {
        guard t.isFinite, isPlaying else { return }
        time = t
        report()
    }

    private func report(force: Bool = false) {
        guard let track, !track.isPreview, duration > 0, force || abs(time - lastReport) > 10 else { return }
        lastReport = time
        if let key = track.entryKey { onEntryProgress?(key, progress) } else { onProgress?(track.id, progress) }
    }

    private func finished() {
        guard let track else { return }
        if track.isPreview { stop(); return }
        time = duration
        report(force: true)
    }

    private func wireRemote() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { if self?.isPlaying == false { self?.toggle() } }; return .success }
        c.pauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { if self?.isPlaying == true { self?.toggle() } }; return .success }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.toggle() }; return .success }
        c.skipForwardCommand.preferredIntervals = [30]
        c.skipForwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.skip(30) }; return .success }
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipBackwardCommand.addTarget { [weak self] _ in MainActor.assumeIsolated { self?.skip(-15) }; return .success }
        c.changePlaybackPositionCommand.addTarget { [weak self] e in
            let p = (e as? MPChangePlaybackPositionCommandEvent)?.positionTime
            MainActor.assumeIsolated { if let p { self?.seek(to: p) } }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard let track else { return }
        var info: [String: Any] = [MPMediaItemPropertyTitle: track.card.title, MPMediaItemPropertyArtist: track.card.subtitle, MPMediaItemPropertyPlaybackDuration: duration,
                                   MPNowPlayingInfoPropertyElapsedPlaybackTime: time, MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? Double(rate) : 0]
        if let image = CoverImage.downsample(CoverStore.url(for: track.id), maxPixel: 600) {
            let size = CGSize(width: image.width, height: image.height)
            info[MPMediaItemPropertyArtwork] = Self.artwork(image, size)
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = isPlaying ? .playing : .paused
        #endif
    }

    /// The system asks for the image on its own queue.
    nonisolated private static func artwork(_ image: CGImage, _ size: CGSize) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: size) { _ in
            #if os(iOS)
            UIImage(cgImage: image)
            #else
            NSImage(cgImage: image, size: size)
            #endif
        }
    }
}

/// Reads an article aloud with the system voice, paragraph by paragraph.
@Observable
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    private(set) var isPaused = false
    private(set) var block: Int?
    @ObservationIgnored private let synth = AVSpeechSynthesizer()
    @ObservationIgnored private var queue: [(Int, String)] = []
    @ObservationIgnored private var language: String?

    override init() { super.init(); synth.delegate = self }

    func start(_ doc: ReaderDocument, from index: Int = 0) {
        stop()
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        language = doc.language
        queue = doc.blocks.enumerated().compactMap { i, b in
            guard i >= index, let t = b.plainText?.nilIfBlank else { return nil }
            if case .code = b { return nil }
            return (i, t)
        }
        isSpeaking = true
        next()
    }

    func toggle() {
        if isPaused { synth.continueSpeaking(); isPaused = false } else { synth.pauseSpeaking(at: .word); isPaused = true }
    }

    func stop() {
        queue = []
        synth.stopSpeaking(at: .immediate)
        isSpeaking = false
        isPaused = false
        block = nil
    }

    private func next() {
        guard !queue.isEmpty else { stop(); return }
        let (i, text) = queue.removeFirst()
        block = i
        let u = AVSpeechUtterance(string: text)
        u.voice = language.flatMap { AVSpeechSynthesisVoice(language: $0) }
        u.postUtteranceDelay = 0.25
        synth.speak(u)
    }

    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        Task { @MainActor in if self.isSpeaking { self.next() } }
    }
}
