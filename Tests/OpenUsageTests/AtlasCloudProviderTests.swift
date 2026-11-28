import Foundation
import XCTest
@testable import OpenUsage

@MainActor
final class AtlasCloudProviderTests: XCTestCase {
    func testAddAccountCatalogStillContainsEveryUpstreamProvider() throws {
        let upstream: [ProviderKind] = [
            .claude, .codex, .cursor, .amp, .antigravity, .copilot, .devin, .grok,
            .muse, .ollama, .opencodeGo, .openrouter, .zai,
        ]
        let choices = AddAccountChoice.all.compactMap { choice -> ProviderKind? in
            guard case .provider(let kind) = choice else { return nil }
            return kind
        }
        XCTAssertEqual(choices, upstream + [.atlascloud])
        let method = try XCTUnwrap(ProviderKind.atlascloud.authMethods.first)
        XCTAssertTrue(ProviderLoginCatalog.login(for: .atlascloud, method: method, organization: "", domain: .github) is APIKeyLogin)
    }

    func testNativeSignInRefreshAndDashboardKeepAtlasSeparateFromChatGPT() async throws {
        let vault = InMemoryCredentialVault()
        let store = AccountStore(defaults: isolatedDefaults(), vault: vault)
        let codex = store.add(kind: .codex, label: "Personal", credential: .oauth(OAuthTokens(accessToken: "fixture")))
        let http = RoutingHTTPClient(handler: Self.billing)
        let flow = AddAccountFlow(store: store, openURL: { _ in }) { kind, _, _, _ in
            APIKeyLogin(kind: kind, http: http)
        }
        flow.choose(.atlascloud)
        flow.accountName = "Models"
        flow.apiKey = "  apikey-fixture  "
        flow.addKey()
        try await waitUntil { flow.isFinished || flow.errorMessage != nil }
        XCTAssertNil(flow.errorMessage)
        let atlas = try XCTUnwrap(store.accounts.last)
        XCTAssertEqual(store.accounts.map(\.kind), [.codex, .atlascloud])
        XCTAssertEqual(atlas.label, "Models")
        XCTAssertEqual(try vault.load(atlas.id), .apiKey("apikey-fixture"))
        XCTAssertEqual(try vault.load(codex.id), .oauth(OAuthTokens(accessToken: "fixture")))

        let now = try XCTUnwrap(OpenUsageISO8601.date(from: "2026-05-02T23:55:00Z"))
        let runtime = AccountProviderRuntime(account: atlas, vault: vault, http: http, now: { now })
        let snapshot = try await runtime.refresh().get()
        XCTAssertEqual(snapshot.providerID, atlas.cardID)
        XCTAssertNotEqual(snapshot.providerID, codex.cardID)
        XCTAssertEqual(snapshot.lines.map(\.label), ["Balance", "Today", "Yesterday", "Last 30 Days", "Requests"])
        let today = try XCTUnwrap(snapshot.usageBreakdowns?["today"])
        XCTAssertEqual(today.totals[.spend] ?? -1, 0.24, accuracy: 0.000001)
        XCTAssertEqual(today.totals[.tokens], 15_000)
        XCTAssertEqual(today.totals[.requests], 12)
        XCTAssertEqual(today.models(by: .tokens).first?.name, "deepseek-ai/deepseek")
        XCTAssertEqual(today.models(by: .cost).first?.dollars ?? -1, 0.24, accuracy: 0.000001)
        let history = try XCTUnwrap(snapshot.usageBreakdowns?["last30"])
        XCTAssertEqual(history.totals[.spend] ?? -1, 0.34, accuracy: 0.000001)
        XCTAssertEqual(history.totals[.tokens], 15_000, "a media row can have requests without tokens")
        XCTAssertEqual(history.totals[.requests], 13)
        XCTAssertEqual(history.models(by: .cost).map(\.name), ["deepseek-ai/deepseek", "example/image"])

        let codexProvider = AccountProviderRuntime.provider(for: codex)
        let codexRuntime = StubRuntime(
            provider: codexProvider,
            descriptors: AccountProviderRuntime.widgetDescriptors(for: codex),
            snapshot: ProviderSnapshot(provider: codexProvider, plan: nil, lines: [.percent("Session", 15)])
        )
        let runtimes: [any ProviderRuntime] = [codexRuntime, runtime]
        let dashboard = WidgetDataStore.forTesting(runtimes, defaults: isolatedDefaults())
        let layout = LayoutStore(registry: .from(runtimes), defaults: isolatedDefaults())
        await dashboard.refreshAll()
        XCTAssertEqual(dashboard.accounts(in: layout.displayGroups).map(\.provider.kind), [.codex, .atlascloud])
        let balance = try XCTUnwrap(runtime.widgetDescriptors.first { $0.key == "balance" })
        XCTAssertTrue(layout.setMetric(balance.id, pinned: true))
        XCTAssertEqual(dashboard.data(for: balance).values.first?.number, 125.5)
        let board = dashboard.priorityBoard(in: layout.displayGroups, pinned: layout.state.priorityPinIDs, now: now)
        XCTAssertEqual(board.pinned.map(\.line.descriptor.kindScopedKey), ["atlascloud.balance"])
        let menuBar = MenuBarContentBuilder.build(board: board, limit: .upToOne, alwaysShows: true)
        XCTAssertEqual(menuBar.items.first?.provider.kind, .atlascloud)
        XCTAssertEqual(menuBar.items.first?.value, "$126")

        XCTAssertTrue(http.requests.allSatisfy {
            $0.url.host() == "api.atlascloud.ai" && $0.method == "GET" && $0.headers["Authorization"] == "Bearer apikey-fixture"
        })
        let fixedDateQueries = http.requests.filter { Self.query("end_date", $0) == "2026-05-03" }
        XCTAssertEqual(fixedDateQueries.count, 6, "two refreshes, each with two usage pages and one cost page")
        XCTAssertTrue(fixedDateQueries.allSatisfy {
            Self.query("start_date", $0) == "2026-04-03" && Self.query("scope", $0) == "self" && Self.query("group_by[]", $0) == "model"
        })
        let cursorRequests = fixedDateQueries.filter { Self.query("page", $0) != nil }
        XCTAssertEqual(cursorRequests.map { Self.query("page", $0) }, ["opaque+&=", "opaque+&="])
        XCTAssertTrue(cursorRequests.allSatisfy { $0.url.absoluteString.contains("opaque%2B") })
    }

