import SwiftUI

/// Quiet form fields for monthly spend cap + remaining-threshold alerts.
struct AccountLimitFields: View {
    @Binding var enabled: Bool
    @Binding var amountText: String
    @Binding var usePresetThreshold: Bool
    @Binding var customThresholdText: String
    @Binding var countTransfers: Bool
    @Binding var alertsEnabled: Bool
    var currency: AppCurrency

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(L10n.string("limit.enable"), isOn: $enabled)
            if enabled {
                TextField(L10n.string("limit.amount"), text: $amountText)
                    .keyboardType(.decimalPad)
                Text(
                    String(
                        format: L10n.string("limit.amountHint"),
                        currency.code
                    )
                )
                .font(.caption2)
                .themeTertiary()

                Toggle(L10n.string("limit.alertEnable"), isOn: $alertsEnabled)
                if alertsEnabled {
                    // Segmented Picker cannot keep CheckMoneyBYN — use plain "Br" for BYN.
                    Picker(selection: $usePresetThreshold) {
                        Text(
                            String(
                                format: L10n.string("limit.thresholdPreset"),
                                MoneyFormat.plainCurrency(
                                    AccountLimitPrefs.defaultThreshold,
                                    code: currency
                                )
                            )
                        )
                        .tag(true)
                        L10n.text("limit.thresholdCustom").tag(false)
                    } label: {
                        L10n.text("limit.threshold")
                    }
                    .pickerStyle(.segmented)
                    if !usePresetThreshold {
                        TextField(L10n.string("limit.thresholdAmount"), text: $customThresholdText)
                            .keyboardType(.decimalPad)
                    }
                }

                Toggle(L10n.string("limit.countTransfers"), isOn: $countTransfers)
                L10n.text("limit.countTransfersHint")
                    .font(.caption2)
                    .themeTertiary()
            }
        }
    }

    func resolvedPrefs() -> AccountLimitPrefs? {
        Self.resolve(
            enabled: enabled,
            amountText: amountText,
            usePresetThreshold: usePresetThreshold,
            customThresholdText: customThresholdText,
            countTransfers: countTransfers,
            alertsEnabled: alertsEnabled
        )
    }

    static func resolve(
        enabled: Bool,
        amountText: String,
        usePresetThreshold: Bool,
        customThresholdText: String,
        countTransfers: Bool,
        alertsEnabled: Bool
    ) -> AccountLimitPrefs? {
        AccountLimitFieldCoding.resolve(
            enabled: enabled,
            amountText: amountText,
            usePresetThreshold: usePresetThreshold,
            customThresholdText: customThresholdText,
            countTransfers: countTransfers,
            alertsEnabled: alertsEnabled
        )
    }

    static func apply(
        prefs: AccountLimitPrefs?,
        enabled: inout Bool,
        amountText: inout String,
        usePresetThreshold: inout Bool,
        customThresholdText: inout String,
        countTransfers: inout Bool,
        alertsEnabled: inout Bool
    ) {
        AccountLimitFieldCoding.apply(
            prefs: prefs,
            enabled: &enabled,
            amountText: &amountText,
            usePresetThreshold: &usePresetThreshold,
            customThresholdText: &customThresholdText,
            countTransfers: &countTransfers,
            alertsEnabled: &alertsEnabled
        )
    }
}

enum AccountLimitFieldCoding {
    static func resolve(
        enabled: Bool,
        amountText: String,
        usePresetThreshold: Bool,
        customThresholdText: String,
        countTransfers: Bool,
        alertsEnabled: Bool
    ) -> AccountLimitPrefs? {
        guard enabled else { return nil }
        let amount = Double(amountText.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard amount > 0 else { return nil }
        let threshold: Double
        if usePresetThreshold {
            threshold = min(AccountLimitPrefs.defaultThreshold, amount)
        } else {
            threshold = Double(customThresholdText.replacingOccurrences(of: ",", with: ".")) ?? 0
        }
        return AccountLimitPrefs.make(
            amount: amount,
            alertThreshold: max(0, threshold),
            countTransfers: countTransfers,
            alertsEnabled: alertsEnabled
        )
    }

    static func apply(
        prefs: AccountLimitPrefs?,
        enabled: inout Bool,
        amountText: inout String,
        usePresetThreshold: inout Bool,
        customThresholdText: inout String,
        countTransfers: inout Bool,
        alertsEnabled: inout Bool
    ) {
        guard let prefs else {
            enabled = false
            amountText = ""
            usePresetThreshold = true
            customThresholdText = ""
            countTransfers = false
            alertsEnabled = true
            return
        }
        enabled = true
        amountText = String(format: "%g", prefs.amount)
        let preset = abs(prefs.alertThreshold - AccountLimitPrefs.defaultThreshold) < 0.001
            || abs(prefs.alertThreshold - min(AccountLimitPrefs.defaultThreshold, prefs.amount)) < 0.001
        usePresetThreshold = preset
        customThresholdText = preset ? "" : String(format: "%g", prefs.alertThreshold)
        countTransfers = prefs.countTransfers
        alertsEnabled = prefs.alertsEnabled
    }
}
