import Foundation

extension AccountProviderRuntime {
    func refreshBF16(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .apiKey(let key) = credential else { throw ProviderError.invalidResponse }
        let response = try await http.get(URL(string: "https://api.bf16.ai/v1/me")!, bearer: key,
                                          headers: ["Accept": "application/json"])
        try ProviderError.requireSuccess(response, kind: .bf16)
        guard let account = try? JSONDecoder().decode(BF16Account.self, from: response.body),
              account.balance.availableUSD.isFinite else { throw ProviderError.invalidResponse }
        return ProviderUsage(lines: [
            .values(label: "Balance", values: [MetricValue(number: account.balance.availableUSD, kind: .dollars)])
        ])
    }
}

private struct BF16Account: Decodable {
    let balance: Balance

    struct Balance: Decodable {
        let availableUSD: Double

        private enum CodingKeys: String, CodingKey {
            case availableUSD = "available_usd"
        }
    }
}
