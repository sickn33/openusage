import Foundation

struct NeonLogin: ProviderLogin {
    let organization: String

    func login(prompt: @Sendable (LoginPrompt) async -> Void, pastedCode: AsyncStream<String>) async throws
        -> (label: String, credential: AccountCredential) {
        _ = try await NeonGateway.usage(organization)
        return (organization, .neonCLI)
    }
}

enum NeonGateway {
    private struct Balance: Decodable {
        let balanceCents: Int64
        enum CodingKeys: String, CodingKey { case balanceCents = "balance_cents" }
    }

    static func path(_ organization: String?) throws -> String {
        guard let organization, organization.count <= 128,
              organization.wholeMatch(of: #/org-[a-z0-9]+(?:-[a-z0-9]+)*/#) != nil else {
            throw ProviderError.unavailable("Enter the Neon organization ID starting with org-.")
        }
        return "/organizations/\(organization)/billing/aigw_credits/balance"
    }

    static func usage(_ organization: String?) async throws -> ProviderUsage {
        let route = try path(organization)
        try Task.checkCancellation()
        let data = try await Task.detached(priority: .utility) { try read(route) }.value
        try Task.checkCancellation()
        return try parse(data)
    }

    static func parse(_ data: Data) throws -> ProviderUsage {
        guard let balance = try? JSONDecoder().decode(Balance.self, from: data) else {
            throw ProviderError.invalidResponse
        }
        let value = MetricValue(number: Double(balance.balanceCents) / 100, kind: .dollars)
        return ProviderUsage(lines: [.values(label: "Balance", values: [value])])
    }

    // Only the CLI reads and renews its OAuth session. Never inherit NEON_API_KEY or a custom API host.
    private static func read(_ route: String) throws -> Data {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let root = home.appending(path: ".local/share/openusage-neon")
        let arguments = ["api", route, "--profile", "openusage", "--config-dir",
                         root.appending(path: "config").path, "--output", "json"]
        let failure = ProviderError.unavailable("Check the openusage Neon CLI profile and organization billing access.")
        return try BillingCLI.read(root: root, executable: "node_modules/.bin/neon", arguments: arguments, failure: failure)
    }
}
