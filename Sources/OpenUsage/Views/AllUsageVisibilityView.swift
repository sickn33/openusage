import SwiftUI

struct AllUsageVisibilityView: View {
    @Environment(AppContainer.self) private var container
    @Environment(LayoutStore.self) private var layout

    var body: some View {
        VStack(alignment: .leading, spacing: PanelMetrics.sectionSpacing) {
            ForEach(layout.orderedProviders()) { provider in
                let metrics = layout.orderedSupportedMetrics(for: provider.id)
                if !metrics.isEmpty {
                    VStack(alignment: .leading, spacing: DashboardGrid.headerGap) {
                        HStack {
                            ProviderIcon(id: provider.icon, side: DashboardGrid.iconSize, inset: 0.04)
                            let name = container.hideFromScreenShare.isEnabled ? provider.fullName : provider.hidingEmail.fullName
                            Text(name).font(DashboardGrid.headerFont).lineLimit(1)
                            if let badge = provider.badge { Text(badge).font(.caption).foregroundStyle(.secondary) }
                            Spacer(minLength: 4)
                            let allShown = metrics.allSatisfy { layout.shownInAllUsage($0.id) }
                            Button {
                                layout.setAllUsage(metrics.map(\.id), shown: !allShown)
                            } label: {
                                if allShown { Text("Hide All") } else { Text("Show All") }
                            }
                            .buttonStyle(.borderless)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, DashboardGrid.cardPadding)
                        VStack(spacing: 0) {
                            ForEach(metrics) { metric in
                                AccountMetricRow(title: metric.title, isShown: Binding(
                                    get: { layout.shownInAllUsage(metric.id) },
                                    set: { layout.setAllUsage([metric.id], shown: $0) }
                                )) { EmptyView() }
                            }
                        }
                        .cardSurface()
                    }
                }
            }
        }
    }
}