    func testEmptyHistoryAndRestrictedBalance() async throws {
        let http = RoutingHTTPClient { request in
            request.url.path() == "/public/v1/balance" ? .json("{}", status: 403) : .json(Self.page())
        }
        let snapshot = try await runtime(http).readSnapshot(using: .apiKey("apikey-fixture"))
        XCTAssertFalse(snapshot.lines.contains { $0.label == "Balance" })
        XCTAssertTrue(try XCTUnwrap(snapshot.notice).contains("Account balance requires billing permission"))
        let today = try XCTUnwrap(snapshot.usageBreakdowns?["today"])
        XCTAssertEqual(today.totals[.spend], 0)
        XCTAssertEqual(today.totals[.requests], 0)
        XCTAssertNil(today.totals[.tokens])
        XCTAssertTrue(today.isEmpty)
    }

    func testInvalidCurrencyAndWrongScopeAreRejected() throws {
        XCTAssertThrowsError(try AtlasCloudUsageMapper.balance(Data(Self.balance.replacingOccurrences(of: "usd", with: "eur").utf8))) {
            XCTAssertEqual($0 as? ProviderError, .invalidResponse)
        }
        let wrongScope = Self.page().replacingOccurrences(of: #""self""#, with: #""account""#)
        XCTAssertThrowsError(try AtlasCloudUsageMapper.page(Data(wrongScope.utf8), row: AtlasCloudUsageMapper.UsageResult.self)) {
            XCTAssertEqual($0 as? ProviderError, .invalidResponse)
        }
    }

    func testRuntimeSurfacesAuthRateLimitAndRepeatedCursor() async {
        let rejected = RoutingHTTPClient { _ in .json("{}", status: 401) }
        await assertError(rejected, .keyRejected("Atlas Cloud rejected the API key."))
        let invalidKey = RoutingHTTPClient { _ in .json(Self.balance) }
        await assertError(invalidKey, .keyRejected("Enter an Atlas Cloud model API key beginning with apikey-."), key: "management")
        XCTAssertTrue(invalidKey.requests.isEmpty)
        let limited = RoutingHTTPClient { _ in HTTPResponse(statusCode: 429, headers: ["retry-after": "30"], body: Data()) }
        await assertError(limited, .rateLimited(retryAfter: 30))
        let looping = RoutingHTTPClient { request in
            request.url.path() == "/public/v1/balance" ? .json(Self.balance) : .json(Self.page(next: "repeat"))
        }
        await assertError(looping, .invalidResponse)
    }

    private func runtime(_ http: RoutingHTTPClient) -> AccountProviderRuntime {
        AccountProviderRuntime(account: Account(kind: .atlascloud, label: "Atlas"), vault: InMemoryCredentialVault(), http: http)
    }

    private func assertError(_ http: RoutingHTTPClient, _ expected: ProviderError, key: String = "apikey-fixture") async {
        do {
            _ = try await runtime(http).readSnapshot(using: .apiKey(key))
            XCTFail("Expected a provider error")
        } catch {
            XCTAssertEqual(error as? ProviderError, expected)
        }
    }

    private nonisolated static func query(_ name: String, _ request: HTTPRequest) -> String? {
        URLComponents(url: request.url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    private nonisolated static func billing(_ request: HTTPRequest) -> HTTPResponse {
        let day = "2026-05-02"
        let yesterday = "2026-05-01"
        let isFixedDate = query("end_date", request) == "2026-05-03"
        switch request.url.path() {
        case "/public/v1/balance":
            return .json(balance)
        case "/public/v1/model-usage" where isFixedDate && query("page", request) == nil:
            return .json(page(buckets: """
            {"date":"\(day)","results":[{"model":{"id":"deepseek-ai/deepseek"},"usage":{"requests":12,"tokens":{"total":15000}}}]}
            """, next: "opaque+&="))
        case "/public/v1/model-usage" where isFixedDate:
            return .json(page(buckets: """
            {"date":"\(yesterday)","results":[{"model":{"id":"example/image"},"usage":{"requests":1,"tokens":null}}]}
            """))
        case "/public/v1/model-costs" where isFixedDate:
            return .json(page(buckets: """
            {"date":"\(day)","results":[{"model":{"id":"deepseek-ai/deepseek"},"amount":{"value":"0.240000","currency":"usd"}}]},
            {"date":"\(yesterday)","results":[{"model":{"id":"example/image"},"amount":{"value":"0.100000","currency":"usd"}}]}
            """))
        case "/public/v1/model-usage", "/public/v1/model-costs":
            return .json(page())
        default:
            return .json("{}", status: 404)
        }
    }

    private nonisolated static let balance = """
    {"object":"balance","scope":"account","available":{"value":"125.500000","currency":"usd"}}
    """

    private nonisolated static func page(buckets: String = "", next: String? = nil) -> String {
        let cursor = next.map { "\"\($0)\"" } ?? "null"
        return """
        {"object":"list","scope":"self","data":[\(buckets)],"has_more":\(next != nil),"next_page":\(cursor)}
        """
    }
}
