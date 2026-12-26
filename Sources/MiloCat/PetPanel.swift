import AppKit
import CatCore
import Metal
import SpriteKit

/// Small transparent window that can never take focus and ignores the mouse unless told otherwise.
final class PetPanel: NSPanel {
    let cat = CatView(frame: .zero)

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        contentView = cat
        setAccessibilityElement(false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func move(feet: CGPoint, scale: CGFloat) {
        let size = CGSize(width: CGFloat(Grid.width) * scale, height: CGFloat(Grid.height) * scale)
        let below = CGFloat(Grid.height - 1 - Grid.groundRow) * scale
        let origin = CGPoint(x: ((feet.x - size.width / 2) * 2).rounded() / 2, y: ((feet.y - below) * 2).rounded() / 2)
        if frame.size != size { setFrame(CGRect(origin: origin, size: size), display: true) }
        else if frame.origin != origin { setFrameOrigin(origin) }
    }
}

@MainActor protocol CatViewDelegate: AnyObject {
    func catPressed()
    func catDragged()
    func catReleased()
    /// True once the cat has its mouth open for these files.
    func snackHovering(_ urls: [URL], at point: CGPoint) -> Bool
    func snackLeft()
    func snackDropped(_ urls: [URL], at point: CGPoint) -> Bool
}

/// Draws one sprite with SpriteKit, and only when the picture changes. SKRenderer is used instead of
/// SKView because SKView's display link costs CPU on every screen refresh, even at low frame rates.
final class CatView: NSView {
    weak var pet: CatViewDelegate?
    private let device = MTLCreateSystemDefaultDevice()!
    private let queue: MTLCommandQueue
    private let renderer: SKRenderer
    private let sprite = SKSpriteNode()
    private let canvas = CAMetalLayer()
    private var shown: (Anim, Int, Bool)?
    private(set) var framesDrawn = 0
    private var textures: [Anim: [SKTexture]] = [:]

    override init(frame: NSRect) {
        queue = device.makeCommandQueue()!
        renderer = SKRenderer(device: device)
        super.init(frame: frame)
        canvas.device = device
        canvas.pixelFormat = .bgra8Unorm
        canvas.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        canvas.isOpaque = false
        canvas.magnificationFilter = .nearest
        layer = canvas
        wantsLayer = true

        let stage = SKScene(size: CGSize(width: Grid.width, height: Grid.height))
        stage.backgroundColor = .clear
        sprite.size = stage.size
        sprite.position = CGPoint(x: stage.size.width / 2, y: stage.size.height / 2)
        stage.addChild(sprite)
        renderer.scene = stage
        registerForDraggedTypes([.fileURL])
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Redraws the sprites for this size: one sprite pixel is one point, and one drawable pixel. The
    /// compositor then scales it to the display without smoothing.
    func use(scale: CGFloat) {
        guard scale != drawnScale else { return }
        drawnScale = scale
        shown = nil
        for (a, c) in Sprites.render(detail: scale) {
            textures[a] = c.frames.map { let t = SKTexture(cgImage: $0.image); t.filteringMode = .nearest; return t }
        }
        canvas.drawableSize = CGSize(width: CGFloat(Grid.width) * scale, height: CGFloat(Grid.height) * scale)
    }
    private var drawnScale: CGFloat = 0

    func show(_ a: Anim, _ frame: Int, right: Bool) {
        if let s = shown, s == (a, frame, right) { return }
        sprite.texture = textures[a]![frame]
        sprite.xScale = right ? 1 : -1
        guard let drawable = canvas.nextDrawable(), let buffer = queue.makeCommandBuffer() else { return } // retried next tick
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        renderer.update(atTime: CACurrentMediaTime())
        renderer.render(withViewport: CGRect(origin: .zero, size: canvas.drawableSize), commandBuffer: buffer, renderPassDescriptor: pass)
        buffer.present(drawable)
        buffer.commit()
        framesDrawn += 1
        shown = (a, frame, right)
    }

    // MARK: Option-drag. Only reached while the panel accepts mouse events.

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { if event.modifierFlags.contains(.option) { pet?.catPressed() } }
    override func mouseDragged(with event: NSEvent) { pet?.catDragged() }
    override func mouseUp(with event: NSEvent) { pet?.catReleased() }

    // MARK: Feeding

    private func urls(_ info: NSDraggingInfo) -> [URL] {
        info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
    }
    private func point(_ info: NSDraggingInfo) -> CGPoint { window!.convertPoint(toScreen: info.draggingLocation) }
    override func draggingEntered(_ info: NSDraggingInfo) -> NSDragOperation { draggingUpdated(info) }
    override func draggingUpdated(_ info: NSDraggingInfo) -> NSDragOperation {
        guard pet?.snackHovering(urls(info), at: point(info)) == true else { return [] }
        return info.draggingSourceOperationMask.contains(.generic) ? .generic : .copy
    }
    override func draggingExited(_ info: NSDraggingInfo?) { pet?.snackLeft() }
    override func draggingEnded(_ info: NSDraggingInfo) { pet?.snackLeft() }
    override func performDragOperation(_ info: NSDraggingInfo) -> Bool { pet?.snackDropped(urls(info), at: point(info)) ?? false }
}
