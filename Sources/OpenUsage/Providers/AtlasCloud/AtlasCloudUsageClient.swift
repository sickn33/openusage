import Foundation

struct AtlasCloudUsageClient: Sendable {
    var http: any HTTPClient
    var apiKey: String

    func balance() async throws -> MetricLine? {
        let response = try await get("balance")
        // Team members can read their own usage even without permission to read the team's balance.
        if response.statusCode == 403, case .requestFailed(403) = ProviderError.failed(response) { return nil }
        try ProviderError.requireSuccess(response, kind: .atlascloud)
        return try AtlasCloudUsageMapper.balance(response.body)
    }

    func modelUsage(from start: Date, until end: Date) async throws -> [AtlasCloudUsageMapper.Bucket<AtlasCloudUsageMapper.UsageResult>] {
        try await buckets("model-usage", from: start, until: end)
    }

    func modelCosts(from start: Date, until end: Date) async throws -> [AtlasCloudUsageMapper.Bucket<AtlasCloudUsageMapper.CostResult>] {
        try await buckets("model-costs", from: start, until: end)
    }

    private func buckets<Row: Decodable>(_ endpoint: String, from start: Date, until end: Date) async throws
        -> [AtlasCloudUsageMapper.Bucket<Row>] {
        let filters = [
            URLQueryItem(name: "start_date", value: AtlasCloudUsageMapper.dayString(start)),
            URLQueryItem(name: "end_date", value: AtlasCloudUsageMapper.dayString(end)),
            URLQueryItem(name: "scope", value: "self"),
            URLQueryItem(name: "group_by[]", value: "model"),
            URLQueryItem(name: "limit", value: "1000"),
        ]
        var buckets: [AtlasCloudUsageMapper.Bucket<Row>] = []
        var seen: Set<String> = []
        var cursor: String?
        for _ in 0..<50 {
            var query = filters
            if let cursor { query.append(URLQueryItem(name: "page", value: cursor)) }
            let response = try await get(endpoint, query: query)
            if response.statusCode == 403, case .requestFailed(403) = ProviderError.failed(response) {
                throw ProviderError.unavailable("This Atlas Cloud key does not have permission to read model billing.")
            }
            try ProviderError.requireSuccess(response, kind: .atlascloud)
            let page = try AtlasCloudUsageMapper.page(response.body, row: Row.self)
            buckets.append(contentsOf: page.data)
            if !page.hasMore { return buckets }
            guard let next = page.nextPage, !next.isEmpty, seen.insert(next).inserted else {
                throw ProviderError.invalidResponse
            }
            cursor = next
        }
        throw ProviderError.invalidResponse
    }

    private func get(_ endpoint: String, query: [URLQueryItem] = []) async throws -> HTTPResponse {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "api.atlascloud.ai"
        url.path = "/public/v1/\(endpoint)"
        if !query.isEmpty {
            url.queryItems = query
            // A literal plus in an opaque cursor must survive form-style query decoding.
            url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let requestURL = url.url else { throw ProviderError.invalidResponse }
        return try await LoginHTTP.get(requestURL, bearerToken: apiKey, using: http, headers: ["Accept": "application/json"])
    }
}
