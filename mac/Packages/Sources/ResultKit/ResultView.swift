import AVKit
import ModelIO
import Quartz
import SceneKit
import SceneKit.ModelIO
import SwiftUI
import WebKit

/// Shows what an idea produced with the system's own viewer. `revision` changes when the file changed.
public struct ResultView: View {
    private let target: ResultTarget
    private let revision: Int
    private let video: VideoLink?
    private let autoplays: Bool

    /// `video` learns the player when the result is a video, so frames can be saved from it.
    /// `autoplays` starts a video as it appears, for one you asked to play.
    public init(_ target: ResultTarget, revision: Int = 0, video: VideoLink? = nil, autoplays: Bool = false) {
        self.target = target
        self.revision = revision
        self.video = video
        self.autoplays = autoplays
    }

    public var body: some View {
        switch target.kind {
        case .web:
            WebView(url: target.url)
                .id(revision)
        case .video:
            VideoResult(url: target.url, link: video, autoplays: autoplays)
                .id(ReloadKey(url: target.url, revision: revision))
        case .model:
            ModelResult(url: target.url)
                .id(ReloadKey(url: target.url, revision: revision))
        case .preview:
            QuickLookResult(url: target.url, revision: revision)
        }
    }

    private struct ReloadKey: Hashable {
        let url: URL
        let revision: Int
    }
}

/// AppKit's player view: the standard Mac controls, and it avoids SwiftUI `VideoPlayer`, which
/// crashes on macOS 27.2 (AVKit's SwiftUI overlay fails to load its superclass).
private struct VideoResult: NSViewRepresentable {
    let url: URL
    let link: VideoLink?
    let autoplays: Bool

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.player = AVPlayer(url: url)
        link?.player = view.player
        if autoplays { view.player?.play() }
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}

/// A model on a turntable: three-quarter view, soft studio light, drag to orbit. STL and OBJ are
/// usually Z-up (3D printing), so they're turned upright; USD says which way is up itself.
private struct ModelResult: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.scene = Self.scene(for: url)
        view.pointOfView = view.scene?.rootNode.childNode(withName: "camera", recursively: false)
        return view
    }

    func updateNSView(_ view: SCNView, context: Context) {}

    static func scene(for url: URL) -> SCNScene {
        let asset = MDLAsset(url: url)
        // Many print files store zero normals; without real ones the light can't shade the model.
        for case let mesh as MDLMesh in asset.childObjects(of: MDLMesh.self) {
            mesh.addNormals(withAttributeNamed: MDLVertexAttributeNormal, creaseThreshold: 0.5)
        }
        let scene = SCNScene(mdlAsset: asset)
        let model = SCNNode()
        for child in scene.rootNode.childNodes { model.addChildNode(child) }
        scene.rootNode.addChildNode(model)

        // USD files bring their own orientation and materials; print files are bare Z-up meshes.
        if !url.pathExtension.lowercased().hasPrefix("usd") {
            model.eulerAngles.x = -.pi / 2
            let material = SCNMaterial()
            material.lightingModel = .physicallyBased
            material.diffuse.contents = NSColor(white: 0.82, alpha: 1)
            material.roughness.contents = 0.55
            model.enumerateHierarchy { node, _ in node.geometry?.materials = [material] }
        }

        let (low, high) = model.boundingBox
        let low3 = model.convertPosition(low, to: nil), high3 = model.convertPosition(high, to: nil)
        let center = SCNVector3((low3.x + high3.x) / 2, (low3.y + high3.y) / 2, (low3.z + high3.z) / 2)
        let radius = max(abs(high3.x - low3.x), abs(high3.y - low3.y), abs(high3.z - low3.z))
        let camera = SCNNode()
        camera.name = "camera"
        camera.camera = SCNCamera()
        camera.camera?.zFar = Double(radius) * 20
        camera.position = SCNVector3(center.x + radius * 0.9, center.y + radius * 0.8, center.z + radius * 1.3)
        camera.look(at: center)
        scene.rootNode.addChildNode(camera)
        return scene
    }
}

/// Quick Look inline. SwiftUI's `.quickLookPreview` is a modal panel, so this wraps `QLPreviewView`.
private struct QuickLookResult: NSViewRepresentable {
    let url: URL
    let revision: Int

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
        view.autostarts = true
        view.shouldCloseWithWindow = false
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        let item = Item(url: url, revision: revision)
        guard context.coordinator.shown != item else { return }
        context.coordinator.shown = item
        view.previewItem = url as NSURL
        view.refreshPreviewItem()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    static func dismantleNSView(_ view: QLPreviewView, coordinator: Coordinator) {
        view.close()
    }

    struct Item: Equatable {
        let url: URL
        let revision: Int
    }

    final class Coordinator {
        var shown: Item?
    }
}
