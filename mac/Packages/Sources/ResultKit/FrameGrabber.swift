import AVFoundation
import AppKit
import UniformTypeIdentifiers

/// Lets an agent look at a video (D38). Agents read images, not video, so Harmonic saves the paused
/// frame, or a contact sheet of the whole video, as a PNG the agent can open. Nothing is captured
/// from the screen, so it works with the window in the background or on another display.
public enum FrameGrabber {
    /// Where frames go inside a session's folder (D38, D43): hidden, and ignored by git, so keeping the session
    /// never commits them.
    public static func folder(in copy: URL) throws -> URL {
        let folder = copy.appending(path: ".zombiecrew/frames")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ignore = copy.appending(path: ".zombiecrew/.gitignore")
        if !FileManager.default.fileExists(atPath: ignore.path) {
            try "*\n".write(to: ignore, atomically: true, encoding: .utf8)
        }
        return folder
    }

    /// Saves the frame at `time` and returns the file.
    public static func saveFrame(of video: URL, at time: CMTime, in folder: URL) async throws -> URL {
        let image = try await generator(for: video, maximumSize: CGSize(width: 1920, height: 1920))
            .image(at: time).image
        let file = folder.appending(
            path: "\(video.deletingPathExtension().lastPathComponent)-\(stamp(time.seconds, for: .file)).png")
        try write(image, to: file)
        return file
    }

    /// Saves one image of frames spread evenly through the video, each with its time in a corner:
    /// one every 5 s, between 6 and 24 frames. Returns the file, how many frames and how far apart.
    public static func saveContactSheet(of video: URL, in folder: URL) async throws
        -> (file: URL, frames: Int, every: Double)
    {
        let duration = try await AVURLAsset(url: video).load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let count = min(24, max(6, Int(duration / 5)))
        let step = duration / Double(count)
        let generator = generator(for: video, maximumSize: CGSize(width: 480, height: 480))
        var frames: [(CGImage, Double)] = []
        for index in 0..<count {
            let seconds = step * (Double(index) + 0.5)
            let image = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
            frames.append((image, seconds))
        }
        let file = folder.appending(path: "\(video.deletingPathExtension().lastPathComponent)-sheet.png")
        try write(sheet(of: frames), to: file)
        return (file, count, step)
    }

    /// "0:12" or "1:02:03", or "0m12s" for file names.
    public static func stamp(_ seconds: Double, for use: StampUse = .label) -> String {
        let whole = Int(seconds.rounded(.down))
        let (h, m, s) = (whole / 3600, whole / 60 % 60, whole % 60)
        switch use {
        case .label: return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
        case .file: return h > 0 ? "\(h)h\(m)m\(s)s" : "\(m)m\(s)s"
        }
    }

    public enum StampUse: Sendable {
        case label
        case file
    }

    private static func generator(for video: URL, maximumSize: CGSize) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: video))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = maximumSize
        // The exact frame, not the nearest keyframe a second away.
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        return generator
    }

    /// Frames in rows of four with an 8 px gap on black, each with its time on a dark label.
    private static func sheet(of frames: [(CGImage, Double)]) throws -> CGImage {
        guard let first = frames.first?.0 else { throw CocoaError(.fileWriteUnknown) }
        let columns = 4
        let rows = (frames.count + columns - 1) / columns
        let (w, h, gap) = (first.width, first.height, 8)
        let size = CGSize(width: columns * w + (columns + 1) * gap, height: rows * h + (rows + 1) * gap)
        guard
            let context = CGContext(
                data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }
        context.setFillColor(.black)
        context.fill(CGRect(origin: .zero, size: size))
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.white,
        ]
        for (index, (image, seconds)) in frames.enumerated() {
            let column = index % columns
            let row = index / columns
            // Core Graphics counts rows from the bottom; the first frame goes top left.
            let origin = CGPoint(
                x: gap + column * (w + gap), y: Int(size.height) - (row + 1) * (h + gap))
            context.draw(image, in: CGRect(origin: origin, size: CGSize(width: image.width, height: image.height)))
            let label = NSAttributedString(string: stamp(seconds), attributes: attributes)
            let box = CGRect(
                x: origin.x + 6, y: origin.y + 6, width: label.size().width + 12, height: label.size().height + 4)
            NSColor.black.withAlphaComponent(0.7).setFill()
            NSBezierPath(roundedRect: box, xRadius: 4, yRadius: 4).fill()
            label.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 2))
        }
        NSGraphicsContext.restoreGraphicsState()
        guard let sheet = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        return sheet
    }

    private static func write(_ image: CGImage, to file: URL) throws {
        guard
            let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }
}

/// The player a video result is showing, so the result bar can read where it's paused (D38).
@MainActor
public final class VideoLink {
    public internal(set) weak var player: AVPlayer?
    public init() {}
}
