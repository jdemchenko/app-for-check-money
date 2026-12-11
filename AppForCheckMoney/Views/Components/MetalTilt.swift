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

/// Tilt-driven specular for metal: a soft hotspot plus an anisotropic streak that slide
/// against the tilt. Static at the rest spot with Reduce Motion or without sensors.
struct MetalTiltSheen<S: Shape>: View {
    let shape: S
    /// Hotspot position when the phone is held as at start (unit coordinates).
    var rest: UnitPoint = UnitPoint(x: 0.35, y: 0.3)
    /// How far the hotspot travels at full tilt (unit coordinates).
    var travel: CGFloat = 0.3
    var intensity: Double
    var radius: CGFloat = 0.55
    /// Angle of the brushing streak at rest; tilt swings it a little.
    var streakAngle: Double = 90

    @Environment(\.metalTilt) private var motion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MetalTiltSheenLayer(
            motion: motion,
            shape: shape,
            rest: rest,
            travel: travel,
            intensity: intensity,
            radius: radius,
            streakAngle: streakAngle,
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
    let rest: UnitPoint
    let travel: CGFloat
    let intensity: Double
    let radius: CGFloat
    let streakAngle: Double
    let frozen: Bool

    var body: some View {
        let tilt = frozen ? .zero : motion.tilt
        let center = UnitPoint(
            x: rest.x - tilt.width * travel,
            y: rest.y - tilt.height * travel
        )
        let angle = Angle.degrees(streakAngle + Double(tilt.width) * 18)
        let streakShift = 0.5 - tilt.width * 0.35
        let hot = Color.white.opacity(intensity)
        let streak = Color.white.opacity(intensity * 0.55)
        ZStack {
            shape.fill(EllipticalGradient(
                colors: [hot, hot.opacity(0.35), Color.clear],
                center: center,
                startRadiusFraction: 0,
                endRadiusFraction: radius
            ))
            shape.fill(AngularGradient(
                stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .clear, location: max(0, streakShift - 0.12)),
                    .init(color: streak, location: streakShift),
                    .init(color: .clear, location: min(1, streakShift + 0.12)),
                    .init(color: .clear, location: 1),
                ],
                center: center,
                angle: angle
            ))
            .blendMode(.plusLighter)
            .opacity(0.6)
        }
        .clipShape(shape)
    }
}
