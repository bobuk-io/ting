// Poppa: fullscreen confetti over every screen or the one under the pointer, on every Space, click-through.
// Two bursts from the bottom corners: a fast pop, air drag slows the pieces, then they flutter down.
// It ends once every piece has fallen off the bottom; a burst still going after a minute fades out.
import TingCore
import AppKit
import BobukUI
import QuartzCore

@MainActor
final class PoppaShow {
    private static let fadeTime: CGFloat = 1.2
    private static let limit: CGFloat = 60

    private let presentsWindow: Bool
    /// True while a burst is in the air.
    private(set) var isFiring = false
    private var scenes: [(window: NSWindow, burst: PoppaBurst)] = []
    private var timer: Timer?
    private var start: CFTimeInterval = 0
    private var last: CFTimeInterval = 0

    /// `presentsWindow` false: keeps its state but shows no window (tests).
    init(presentsWindow: Bool) {
        self.presentsWindow = presentsWindow
    }

    /// Starts a burst; one already running is replaced.
    func fire(_ settings: PoppaSettings) {
        stop()
        isFiring = true
        guard presentsWindow else { return }
        let screens = settings.screens == .all ? NSScreen.screens : Screens.underPointer.map { [$0] } ?? []
        scenes = screens.map { Self.scene(for: $0, settings: settings) }
        scenes.forEach { $0.window.orderFrontRegardless() }
        start = CACurrentMediaTime()
        last = start
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        isFiring = false
        timer?.invalidate()
        timer = nil
        scenes.forEach { $0.window.orderOut(nil) }
        scenes = []
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - last, 1.0 / 30))
        last = now
        let elapsed = CGFloat(now - start)
        guard elapsed < Self.limit, scenes.contains(where: { !$0.burst.isDone }) else { return stop() }
        let alpha = Float(min(1, max(0, (Self.limit - elapsed) / Self.fadeTime)))
        scenes.forEach { $0.burst.step(dt: dt, elapsed: elapsed, alpha: alpha) }
    }

    private static func scene(for screen: NSScreen, settings: PoppaSettings) -> (window: NSWindow, burst: PoppaBurst) {
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = true
        window.isReleasedWhenClosed = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        window.setFrame(screen.frame, display: false)

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        window.contentView = view
        return (window, PoppaBurst(root: view.layer!, size: screen.frame.size, settings: settings))
    }
}

private func random(_ range: ClosedRange<CGFloat>) -> CGFloat { CGFloat.random(in: range) }

@MainActor
private final class PoppaBurst {
    private struct Piece {
        let layer: CALayer
        var position: CGPoint
        var velocity: CGVector
        let drag: CGFloat
        var angle: CGFloat
        let spin: CGFloat
        var flip: CGFloat
        let flipSpeed: CGFloat
        let swayPhase: CGFloat
        let swaySpeed: CGFloat
    }

    private let gravity: CGFloat
    private let scale: CGFloat
    private var pieces: [Piece] = []

    init(root: CALayer, size: CGSize, settings: PoppaSettings) {
        gravity = CGFloat(settings.gravity)
        let colors = settings.rgb.map { CGColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1) }
        let emoji = settings.pieceEmoji
        let scale = CGFloat(settings.size)
        self.scale = scale
        let make: () -> CALayer = {
            // Each toned picture is drawn once and cached.
            guard let pick = emoji.randomElement(),
                  let image = PoppaPieces.image(settings.skinTone.apply(to: pick), size: scale) else {
                return PoppaPieces.layer(settings.shape, color: colors.randomElement()!)
            }
            return PoppaPieces.layer(image)
        }
        let spread = CGFloat(settings.spread) * .pi / 180
        // Each cannon aims at the middle of the top edge, so the two bursts fill most of the screen.
        let target = CGVector(dx: size.width * 0.5, dy: size.height * 1.05)
        let aim = atan2(target.dy, target.dx)
        let reach = hypot(target.dx, target.dy)
        for (origin, aim) in [(CGPoint.zero, aim), (CGPoint(x: size.width, y: 0), .pi - aim)] {
            for _ in 0..<settings.pieces {
                let direction = aim + random(-spread / 2...spread / 2)
                pieces.append(Self.piece(make(), in: root, at: origin, aim: direction, reach: reach))
            }
        }
    }

    /// Done once every piece is below the screen and falling.
    var isDone: Bool { pieces.allSatisfy { $0.position.y < -30 && $0.velocity.dy < 0 } }

    private static func piece(_ layer: CALayer, in root: CALayer, at origin: CGPoint, aim direction: CGFloat,
                              reach: CGFloat) -> Piece {
        layer.position = origin
        root.addSublayer(layer)

        let drag = random(1.6...2.6)
        // Distance before drag stops a piece is about speed / drag: 45–125% of the reach.
        let speed = reach * random(0.45...1.25) * drag
        return Piece(
            layer: layer, position: origin,
            velocity: CGVector(dx: cos(direction) * speed, dy: sin(direction) * speed),
            drag: drag, angle: random(0...(2 * .pi)), spin: random(-6...6),
            flip: random(0...(2 * .pi)), flipSpeed: random(4...10),
            swayPhase: random(0...(2 * .pi)), swaySpeed: random(2...4))
    }

    func step(dt: CGFloat, elapsed: CGFloat, alpha: Float) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for i in pieces.indices {
            var p = pieces[i]
            p.velocity.dx -= p.velocity.dx * p.drag * dt
            p.velocity.dy -= (gravity + p.velocity.dy * p.drag) * dt
            // Sway once the pop is over, as paper does in the air.
            let sway = sin(elapsed * p.swaySpeed + p.swayPhase) * 60 * min(1, elapsed / 1.2)
            p.position.x += (p.velocity.dx + sway) * dt
            p.position.y += p.velocity.dy * dt
            p.angle += p.spin * dt
            p.flip += p.flipSpeed * dt
            p.layer.position = p.position
            p.layer.transform = CATransform3DScale(CATransform3DMakeRotation(p.angle, 0, 0, 1), scale, cos(p.flip) * scale, 1)
            p.layer.opacity = alpha
            pieces[i] = p
        }
        CATransaction.commit()
    }
}
