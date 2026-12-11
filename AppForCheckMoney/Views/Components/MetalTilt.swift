import SwiftUI
import CoreMotion
import UIKit

/// One app-wide CoreMotion feed for metal sheen. Runs only while at least one sheen view is
/// on screen, the app is active, Reduce Motion is off and the device has motion sensors
/// (the simulator has none, so `tilt` stays `.zero` there and the sheen sits at its rest spot).
final class MetalTiltMotion: ObservableObject {
    static let shared = MetalTiltMotion()

    /// Smoothed tilt relative to how the phone was held when updates started; both axes −1…1.
    @Published private(set) var tilt: CGSize = .zero

    private let manager = CMMotionManager()
    private var clients = 0
    private var appActive = true
    private var baseline: (roll: Double, pitch: Double)?
    private var smoothed: CGSize = .zero
    private var observers: [NSObjectProtocol] = []

    private static let interval: TimeInterval = 1.0 / 30.0
    /// Radians of tilt that move the sheen across its full range.
    private static let range = 0.45
    private static let smoothing = 0.16
    /// Baseline slowly follows the hand so a new resting angle recentres the sheen.
    private static let baselineDrift = 0.004
    private static let publishStep = 0.003

    private init() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.appActive = false
            self?.refresh()
        })
        observers.append(center.addObserver(
            forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.appActive = true
            self?.refresh()
        })
        observers.append(center.addObserver(
            forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.refresh()
        })
    }

    func acquire() {
        clients += 1
        refresh()
    }

    func release() {
        clients = max(0, clients - 1)
        refresh()
    }

    private func refresh() {
        let wanted = clients > 0
            && appActive
            && !UIAccessibility.isReduceMotionEnabled
            && manager.isDeviceMotionAvailable
        if wanted, !manager.isDeviceMotionActive {
            baseline = nil
            manager.deviceMotionUpdateInterval = Self.interval
            manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let self, let motion else { return }
                self.ingest(motion.attitude)
            }
        } else if !wanted, manager.isDeviceMotionActive {
            manager.stopDeviceMotionUpdates()
            baseline = nil
            smoothed = .zero
            withAnimation(.easeOut(duration: 0.4)) { tilt = .zero }
        }
    }

    private func ingest(_ attitude: CMAttitude) {
        guard var base = baseline else {
            baseline = (attitude.roll, attitude.pitch)
            return
        }
        base.roll += (attitude.roll - base.roll) * Self.baselineDrift
        base.pitch += (attitude.pitch - base.pitch) * Self.baselineDrift
        baseline = base

        let targetX = Self.clamp((attitude.roll - base.roll) / Self.range)
        let targetY = Self.clamp((attitude.pitch - base.pitch) / Self.range)
        smoothed.width += (targetX - smoothed.width) * Self.smoothing
        smoothed.height += (targetY - smoothed.height) * Self.smoothing

        if abs(smoothed.width - tilt.width) > Self.publishStep
            || abs(smoothed.height - tilt.height) > Self.publishStep {
            tilt = smoothed
        }
    }

    private static func clamp(_ value: Double) -> CGFloat {
        CGFloat(min(1, max(-1, value)))
    }
}

private struct MetalTiltKey: EnvironmentKey {
    static let defaultValue = MetalTiltMotion.shared
}

extension EnvironmentValues {
    var metalTilt: MetalTiltMotion {
        get { self[MetalTiltKey.self] }
        set { self[MetalTiltKey.self] = newValue }
    }
}

enum MetalSheenStyle {
    /// Straight-brushed plate: a near-vertical streak along the grain that slides with roll.
    case brushed
    /// Round plate: conic lobes, as on spun/radially finished metal, that rotate with roll.
    case conic
}

/// Tilt-driven anisotropic specular for metal: wide soft bloom + narrow bright peak, with a faint
/// warm/cool fringe at the flanks. Static at the rest spot with Reduce Motion or without sensors.
struct MetalTiltSheen<S: Shape>: View {
    let shape: S
    var style: MetalSheenStyle = .brushed
    var intensity: Double

    @Environment(\.metalTilt) private var motion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MetalTiltSheenLayer(
            motion: motion,
            shape: shape,
            style: style,
            intensity: intensity,
            frozen: reduceMotion
        )
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { motion.acquire() }
        .onDisappear { motion.release() }
    }
}

