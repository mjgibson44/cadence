import AVFoundation
import Observation

/// The break's own sound: one clip, looped without a seam over a 4-7-8
/// breath, and the clock the light on the break's screen keeps time by.
///
/// The light reads its place in the breath from the audio — how many samples
/// have played — rather than from a timer of its own, so however long a
/// break runs the two can't drift apart. Only its place: the breath is a
/// fixed shape, not how loud the clip is. While the loop is quiet (Music was
/// already playing, or it was stopped) the light carries on from the same
/// place by the clock, and starting the loop again picks the audio up there,
/// easing in, rather than jumping the light back to the start.
///
/// On the phone it plays through the app's own audio session, which pauses
/// whatever else was playing — the way the Mac's button pauses Music — and
/// gives it back when the loop stops.
///
/// The clip ships as lossless CAF, not the MP3 it came as: an MP3 carries a
/// few milliseconds of padding at each end, which a loop this short would
/// click over every time round. Played from one buffer scheduled to loop,
/// the join is exact to the sample.
///
/// The samples are pinned in memory while they play. Between breaks the
/// system is free to compress the clip or swap it to disk, and the thread
/// playing the sound can't wait for it to come back: when it has to, it
/// misses its deadline and the speakers pop. That's what the clicks were —
/// on a Mac short of memory, most of the clip had been swapped out by the
/// next break.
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
    ///
    /// Read off the clock, which the audio sets right every few seconds —
    /// not off the player every frame. Every display asks thirty times a
    /// second, and asking the player that often contends with the thread
    /// playing the sound: it misses its deadline now and then, and that's a
    /// pop. The clock and the speakers drift apart by far less than a frame
    /// between two settings.
    func phase(at date: Date) -> Double {
        if isAudible { followAudio() }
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
        let rest = startFrame > 0 ? clip.buffer.tail(from: startFrame) : nil
        if let rest { player.scheduleBuffer(rest) }
        player.scheduleBuffer(clip.buffer, at: nil, options: .loops)
        pin([clip.buffer, rest].compactMap { $0 })
        do {
            // A bigger slice of sound per pass gives the audio thread more
            // room when the system's busy. Nothing waits on the loop, so the
            // extra few hundredths of a second it starts later don't matter.
            #if os(iOS)
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setPreferredIOBufferDuration(0.04)
            try AVAudioSession.sharedInstance().setActive(true)
            #else
            if let unit = engine.outputNode.audioUnit {
                var frames: UInt32 = 2048
                AudioUnitSetProperty(unit, kAudioDevicePropertyBufferFrameSize, kAudioUnitScope_Global, 0,
                                     &frames, UInt32(MemoryLayout<UInt32>.size))
            }
            #endif
            engine.prepare()
            try engine.start()
        } catch {
            unpin()
            return
        }
        // From the top the clip rises out of silence by itself; joined
        // partway through it would arrive all at once.
        player.volume = startFrame > 0 ? 0 : 1
        player.play()
        isAudible = true
        lastFollowed = .distantPast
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
            self?.unpin()
            #if os(iOS)
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            #endif
        }
    }

    // MARK: - Clock

    /// Where the light was when the audio last let go of it, and when.
    @ObservationIgnored private var anchor: (date: Date, phase: Double) = (Date(), 0)

    /// When the clock was last set from the audio.
    @ObservationIgnored private var lastFollowed = Date.distantPast
    private static let followInterval: TimeInterval = 5

    /// Sets the clock to where the speakers are, if it's been a while. Until
    /// the player's rendered anything there's nothing to read, so it tries
    /// again next time.
    private func followAudio() {
        let now = Date()
        guard now.timeIntervalSince(lastFollowed) >= Self.followInterval,
              let phase = audioPhase() else { return }
        anchor = (now, phase)
        lastFollowed = now
    }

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
    @ObservationIgnored private var interruptionObserver: NSObjectProtocol?

    /// Something else is already playing — a podcast, music — so a break
    /// starting should leave it be, with the loop a button away.
    static var otherAudioIsPlaying: Bool {
        #if os(iOS)
        AVAudioSession.sharedInstance().isOtherAudioPlaying
        #else
        false
        #endif
    }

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
        #if os(iOS)
        // A call stops the engine. The light carries on by the clock, and
        // the sound comes back afterwards when the system says it should.
        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let self,
                  let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
            switch type {
            case .began:
                guard self.isPlaying else { return }
                let now = Date()
                self.anchor = (now, self.phase(at: now))
                self.isAudible = false
                self.isPlaying = false
                self.resumesAfterInterruption = true
            case .ended:
                let raw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                guard self.resumesAfterInterruption else { return }
                self.resumesAfterInterruption = false
                if AVAudioSession.InterruptionOptions(rawValue: raw).contains(.shouldResume) {
                    self.start()
                }
            @unknown default:
                break
            }
        }
        #endif
    }

    #if os(iOS)
    /// The loop was playing when a call cut in.
    @ObservationIgnored private var resumesAfterInterruption = false
    #endif

    deinit {
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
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

    /// The clip, with silence after it to fill out a whole breath: the
    /// sound fades out a little before the light's back at the dark, and the
    /// loop waits for it there so the two start round together.
    static func load(_ url: URL, breath: Breath = .fourSevenEight) -> Clip? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        let rate = file.processingFormat.sampleRate
        let length = max(file.length, AVAudioFramePosition((breath.period * rate).rounded()))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(length)),
              (try? file.read(into: buffer)) != nil,
              buffer.frameLength > 0,
              let channels = buffer.floatChannelData else { return nil }
        // Freshly allocated memory isn't promised to be silent.
        let read = Int(buffer.frameLength)
        for channel in 0..<Int(buffer.format.channelCount) {
            channels[channel].advanced(by: read).update(repeating: 0, count: Int(length) - read)
        }
        buffer.frameLength = AVAudioFrameCount(length)
        return Clip(buffer: buffer, breath: Breath(period: Double(length) / rate,
                                                   rise: breath.rise, hold: breath.hold))
    }

    /// The buffers held in memory for the player, so it never has to wait
    /// on the system for a sample.
    @ObservationIgnored private var pinned: [AVAudioPCMBuffer] = []

    /// Holds `buffers` in memory, in place of whatever was held before.
    /// Pinning brings anything swapped out back first, here on the main
    /// thread, where waiting for it costs a moment rather than a pop. Should
    /// the system refuse, it's at least asked to bring it all back now.
    private func pin(_ buffers: [AVAudioPCMBuffer]) {
        unpin()
        for buffer in buffers {
            for region in buffer.sampleRegions where mlock(region.start, region.count) != 0 {
                madvise(region.start, region.count, MADV_WILLNEED)
            }
        }
        pinned = buffers
    }

    private func unpin() {
        for buffer in pinned {
            for region in buffer.sampleRegions { munlock(region.start, region.count) }
        }
        pinned = []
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
    /// Where the samples sit in memory: one run per channel, or one for
    /// them all when they're interleaved.
    var sampleRegions: [(start: UnsafeMutableRawPointer, count: Int)] {
        UnsafeMutableAudioBufferListPointer(mutableAudioBufferList).compactMap { buffer in
            guard let data = buffer.mData, buffer.mDataByteSize > 0 else { return nil }
            return (data, Int(buffer.mDataByteSize))
        }
    }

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
