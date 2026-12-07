import AVFoundation
import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Spatial Lift Cue Engine using Binaural HRTF (AVAudioEnvironmentNode) to position
/// a warm rising harmonic fifth chime (A5 -> E6) directly above the listener's crown.
/// Automatically powers down AVAudioEngine after playback so coreaudiod never holds
/// an idle audio stream or battery assertion.
@MainActor
public final class SpatialPostureCueEngine {
    public static let shared = SpatialPostureCueEngine()
    
    private var engine: AVAudioEngine?
    private var environment: AVAudioEnvironmentNode?
    private var playerNode: AVAudioPlayerNode?
    
    private var chimeBuffer: AVAudioPCMBuffer?
    private var isEngineRunning = false
    private var autoStopTask: Task<Void, Never>?
    
    // Spatial coordinates (in meters relative to the listener's head)
    // +Y is directly above the crown; slight -Z places it just behind the forehead plane
    private let overheadCuePosition = AVAudio3DPoint(x: 0.0, y: 1.5, z: -0.25)
    
    public init() {
        chimeBuffer = synthesizeWarmOverheadChime()
    }
    
    /// Configures AVAudioSession on iOS to mix seamlessly with user music/podcasts
    private func configureAudioSession() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            print("AudioSession configuration failed: \(error.localizedDescription)")
        }
        #endif
    }
    
    /// Lazily connects PlayerNode -> EnvironmentNode (3D HRTF) -> MainMixer
    private func ensureAudioGraph() -> Bool {
        #if os(macOS)
        guard NSApp != nil,
              ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              NSClassFromString("XCTest") == nil else {
            return false
        }
        #else
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
              NSClassFromString("XCTest") == nil else {
            return false
        }
        #endif
        
        if engine != nil { return true }
        
        configureAudioSession()
        
        let newEngine = AVAudioEngine()
        let newEnv = AVAudioEnvironmentNode()
        let newPlayer = AVAudioPlayerNode()
        
        newEngine.attach(newPlayer)
        newEngine.attach(newEnv)
        
        // Configure listener at origin facing forward (-Z)
        newEnv.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
        newEnv.listenerAngularOrientation = AVAudio3DAngularOrientation(yaw: 0, pitch: 0, roll: 0)
        
        // High-Quality HRTF for realistic elevation ("above the head") perception on AirPods
        newPlayer.renderingAlgorithm = .HRTFHQ
        newPlayer.sourceMode = .spatializeIfMono
        newPlayer.position = overheadCuePosition
        
        // Subtle acoustic room warmth so the chime feels natural, not clinical
        newEnv.reverbParameters.enable = true
        newEnv.reverbParameters.level = -18.0
        newEnv.reverbParameters.loadFactoryReverbPreset(.smallRoom)
        
        guard let monoFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1) else {
            return false
        }
        
        newEngine.connect(newPlayer, to: newEnv, format: monoFormat)
        newEngine.connect(newEnv, to: newEngine.mainMixerNode, format: nil)
        
        self.engine = newEngine
        self.environment = newEnv
        self.playerNode = newPlayer
        return true
    }
    
    /// Plays the directional overhead lift chime.
    /// - Parameter severity: Normalized slouch severity (0.0 = mild drift, 1.0 = deep slouch).
    ///   Slightly elevates the perceived height and brightness as severity increases.
    public func playLiftCue(severity: Float = 0.5) {
        guard let buffer = chimeBuffer, ensureAudioGraph(),
              let engine, let playerNode else { return }
        
        autoStopTask?.cancel()
        
        if !engine.isRunning {
            do {
                try engine.start()
                isEngineRunning = true
            } catch {
                print("Failed to start AVAudioEngine: \(error.localizedDescription)")
                return
            }
        }
        
        // Subtle vertical elevation mapping: higher slouch = slightly higher overhead pull
        let clampedSeverity = max(0.0, min(1.0, severity))
        playerNode.position = AVAudio3DPoint(
            x: 0.0,
            y: 1.2 + (clampedSeverity * 0.8), // 1.2m to 2.0m above crown
            z: -0.2
        )
        
        // Gentle gain scaling so it never startles during quiet focus
        playerNode.volume = 0.35 + (clampedSeverity * 0.25)
        
        if playerNode.isPlaying {
            playerNode.stop()
        }
        
        playerNode.scheduleBuffer(buffer, at: nil, options: .interrupts, completionHandler: nil)
        playerNode.play()
        
        // Stop engine shortly after 0.65s chime finishes to guarantee zero idle coreaudiod drain
        autoStopTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self?.stopEngine()
        }
    }
    
    /// Updates listener head orientation in real time so the overhead chime remains fixed
    /// in world-space ("gravity-anchored") as the user tilts or lifts their head.
    public func updateListenerOrientation(pitchRadians: Double, rollRadians: Double, yawRadians: Double) {
        guard let environment else { return }
        let toDegrees = 180.0 / Float.pi
        environment.listenerAngularOrientation = AVAudio3DAngularOrientation(
            yaw: Float(yawRadians) * toDegrees,
            pitch: Float(pitchRadians) * toDegrees,
            roll: Float(rollRadians) * toDegrees
        )
    }
    
    public func stopEngine() {
        autoStopTask?.cancel()
        autoStopTask = nil
        playerNode?.stop()
        engine?.stop()
        isEngineRunning = false
    }
    
    // MARK: - Procedural Harmonic Chime Synthesis
    
    /// Generates a soft, rising two-note harmonic chime (A5 -> E6) in memory.
    /// Rising intervals subconsciously encourage upward physical posture.
    private func synthesizeWarmOverheadChime() -> AVAudioPCMBuffer? {
        let sampleRate: Double = 44_100
        let duration: Double = 0.65
        let frameCount = AVAudioFrameCount(sampleRate * duration)
        
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount) else {
            return nil
        }
        
        buffer.frameLength = frameCount
        guard let channelData = buffer.floatChannelData?[0] else { return nil }
        
        // Two gentle ascending sine/harmonic tones: A5 (880 Hz) followed softly by E6 (1318.51 Hz)
        let note1Freq = 880.0
        let note2Freq = 1318.51
        let note2Delay = 0.14 // 140ms gentle arpeggio stagger
        
        for frame in 0..<Int(frameCount) {
            let t = Double(frame) / sampleRate
            
            // Note 1 envelope (soft 25ms attack, smooth exponential decay)
            let env1 = min(1.0, t / 0.025) * exp(-t * 6.5)
            let tone1 = sin(2.0 * .pi * note1Freq * t) * 0.65
                      + sin(2.0 * .pi * (note1Freq * 2.0) * t) * 0.12 // Warm octave overtone
            
            // Note 2 envelope (starts at 140ms, rises a fifth above)
            var tone2 = 0.0
            if t >= note2Delay {
                let t2 = t - note2Delay
                let env2 = min(1.0, t2 / 0.03) * exp(-t2 * 5.5)
                tone2 = (sin(2.0 * .pi * note2Freq * t2) * 0.55) * env2
            }
            
            channelData[frame] = Float((tone1 * env1 + tone2) * 0.5)
        }
        
        return buffer
    }
}
