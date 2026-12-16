import Domain
import Foundation
import Testing

struct DateDisplayTests {
    // 6 de diciembre de 2026, 15:04 UTC.
    private let date = Date(timeIntervalSince1970: 1_796_569_440)

    @Test func showsDayMonthYear() {
        #expect(date.displayDate(timeZone: .gmt) == "06/12/2026")
    }

    @Test func showsTheTimeIn24Hours() {
        #expect(date.displayDateTime(timeZone: .gmt) == "06/12/2026 15:04")
    }
}
