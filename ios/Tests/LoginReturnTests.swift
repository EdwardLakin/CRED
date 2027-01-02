import Foundation
import XCTest
@testable import InspectionCore

final class LoginReturnTests: XCTestCase {
    func testFirstPartyDomain() {
        XCTAssertEqual(CredSite.origin.absoluteString, "https://credinspections.com")
        XCTAssertTrue(CredSite.acceptsCookieDomain("credinspections.com"))
        XCTAssertTrue(CredSite.acceptsCookieDomain(".credinspections.com"))
        for domain in ["cred.profixiq.com", ".profixiq.com", "credinspections.com.example.org"] {
            XCTAssertFalse(CredSite.acceptsCookieDomain(domain))
        }
        let clip = VideoClip()
        XCTAssertEqual(clip.playback.absoluteString, "https://credinspections.com/api/watch#\(clip.id.uuidString.lowercased())/\(clip.key.uuidString.lowercased())")
    }

    func testDashboardRedirectsOnly() {
        let site = URL(string: "https://credinspections.com")!
        for path in ["/dashboard", "/dashboard?plan=solo", "/dashboard/sessions"] {
            XCTAssertTrue(LoginReturn.shouldVerify(URL(string: site.absoluteString + path), site: site))
        }
        XCTAssertFalse(LoginReturn.shouldVerify(nil, site: site))
        for path in ["/sign-in?next=/dashboard", "/reset-password", "/onboarding", "/dashboard-other"] {
            XCTAssertFalse(LoginReturn.shouldVerify(URL(string: site.absoluteString + path), site: site))
        }
        for origin in ["http://credinspections.com", "https://credinspections.com.example.org",
                       "https://credinspections.com:9000", "https://user@credinspections.com"] {
            XCTAssertFalse(LoginReturn.shouldVerify(URL(string: origin + "/dashboard"), site: site))
        }
    }
}
