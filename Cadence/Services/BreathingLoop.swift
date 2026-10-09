#if os(macOS)
import AVFoundation
import Observation

/// The break's own sound: one clip, looped without a seam, and the clock the
/// light on the break's screen keeps time by.
///
/// The light reads its place in the breath from the audio — how many samples
/// have played — rather than from a timer of its own, so however long a
/// break runs the two can't drift apart. While the loop is quiet (Music was
/// already playing, or it was stopped) the light carries on from the same
/// place by the clock, and starting the loop again picks the audio up there,
/// easing in, rather than jumping the light back to the start.
///
/// The clip ships as lossless CAF, not the MP3 it came as: an MP3 carries a
/// few milliseconds of padding at each end, which a loop this short would
/// click over every time round. Played from one buffer scheduled to loop,
/// the join is exact to the sample.
@Observable
final class BreathingLoop {
    /// Playing, or about to: what the loop's button says.
    private(set) var isPlaying = false

    /// The breath the light follows: the clip's, once it's been read.
    var breath: Breath { loadedClip()?.breath ?? .fallback }

    /// How bright the light is at `date`, 0...1.
    func level(at date: Date) -> Double {
        breath.level(atPhase: phase(at: date))
    }

    /// How far through the breath it is at `date`, 0..<1.
    func phase(at date: Date) -> Double {
        if isAudible, let phase = audioPhase() { return phase }
        return clockPhase(at: date)
    }

    /// Back to the top of the breath — a new break starts from the dark.
    /// Left alone while the loop's playing, since that would mean a jump in
    /// the sound.
    func rewind() {
        guard !isPlaying else { return }
        anchor = (Date(), 0)
    }

    func start() {
        guard !isPlaying else { return }
        // Tests flip the switch and leave the speakers alone.
        guard !SyncService.isRunningTests else {
            isPlaying = true
            return
        }
        guard let clip = loadedClip() else { return }
        fade?.invalidate()
        fade = nil
        player.stop()

        let length = AVAudioFramePosition(clip.buffer.frameLength)
        startFrame = min(length - 1, AVAudioFramePosition(Double(length) * clockPhase(at: Date())))
        if !isWired {
            engine.attach(player)
            engine.connect(player, to: engine.mainMixerNode, format: clip.buffer.format)
            isWired = true
        }
        // The rest of this pass first, then the whole clip round and round.
        if startFrame > 0, let rest = clip.buffer.tail(from: startFrame) {
            player.scheduleBuffer(rest)
        }
        player.scheduleBuffer(clip.buffer, at: nil, options: .loops)
        do {
            try engine.start()
        } catch {
            return
        }
        // From the top the clip rises out of silence by itself; joined
        // partway through it would arrive all at once.
        player.volume = startFrame > 0 ? 0 : 1
        player.play()
        isAudible = true
        isPlaying = true
        if startFrame > 0 { ramp(to: 1, over: 1.2) }
    }

    func stop() {
        guard isPlaying else { return }
        isPlaying = false
        guard isAudible else { return }
        // The light carries on from wherever the sound let go of it.
        let now = Date()
        anchor = (now, phase(at: now))
        isAudible = false
        ramp(to: 0, over: 0.6) { [weak self] in
            self?.player.stop()
            self?.engine.stop()
        }
    }

    // MARK: - Clock

    /// Where the light was when the audio last let go of it, and when.
    @ObservationIgnored private var anchor: (date: Date, phase: Double) = (Date(), 0)

    private func clockPhase(at date: Date) -> Double {
        let phase = anchor.phase + date.timeIntervalSince(anchor.date) / breath.period
        return phase - phase.rounded(.down)
    }

    /// The place in the clip the speakers have reached.
    private func audioPhase() -> Double? {
        guard let clip, let nodeTime = player.lastRenderTime, nodeTime.isSampleTimeValid,
              let playerTime = player.playerTime(forNodeTime: nodeTime) else { return nil }
        let length = AVAudioFramePosition(clip.buffer.frameLength)
        let frame = (startFrame + max(0, playerTime.sampleTime)) % length
        return Double(frame) / Double(length)
    }

    // MARK: - Audio

    struct Clip {
        let buffer: AVAudioPCMBuffer
        let breath: Breath
    }

    @ObservationIgnored private var clip: Clip?
    @ObservationIgnored private var hasLoaded = false
    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private var isWired = false
    /// The sound's actually coming out: `isPlaying` goes false the moment
    /// the button's pressed, while this waits for nothing.
    @ObservationIgnored private var isAudible = false
    /// Where in the clip the current run started.
    @ObservationIgnored private var startFrame: AVAudioFramePosition = 0
    @ObservationIgnored private var fade: Timer?
    @ObservationIgnored private var routeObserver: NSObjectProtocol?

    init() {
        guard !SyncService.isRunningTests else { return }
        // Headphones in or out stops the engine; carry on through it.
        routeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            guard let self, self.isPlaying else { return }
            let now = Date()
            self.anchor = (now, self.phase(at: now))
            self.isAudible = false
            self.isPlaying = false
            self.start()
        }
    }

    deinit {
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    }

    /// The clip, read the first time it's wanted rather than at launch:
    /// most of the day there's no break to play it in.
    private func loadedClip() -> Clip? {
        if !hasLoaded {
            hasLoaded = true
            if !SyncService.isRunningTests,
               let url = Bundle.main.url(forResource: "BreakRhythm", withExtension: "caf") {
                clip = Self.load(url)
            }
        }
        return clip
    }

    static func load(_ url: URL) -> Clip? {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil,
              buffer.frameLength > 0,
              let channels = buffer.floatChannelData else { return nil }
        let count = Int(buffer.frameLength)
        let channelCount = Int(buffer.format.channelCount)
        var mono = [Float](repeating: 0, count: count)
        for channel in 0..<channelCount {
            let samples = channels[channel]
            for index in 0..<count { mono[index] += samples[index] / Float(channelCount) }
        }
        return Clip(buffer: buffer, breath: .measuring(samples: mono, sampleRate: buffer.format.sampleRate))
    }

    /// Moves the volume to `target` over `duration`, then `done`.
    private func ramp(to target: Float, over duration: TimeInterval, then done: (() -> Void)? = nil) {
        fade?.invalidate()
        let from = player.volume
        let began = Date()
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            let progress = min(1, Date().timeIntervalSince(began) / duration)
            self.player.volume = from + (target - from) * Float(progress)
            guard progress >= 1 else { return }
            timer.invalidate()
            self.fade = nil
            done?()
        }
        RunLoop.main.add(timer, forMode: .common)
        fade = timer
    }
}

private extension AVAudioPCMBuffer {
    /// A copy of this buffer from `start` to the end.
    func tail(from start: AVAudioFramePosition) -> AVAudioPCMBuffer? {
        let count = AVAudioFrameCount(AVAudioFramePosition(frameLength) - start)
        guard start >= 0, count > 0, let source = floatChannelData,
              let tail = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
              let destination = tail.floatChannelData else { return nil }
        for channel in 0..<Int(format.channelCount) {
            destination[channel].update(from: source[channel].advanced(by: Int(start)), count: Int(count))
        }
        tail.frameLength = count
        return tail
    }
}
#endif
