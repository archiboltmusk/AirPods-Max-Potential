import Foundation

public enum PostureInterruptionReason: Equatable, Sendable {
    case airPodsRemovedOrDisconnected
    case phoneCallOrAudioInterruption
    case unsupportedAudioRoute(deviceName: String)
    
    public var statusTitle: String {
        switch self {
        case .airPodsRemovedOrDisconnected:
            return "Paused • AirPods Removed"
        case .phoneCallOrAudioInterruption:
            return "Paused • Audio Interrupted"
        case .unsupportedAudioRoute(let name):
            return "Paused • Switched to \(name)"
        }
    }
    
    public var statusSubtitle: String {
        switch self {
        case .airPodsRemovedOrDisconnected:
            return "Put your AirPods back in to resume automatically"
        case .phoneCallOrAudioInterruption:
            return "Will resume automatically when your call ends"
        case .unsupportedAudioRoute:
            return "Switch audio back to AirPods to continue"
        }
    }
}

public enum PostureLifecycleState: Equatable, Sendable {
    case idle
    case active
    case autoPaused(PostureInterruptionReason)
}
