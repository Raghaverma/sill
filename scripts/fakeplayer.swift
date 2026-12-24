// A silent player for scripts/selftest.sh. It tells macOS a track is playing and logs the commands it gets.
import AppKit
import MediaPlayer
let log = CommandLine.arguments[1]
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let c = MPRemoteCommandCenter.shared()
func on(_ command: MPRemoteCommand, _ name: String) {
    command.addTarget { _ in
        let h = FileHandle(forWritingAtPath: log)!; h.seekToEndOfFile(); h.write((name + "\n").data(using: .utf8)!)
        return .success
    }
}
on(c.nextTrackCommand, "next"); on(c.togglePlayPauseCommand, "toggle"); on(c.playCommand, "play"); on(c.pauseCommand, "pause")
MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: "Probe Song", MPMediaItemPropertyArtist: "Probe Artist", MPMediaItemPropertyPlaybackDuration: 200.0,
                                                   MPNowPlayingInfoPropertyElapsedPlaybackTime: 12.0, MPNowPlayingInfoPropertyPlaybackRate: 1.0]
MPNowPlayingInfoCenter.default().playbackState = .playing
DispatchQueue.main.asyncAfter(deadline: .now() + 60) { exit(0) }
app.run()
