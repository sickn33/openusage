import XCTest
@testable import OpenUsage

final class LeaflowTests: XCTestCase {
    func testRemainingIncludesReservationsAndIsNotTheCap() throws {
        let id = UUID()
        func read(_ remaining: String, currency: String = "USD", key: UUID? = nil) throws -> ProviderUsage {
            let body = """
            {"id":"\(key ?? id)","budget":{"currency":"\(currency)","currency_mismatch":false,
             "total":{"limit":"100","spent":"12","reserved":"1.75","remaining":\(remaining)}}}
            """
            return try LeaflowGateway.parse(Data(body.utf8), id: id)
        }
        XCTAssertEqual(try read(#""86.25""#).lines, [.values(label: "Key Budget", values: [MetricValue(number: 86.25, kind: .dollars)])])
        XCTAssertThrowsError(try read("null"))
        XCTAssertThrowsError(try read(#""NaN""#))
        XCTAssertThrowsError(try read(#""100""#, currency: "EUR"))
        XCTAssertThrowsError(try read(#""100""#, key: UUID()))
    }
}
