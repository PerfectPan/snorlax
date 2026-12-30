import SnorlaxKit
import SwiftUI

/// Operational warning/error banners shared by Popover (`compact: true`) and Console (`compact: false`).
struct OperationalBannersView: View {
    @ObservedObject var model: MenuModel
    @ObservedObject var pricingRebuild: PricingRebuildModel
    let compact: Bool

    var body: some View {
        if let nodeHint = model.nodeHint {
            banner(icon: "exclamationmark.triangle.fill", tint: FieldMeterColor.accentCost) {
                if compact {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(nodeHint)
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                        retryButton
                    }
                } else {
                    HStack(spacing: 10) {
                        Text(nodeHint)
                            .font(FieldMeterFont.stampBold)
                            .foregroundStyle(FieldMeterColor.inkPrimary)
                        Spacer()
                        retryButton
                    }
                }
            }
        }

        if let loadError = model.loadError {
            banner(icon: "xmark.octagon.fill", tint: FieldMeterColor.accentCost) {
                Text(loadError)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }

        if let notice = model.pricingNotice {
            banner(icon: "exclamationmark.triangle.fill", tint: FieldMeterColor.accentCost) {
                if compact {
                    Text("Pricing changed. Rebuild to update existing costs.")
                        .font(FieldMeterFont.stampBold)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .help(notice)
                        .textSelection(.enabled)
                } else {
                    Text("Pricing changed. Rebuild to update existing costs. \(notice)")
                        .font(FieldMeterFont.stamp)
                        .foregroundStyle(FieldMeterColor.inkPrimary)
                        .textSelection(.enabled)
                }
            }
        }

        if let notice = pricingRebuild.notice {
            banner(icon: "info.circle.fill", tint: FieldMeterColor.signalGood) {
                Text(notice)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }

        if let refreshError = model.refreshError {
            banner(icon: "exclamationmark.circle.fill", tint: FieldMeterColor.accentCost) {
                Text(refreshError)
                    .font(FieldMeterFont.stamp)
                    .foregroundStyle(FieldMeterColor.inkPrimary)
                    .textSelection(.enabled)
            }
        }
    }

    private var retryButton: some View {
        Button(model.discoveringNode ? "Checking…" : "Try again") {
            model.retryNodeDiscovery()
        }
        .buttonStyle(
            FieldMeterCapButtonStyle(
                horizontalPadding: compact ? 11 : 10,
                verticalPadding: compact ? 5.5 : 4,
                expands: false
            )
        )
        .disabled(model.discoveringNode)
    }

    private func banner<Content: View>(
        icon: String,
        tint: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: compact ? .top : .center, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
                .padding(.top, compact ? 1 : 0)
            content()
            Spacer(minLength: 0)
        }
        .padding(.horizontal, FieldMeterGrid.cardInset)
        .padding(.vertical, 8)
        .fieldMeterPlate(background: compact ? FieldMeterColor.plateBg : nil)
    }
}

extension View {
    func pricingRebuildAlert(
        isPresented: Binding<Bool>,
        model: MenuModel,
        pricingRebuild: PricingRebuildModel
    ) -> some View {
        alert("Rebuild the last 180 days?", isPresented: isPresented) {
            Button("Cancel", role: .cancel) {}
            Button("Rebuild") {
                guard !model.refreshing else { return }
                Task { await pricingRebuild.rebuild() }
            }
        } message: {
            Text("This rescans logs still on this Mac from the last 180 days and recalculates their costs. Hours whose logs were deleted keep their recorded usage, while rescanned hours replace local totals (and synced totals on other devices if paired). This can take several minutes. Closing the menu does not stop it.")
        }
    }
}
