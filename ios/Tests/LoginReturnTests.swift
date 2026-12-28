import Foundation
import XCTest
@testable import InspectionCore

final class LoginReturnTests: XCTestCase {
    func testDashboardRedirectsOnly() {
        let site = URL(string: "https://cred.profixiq.com")!
        for path in ["/dashboard", "/dashboard?plan=solo", "/dashboard/sessions"] {
            XCTAssertTrue(LoginReturn.shouldVerify(URL(string: site.absoluteString + path), site: site))
        }
        XCTAssertFalse(LoginReturn.shouldVerify(nil, site: site))
        for path in ["/sign-in?next=/dashboard", "/reset-password", "/onboarding", "/dashboard-other"] {
            XCTAssertFalse(LoginReturn.shouldVerify(URL(string: site.absoluteString + path), site: site))
        }
        for origin in ["http://cred.profixiq.com", "https://cred.profixiq.com.example.org",
                       "https://cred.profixiq.com:9000", "https://user@cred.profixiq.com"] {
            XCTAssertFalse(LoginReturn.shouldVerify(URL(string: origin + "/dashboard"), site: site))
        }
    }
}
