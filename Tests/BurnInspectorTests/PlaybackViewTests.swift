import XCTest
import AppKit
import AVKit
import SwiftUI
import BurnPlayback

final class PlaybackViewTests: XCTestCase {
    /// Mount the actual playback surface: pixel-processing tests never instantiate
    /// the view whose superclass metadata lookup caused the Play-button abort.
    @MainActor
    func testHostedPlaybackViewMountsUpdatesAndDetaches() async throws {
        _ = NSApplication.shared
        let first = AVPlayer(), replacement = AVPlayer()
        let host = NSHostingView(rootView: NativeVideoPlayer(player: first))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        defer { window.contentView = nil; window.close() }
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()

        func playerView(in view: NSView) -> AVPlayerView? {
            if let player = view as? AVPlayerView { return player }
            return view.subviews.lazy.compactMap { playerView(in: $0) }.first
        }

        let native = try XCTUnwrap(playerView(in: host))
        XCTAssertTrue(native.player === first)
        XCTAssertEqual(native.controlsStyle, .none)
        XCTAssertEqual(native.videoGravity, .resizeAspect)

        host.rootView = NativeVideoPlayer(player: replacement)
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(native.player === replacement)

        NativeVideoPlayer.dismantleNSView(native, coordinator: ())
        XCTAssertNil(native.player)
    }
}
