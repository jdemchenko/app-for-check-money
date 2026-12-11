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

/// Hands the smoothed tilt to `content` while on screen; `.zero` with Reduce Motion or
/// without sensors (simulator), so the light rests at its default spot.
struct MetalTiltReader<Content: View>: View {
    @ViewBuilder let content: (CGSize) -> Content

    @Environment(\.metalTilt) private var motion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MetalTiltObserver(motion: motion, frozen: reduceMotion, content: content)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onAppear { motion.acquire() }
            .onDisappear { motion.release() }
    }
}

/// Only this view observes the 30 Hz feed, so the rest of the screen never re-renders on tilt.
private struct MetalTiltObserver<Content: View>: View {
    @ObservedObject var motion: MetalTiltMotion
    let frozen: Bool
    let content: (CGSize) -> Content

    var body: some View {
        content(frozen ? .zero : motion.tilt)
    }
}

/// Where the light comes from: top-left at rest, swinging with roll and pitch.
enum MetalLight {
    static func angle(_ tilt: CGSize) -> Angle {
        .degrees(225 + Double(tilt.width) * 50 - Double(tilt.height) * 25)
    }
}

/// Thin rim light along the contour of a metal plate: a bright arc on the edge facing the
/// light and a faint one opposite, both sliding with tilt. Nothing is drawn inside the surface.
struct MetalRimLight<S: Shape>: View {
    let shape: S
    var intensity: Double
    var lineWidth: CGFloat = 1.5

    var body: some View {
        MetalTiltReader { tilt in
            shape
                .stroke(
                    AngularGradient(
                        stops: MetalRimStops.make(intensity: intensity),
                        center: .center,
                        angle: MetalLight.angle(tilt)
                    ),
                    lineWidth: lineWidth
                )
                .clipShape(shape)
        }
    }
}

/// Chrome sheen for the round mic plate: two opposite conic lobes (spun-metal look) and a soft
/// hotspot, rotating with roll and drifting with pitch.
struct MetalConicSheen: View {
    var intensity: Double

    private static let warm = Color(red: 1.0, green: 0.9, blue: 0.78)
    private static let cool = Color(red: 0.78, green: 0.88, blue: 1.0)

    var body: some View {
        MetalTiltReader { tilt in
            ZStack {
                Circle().fill(AngularGradient(
                    stops: Self.lobes(intensity: intensity),
                    center: .center,
                    angle: .degrees(-35 + Double(tilt.width) * 55)
                ))
                Circle().fill(EllipticalGradient(
                    colors: [Color.white.opacity(intensity * 0.55), Color.clear],
                    center: UnitPoint(
                        x: 0.38 - tilt.width * 0.22,
                        y: 0.3 - tilt.height * 0.22
                    ),
                    startRadiusFraction: 0,
                    endRadiusFraction: 0.42
                ))
                .blendMode(.plusLighter)
            }
            .clipShape(Circle())
        }
    }

    private static func lobes(intensity: Double) -> [Gradient.Stop] {
        var stops: [Gradient.Stop] = [.init(color: .clear, location: 0)]
        for c in [0.25, 0.75] {
            stops += [
                .init(color: .clear, location: c - 0.11),
                .init(color: warm.opacity(intensity * 0.18), location: c - 0.05),
                .init(color: Color.white.opacity(intensity * 0.45), location: c - 0.009),
                .init(color: Color.white.opacity(intensity), location: c),
                .init(color: Color.white.opacity(intensity * 0.45), location: c + 0.009),
                .init(color: cool.opacity(intensity * 0.18), location: c + 0.05),
                .init(color: .clear, location: c + 0.11),
            ]
        }
        return stops + [.init(color: .clear, location: 1)]
    }
}

enum MetalRimStops {
    /// Main lobe centred on 0/1 (the gradient's `angle`), faint counter-lobe at 0.5.
    static func make(intensity: Double) -> [Gradient.Stop] {
        let hot = Color.white.opacity(intensity)
        let soft = Color.white.opacity(intensity * 0.35)
        let back = Color.white.opacity(intensity * 0.25)
        return [
            .init(color: hot, location: 0),
            .init(color: soft, location: 0.05),
            .init(color: .clear, location: 0.14),
            .init(color: .clear, location: 0.4),
            .init(color: back, location: 0.5),
            .init(color: .clear, location: 0.6),
            .init(color: .clear, location: 0.86),
            .init(color: soft, location: 0.95),
            .init(color: hot, location: 1),
        ]
    }
}
