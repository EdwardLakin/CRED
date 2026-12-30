import XCTest
@testable import InspectionCore

final class ReportAllowanceTests: XCTestCase {
    func testBalanceBoundToBothAccountAndWorkspace() throws {
        let user = UUID(), org = UUID()
        let json = """
        {"userID":"\(user)","organizationID":"\(org)","plan":"free","freeReportsUsed":3,"freeReportLimit":3,"preview":true}
        """
        let balance = try JSONDecoder().decode(ReportAllowance.self, from: Data(json.utf8))
        XCTAssertTrue(balance.matches(user: user, organization: org))
        XCTAssertFalse(balance.matches(user: UUID(), organization: org))
        XCTAssertFalse(balance.matches(user: user, organization: UUID()))
        XCTAssertThrowsError(try JSONDecoder().decode(ReportAllowance.self, from: Data("{}".utf8)))
    }
}
