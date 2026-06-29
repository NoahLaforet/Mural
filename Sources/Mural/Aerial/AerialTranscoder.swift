import AppKit
import AVFoundation

/// Transcodes an arbitrary video into the exact format macOS aerials need, or the lock
/// screen shows a frozen still instead of playing: 10-bit HEVC (Main 10), hvc1 tag, with
/// bt709 primaries/transfer/matrix tagged. We shell out to ffmpeg (the bt709 VUI tags need
/// a bitstream-filter pass VideoToolbox won't do on its own); custom-video import is simply
/// disabled when ffmpeg isn't installed.
enum AerialTranscoder {
    /// First ffmpeg found on disk, or nil. Homebrew (Apple Silicon / Intel) then system.
    static var ffmpegPath: String? {
        let candidates = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static var isAvailable: Bool { ffmpegPath != nil }

    enum TranscodeError: Error { case ffmpegMissing, failed(String) }

    /// Produce a `<dest>.mov` (10-bit bt709 HEVC, 1080p) and `<dest>.png` thumbnail from `source`.
    /// Runs synchronously; call off the main thread.
    static func makeAerial(from source: URL, destBase: URL) throws {
        guard let ff = ffmpegPath else { throw TranscodeError.ffmpegMissing }
        let mov = destBase.appendingPathExtension("mov")
        let png = destBase.appendingPathExtension("png")

        try run(ff, [
            "-y", "-loglevel", "error", "-i", source.path,
            "-vf", "scale=1920:1080:flags=lanczos",
            "-c:v", "hevc_videotoolbox", "-profile:v", "main10",
            "-pix_fmt", "yuv420p10le", "-tag:v", "hvc1", "-b:v", "12M", "-an",
            "-bsf:v", "hevc_metadata=colour_primaries=1:transfer_characteristics=1:matrix_coefficients=1:video_full_range_flag=0",
            mov.path,
        ])
        // A representative still for the picker thumbnail.
        try? run(ff, ["-y", "-loglevel", "error", "-ss", "1", "-i", source.path,
                      "-frames:v", "1", "-vf", "scale=1920:1080", png.path])
    }

    private static func run(_ launchPath: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: launchPath)
        p.arguments = args
        let err = Pipe()
        p.standardError = err
        try p.run()
        p.waitUntilExit()
        if p.terminationStatus != 0 {
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw TranscodeError.failed(msg)
        }
    }
}
