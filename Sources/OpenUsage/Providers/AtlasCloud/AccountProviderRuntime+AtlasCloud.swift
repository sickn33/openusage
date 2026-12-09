import Foundation

extension AccountProviderRuntime {
    func refreshAtlasCloud(_ credential: AccountCredential) async throws -> ProviderUsage {
        guard case .apiKey(let apiKey) = credential else { throw ProviderError.invalidResponse }
        guard apiKey.hasPrefix("apikey-"), apiKey.count > "apikey-".count else {
            throw ProviderError.keyRejected("Enter an Atlas Cloud model API key beginning with apikey-.")
        }
        let client = AtlasCloudUsageClient(http: http, apiKey: apiKey)
        let asOf = now()
        let calendar = AtlasCloudUsageMapper.utc
        let days = UsageHistory.dayStarts(0..<30, now: asOf, calendar: calendar)
        guard let start = days.last, let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: asOf)) else {
            throw ProviderError.invalidResponse
        }
        async let balanceRead = client.balance()
        async let usageRead = client.modelUsage(from: start, until: end)
        async let costsRead = client.modelCosts(from: start, until: end)
        let (balance, usage, costs) = try await (balanceRead, usageRead, costsRead)
        let history = try AtlasCloudUsageMapper.history(usage: usage, costs: costs, days: days, now: asOf)
        let restrictedBalance: LocalizedStringResource = "This Atlas Cloud key can read model billing. Account balance requires billing permission."
        let notice = balance == nil ? restrictedBalance.english : nil
        if balance == nil {
            AppLog.warn(LogTag.plugin("atlascloud"), "\(account.cardID) lacks permission to read the account balance")
        }
        return ProviderUsage(lines: [balance].compactMap { $0 }, notice: notice, history: history)
    }
}
