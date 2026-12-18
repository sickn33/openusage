import XCTest
@testable import OpenUsage

@MainActor
final class AllUsageVisibilityTests: XCTestCase {
    func testEveryMetricCanBeHiddenAndRestoredIndependently() {
        let defaults = isolatedDefaults()
        let providers = (ProviderKind.allCases + [.atlascloud]).map { Account(kind: $0, label: "Test").provider }
        let registry = WidgetRegistry(providers: providers, descriptors: providers.flatMap(\.widgetDescriptors))
        let layout = LayoutStore(registry: registry, defaults: defaults)
        let all = layout.displayGroups.flatMap(\.metrics).map(\.id)
        for id in all {
            layout.setAllUsage([id], shown: false)
            XCTAssertFalse(layout.shownInAllUsage(id))
            XCTAssertTrue(layout.isMetricShown(id))
            XCTAssertTrue(layout.undo())
            XCTAssertTrue(layout.shownInAllUsage(id))
        }
        let atlas = providers.first { $0.kind == .atlascloud }!
        let rows = atlas.widgetDescriptors.filter { $0.key != "balance" }.map(\.id)
        XCTAssertEqual(rows.count, 4)
        layout.setAllUsage(rows, shown: false)
        let restored = LayoutStore(registry: registry, defaults: defaults)
        XCTAssertEqual(restored.allUsageGroups.first { $0.id == atlas.id }?.metrics.map(\.key), ["balance"])
        XCTAssertEqual(restored.allUsageGroups.first { $0.id == providers.last?.id }?.metrics.count, 5)
        XCTAssertEqual(restored.displayGroups.flatMap(\.metrics).map(\.id), all)
        restored.setAllUsage(all, shown: false)
        XCTAssertTrue(restored.allUsageGroups.isEmpty)
        XCTAssertEqual(restored.orderedProviders().count, providers.count)
        restored.setAllUsage(all, shown: true)
        XCTAssertEqual(restored.allUsageGroups.flatMap(\.metrics).map(\.id), all)
    }

    func testEditingEndsOnBackAndTabChange() {
        let state = PopoverState()
        state.dashboardTab = .allUsage
        state.isEditingVisibility = true
        XCTAssertTrue(state.back())
        XCTAssertFalse(state.isEditingVisibility)
        state.isEditingVisibility = true
        state.dashboardTab = .priority
        XCTAssertFalse(state.isEditingVisibility)
    }
}
