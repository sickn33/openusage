import Foundation

enum AtlasCloudUsageMapper {
    struct Page<Row: Decodable>: Decodable {
        let object: String
        let scope: String
        let data: [Bucket<Row>]
        let hasMore: Bool
        let nextPage: String?
    }

    struct Bucket<Row: Decodable>: Decodable {
        let date: String
        let results: [Row]
    }

    struct Model: Decodable {
        let id: String
    }

    struct UsageResult: Decodable {
        struct Usage: Decodable {
            struct Tokens: Decodable {
                let total: Int64
            }

            let requests: Int64
            let tokens: Tokens?
        }

        let model: Model
        let usage: Usage
    }

    struct CostResult: Decodable {
        let model: Model
        let amount: Money
    }

    struct Money: Decodable {
        let value: String
        let currency: String

        func dollars() throws -> Double {
            guard currency == "usd", value.wholeMatch(of: #/-?[0-9]+\.[0-9]{6}/#) != nil,
                  let amount = Double(value), amount.isFinite else { throw ProviderError.invalidResponse }
            return amount
        }
    }

    private struct Balance: Decodable {
        let object: String
        let scope: String
        let available: Money
    }

    static let utc: Calendar = {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    static func dayString(_ date: Date) -> String {
        date.formatted(.iso8601.year().month().day())
    }

    static func balance(_ body: Data) throws -> MetricLine {
        let response = try decode(Balance.self, body)
        guard response.object == "balance", response.scope == "account" else { throw ProviderError.invalidResponse }
        return .values(label: "Balance", values: [MetricValue(number: try response.available.dollars(), kind: .dollars)])
    }

    static func page<Row: Decodable>(_ body: Data, row: Row.Type) throws -> Page<Row> {
        let page = try decode(Page<Row>.self, body)
        guard page.object == "list", page.scope == "self" else { throw ProviderError.invalidResponse }
        return page
    }

    static func history(
        usage: [Bucket<UsageResult>], costs: [Bucket<CostResult>], days: [Date], now: Date
    ) throws -> UsageHistory {
        // Read the same UTC window from both endpoints. A completed query with no activity reports zero
        // requests and spend, while token counts are only present for models that report them.
        var models = Dictionary(uniqueKeysWithValues: days.map { (dayString($0), [String: UsageTotals]()) })
        for bucket in usage {
            guard var day = models[bucket.date] else { throw ProviderError.invalidResponse }
            for row in bucket.results {
                guard !row.model.id.isEmpty, row.usage.requests >= 0, (row.usage.tokens?.total ?? 0) >= 0 else {
                    throw ProviderError.invalidResponse
                }
                var totals = UsageTotals(values: [.requests: Double(row.usage.requests)])
                totals.values[.tokens] = row.usage.tokens.map { Double($0.total) }
                day[row.model.id] = day[row.model.id, default: UsageTotals()].adding(totals)
            }
            models[bucket.date] = day
        }
        for bucket in costs {
            guard var day = models[bucket.date] else { throw ProviderError.invalidResponse }
            for row in bucket.results {
                guard !row.model.id.isEmpty else { throw ProviderError.invalidResponse }
                let totals = UsageTotals(values: [.spend: try row.amount.dollars()])
                day[row.model.id] = day[row.model.id, default: UsageTotals()].adding(totals)
            }
            models[bucket.date] = day
        }
        let historyDays = days.map { day in
            let byModel = models[dayString(day)] ?? [:]
            let totals = byModel.values.reduce(UsageTotals.zero([.requests, .spend])) { $0.adding($1) }
            return (day, UsageDay(totals: totals, byModel: byModel))
        }
        return UsageHistory(calendar: utc, asOf: now, days: Dictionary(uniqueKeysWithValues: historyDays))
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ body: Data) throws -> T {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let value = try? decoder.decode(type, from: body) else { throw ProviderError.invalidResponse }
        return value
    }
}
