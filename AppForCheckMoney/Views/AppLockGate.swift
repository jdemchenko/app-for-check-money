import SwiftUI

struct AppLockGate: View {
    var onUnlocked: () -> Void

    @State private var busy = false
    @State private var failed = false

    var body: some View {
        ZStack {
            Color(.systemGroupedBackground)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                Text(L10n.string("app.name"))
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                Image(systemName: "lock.fill")
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(.primary)
                    .symbolRenderingMode(.hierarchical)
                    .padding(.top, 4)

                Text(L10n.string("lock.subtitle"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                if failed {
                    Text(L10n.string("lock.failed"))
                        .font(.caption)
                        .foregroundStyle(AppTheme.expense)
                        .multilineTextAlignment(.center)
                }

                GlassActionButton(
                    title: busy ? L10n.string("lock.unlocking") : AppLockService.biometryLabel,
                    systemImage: AppLockService.biometrySymbol
                ) {
                    Task { await unlock() }
                }
                .disabled(busy)
                .opacity(busy ? 0.6 : 1)
            }
            .padding(24)
            .frame(maxWidth: 340)
        }
        .task {
            await unlock()
        }
    }

    private func unlock() async {
        guard !busy else { return }
        busy = true
        failed = false
        let ok = await AppLockService.authenticate(reason: L10n.string("lock.reason"))
        busy = false
        if ok {
            onUnlocked()
        } else {
            failed = true
        }
    }
}
