import Foundation

extension AccountProviderRuntime {
    func refreshBF16(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .apiKey(let key) = credential else { throw ProviderError.invalidResponse }
        let response = try await http.get(URL(string: "https://api.bf16.ai/v1/me")!, bearer: key,
                                          headers: ["Accept": "application/json"])
        try ProviderError.requireSuccess(response, kind: .bf16)
        guard let account = try? JSONDecoder().decode(BF16Account.self, from: response.body),
              account.balance.isFinite else { throw ProviderError.invalidResponse }
        return ProviderUsage(lines: [
            .values(label: "Balance", values: [MetricValue(number: account.balance, kind: .dollars)])
        ])
    }
}

private struct BF16Account: Decodable {
    let balance: Double

    init(from decoder: Decoder) throws {
        let data = try decoder.container(keyedBy: CodingKeys.self)
        if let number = try? data.decode(Double.self, forKey: .balance) {
            balance = number
        } else {
            let text = try data.decode(String.self, forKey: .balance)
            guard let amount = Double(text) else { throw ProviderError.invalidResponse }
            balance = amount
        }
    }

    private enum CodingKeys: CodingKey { case balance }
}
