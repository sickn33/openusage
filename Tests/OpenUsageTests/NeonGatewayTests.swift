import Foundation
import XCTest
@testable import OpenUsage

@MainActor
final class NeonGatewayTests: XCTestCase {
    func testPrepaidCents() throws {
        for cents in [25000, 0, -123] {
            let data = Data(#"{"balance_cents":\#(cents),"as_of":"2026-12-17T18:33:26Z"}"#.utf8)
            let usage = try NeonGateway.parse(data)
            XCTAssertEqual(usage.lines, [.values(label: "Balance", values: [
                MetricValue(number: Double(cents) / 100, kind: .dollars)
            ])])
        }
        for body in ["{}", #"{"balance_cents":null}"#, #"{"balance_cents":true}"#, #"{"balance_cents":"1"}"#] {
            XCTAssertThrowsError(try NeonGateway.parse(Data(body.utf8)))
        }
    }

    func testOnlyOrganizationBalanceRoute() throws {
        XCTAssertEqual(try NeonGateway.path("org-test-123"), "/organizations/org-test-123/billing/aigw_credits/balance")
        for id in ["org-", "org-test/../keys", "--help", "org-foo?bar", "org-foo\n"] {
            XCTAssertThrowsError(try NeonGateway.path(id))
        }
    }

    func testOrganizationUsesDedicatedProfileWithoutStoringToken() async throws {
        let vault = InMemoryCredentialVault()
        let store = AccountStore(defaults: isolatedDefaults(), vault: vault)
        let flow = AddAccountFlow(store: store, openURL: { _ in })
        flow.choose(.neon)
        XCTAssertFalse(flow.canAddKey)
        flow.organization = "org-test-123"
        XCTAssertTrue(flow.canAddKey)
        let account = try store.add(kind: .neon, label: "Test", organization: flow.organization, credential: .neonCLI)
        XCTAssertEqual(account.authMethod, .neonCLI)
        XCTAssertEqual(account.provider.organizationBillingPage?.absoluteString, "https://console.neon.tech/app/org-test-123/billing")
        XCTAssertNil(try vault.load(account.id))
        let credential = try await AccountProviderRuntime(account: account, vault: vault).loadCredential()
        XCTAssertEqual(credential, .neonCLI)
        try store.remove(account.id)
        XCTAssertTrue(store.accounts.isEmpty)
    }
}