/// Only this layer observes the 30 Hz feed, so the rest of the screen never re-renders on tilt.
private struct MetalTiltSheenLayer<S: Shape>: View {
    @ObservedObject var motion: MetalTiltMotion
    let shape: S
    let style: MetalSheenStyle
    let intensity: Double
    let frozen: Bool

    var body: some View {
        let tilt = frozen ? CGSize.zero : motion.tilt
        Group {
            switch style {
            case .brushed: brushed(tilt)
            case .conic: conic(tilt)
            }
        }
        .clipShape(shape)
    }

    private func brushed(_ tilt: CGSize) -> some View {
        let center = 0.3 - Double(tilt.width) * 0.32
        let slope = 0.12 + Double(tilt.height) * 0.12
        let start = UnitPoint(x: 0, y: 0.5 + slope)
        let end = UnitPoint(x: 1, y: 0.5 - slope)
        let peakY = 0.42 - Double(tilt.height) * 0.3
        return ZStack {
            shape.fill(LinearGradient(
                stops: MetalSheenStops.band(center: center, wide: 0.26, intensity: intensity * 0.45, fringe: true),
                startPoint: start,
                endPoint: end
            ))
            shape.fill(LinearGradient(
                stops: MetalSheenStops.band(center: center, wide: 0.026, intensity: intensity, fringe: false),
                startPoint: start,
                endPoint: end
            ))
            .blendMode(.plusLighter)
        }
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .white.opacity(0.35), location: 0),
                    .init(color: .white, location: min(0.95, max(0.05, peakY))),
                    .init(color: .white.opacity(0.35), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }

    private func conic(_ tilt: CGSize) -> some View {
        let angle = Angle.degrees(-35 + Double(tilt.width) * 55)
        let hotspot = UnitPoint(
            x: 0.38 - tilt.width * 0.22,
            y: 0.3 - tilt.height * 0.22
        )
        let lobes = MetalSheenStops.lobes(intensity: intensity)
        return ZStack {
            shape.fill(AngularGradient(stops: lobes, center: .center, angle: angle))
            shape.fill(EllipticalGradient(
                colors: [Color.white.opacity(intensity * 0.55), Color.clear],
                center: hotspot,
                startRadiusFraction: 0,
                endRadiusFraction: 0.42
            ))
            .blendMode(.plusLighter)
        }
    }
}

enum MetalSheenStops {
    private static let warm = Color(red: 1.0, green: 0.9, blue: 0.78)
    private static let cool = Color(red: 0.78, green: 0.88, blue: 1.0)

    /// One highlight band centred at `center` (0…1), clamped and sorted for a gradient.
    static func band(center: Double, wide: Double, intensity: Double, fringe: Bool) -> [Gradient.Stop] {
        var raw: [(Double, Color)] = [
            (center - wide, .clear),
            (center, Color.white.opacity(intensity)),
            (center + wide, .clear),
        ]
        if fringe {
            raw.append((center - wide * 0.6, warm.opacity(intensity * 0.35)))
            raw.append((center + wide * 0.6, cool.opacity(intensity * 0.35)))
        }
        return sorted(raw, edges: .clear)
    }

    /// Two opposite conic lobes, each a soft bloom with a sharp core and tinted flanks.
    static func lobes(intensity: Double) -> [Gradient.Stop] {
        var raw: [(Double, Color)] = []
        for c in [0.25, 0.75] {
            raw += [
                (c - 0.11, .clear),
                (c - 0.05, warm.opacity(intensity * 0.18)),
                (c - 0.009, Color.white.opacity(intensity * 0.45)),
                (c, Color.white.opacity(intensity)),
                (c + 0.009, Color.white.opacity(intensity * 0.45)),
                (c + 0.05, cool.opacity(intensity * 0.18)),
                (c + 0.11, .clear),
            ]
        }
        return sorted(raw, edges: .clear)
    }

    private static func sorted(_ raw: [(Double, Color)], edges: Color) -> [Gradient.Stop] {
        let inside = raw
            .map { (min(1, max(0, $0.0)), $0.1) }
            .sorted { $0.0 < $1.0 }
            .map { Gradient.Stop(color: $0.1, location: $0.0) }
        return [Gradient.Stop(color: edges, location: 0)] + inside + [Gradient.Stop(color: edges, location: 1)]
    }
}
