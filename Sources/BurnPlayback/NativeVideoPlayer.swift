import AVKit
import SwiftUI

/// Native playback surface with an explicit AVKit class reference. Avoids the
/// _AVKit_SwiftUI.VideoPlayer generic superclass lookup that aborts on this runtime.
/// The inspector's transport remains the sole owner of play/pause/seek state.
public struct NativeVideoPlayer: NSViewRepresentable {
    public let player: AVPlayer

    public init(player: AVPlayer) {
        self.player = player
    }

    public func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspect
        view.player = player
        return view
    }

    public func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player {
            view.player = player
        }
    }

    public static func dismantleNSView(_ view: AVPlayerView, coordinator: Void) {
        // Detach the presentation surface without changing transport state.
        view.player = nil
    }
}
