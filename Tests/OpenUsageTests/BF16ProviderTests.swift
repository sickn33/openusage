import Foundation
import XCTest
@testable import OpenUsage

@MainActor
final class BF16ProviderTests: XCTestCase {
    func testBalanceRead() async throws {
        for amount in [12.5, 0.0, 50.12345678] {
            let http = RoutingHTTPClient { request in
                XCTAssertEqual(request.method, "GET")
                XCTAssertEqual(request.url.absoluteString, "https://api.bf16.ai/v1/me")
                XCTAssertEqual(request.headers["Authorization"], "Bearer fixture")
                return .json(#"{"balance":{"available_usd":\#(amount),"reserved_usd":5}}"#)
            }
            let account = Account(kind: .bf16, label: "Test")
            let vault = InMemoryCredentialVault()
            try vault.save(.apiKey("fixture"), for: account.id)
            let runtime = AccountProviderRuntime(account: account, vault: vault, http: http)
            let snapshot = try await runtime.refresh().get()
            XCTAssertEqual(snapshot.lines, [.values(label: "Balance", values: [MetricValue(number: amount, kind: .dollars)])])
        }
    }

    func testInvalidBalanceIsNotZero() async throws {
        for body in ["{}", #"{"balance":{"reserved_usd":1}}"#, #"{"balance":null}"#] {
            let http = RoutingHTTPClient { _ in .json(body) }
            let runtime = AccountProviderRuntime(account: Account(kind: .bf16, label: "Test"),
                                                  vault: InMemoryCredentialVault(), http: http)
            do {
                _ = try await runtime.refreshBF16(.apiKey("fixture"))
                XCTFail("Accepted invalid balance")
            } catch ProviderError.invalidResponse {}
        }
    }
}
