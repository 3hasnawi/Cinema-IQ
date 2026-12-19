import Foundation

/// Keep the installed live-TV preference; tvOS movies default to AVKit unless explicitly changed.
public enum PlaybackEnginePreference: String, Sendable {
    case shared = "apple.playback.engine.v1"
    case tvMovies = "apple.tv.movie.playback.engine.v1"
    case phoneMovies = "apple.phone.movie.playback.engine.v1"

    public var defaultMode: IPTVPlaybackMode { self == .tvMovies ? .apple : .automatic }

    public func mode(in defaults: UserDefaults) -> IPTVPlaybackMode {
        defaults.string(forKey: rawValue).flatMap(IPTVPlaybackMode.init(rawValue:)) ?? defaultMode
    }

    public func save(_ mode: IPTVPlaybackMode, in defaults: UserDefaults) {
        defaults.set(mode.rawValue, forKey: rawValue)
    }
}
