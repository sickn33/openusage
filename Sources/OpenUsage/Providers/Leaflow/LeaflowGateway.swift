import Foundation

struct LeaflowLogin: ProviderLogin {
    let keyID: String

    func login(prompt: @Sendable (LoginPrompt) async -> Void, pastedCode: AsyncStream<String>) async throws
        -> (label: String, credential: AccountCredential) {
        _ = try await LeaflowGateway.usage(keyID)
        return ("Leaflow", .leaflowCLI)
    }
}

enum LeaflowGateway {
    private struct Key: Decodable {
        let id: UUID
        let budget: Budget?
        struct Budget: Decodable {
            let currency: String
            let currency_mismatch: Bool
            let total: Total
        }
        struct Total: Decodable { let remaining: String? }
    }

    static func usage(_ keyID: String?) async throws -> ProviderUsage {
        guard let keyID, let id = UUID(uuidString: keyID) else {
            throw ProviderError.unavailable("Enter the key ID from the Leaflow console URL. Keep the secret key private.")
        }
        try Task.checkCancellation()
        let data = try await Task.detached(priority: .utility) {
            let root = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".local/share/openusage-leaflow")
            return try BillingCLI.read(root: root, executable: "leaflow",
                arguments: ["canopy", "get-api-key", id.uuidString.lowercased(), "--config",
                            root.appending(path: "config.yaml").path, "-o", "json"],
                failure: .unavailable("Check the Leaflow CLI login, project and key ID."))
        }.value
        try Task.checkCancellation()
        return try parse(data, id: id)
    }

    static func parse(_ data: Data, id: UUID) throws -> ProviderUsage {
        guard let key = try? JSONDecoder().decode(Key.self, from: data), key.id == id else {
            throw ProviderError.invalidResponse
        }
        guard let budget = key.budget, !budget.currency_mismatch, budget.currency == "USD",
              let raw = budget.total.remaining else {
            throw ProviderError.unavailable("Leaflow did not report a remaining USD key budget.")
        }
        guard raw.wholeMatch(of: #/[0-9]+(?:\.[0-9]+)?/#) != nil,
              let value = Double(raw), value.isFinite else { throw ProviderError.invalidResponse }
        return ProviderUsage(lines: [.values(label: "Key Budget", values: [MetricValue(number: value, kind: .dollars)])])
    }
}
