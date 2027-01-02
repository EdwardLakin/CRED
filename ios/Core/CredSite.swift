import Foundation

enum CredSite {
    static let host = "credinspections.com"
    static let origin = URL(string: "https://" + host)!

    // WebKit may store first-party cookies with a leading dot. Never forward
    // cookies from the previous domain to the new account session.
    static func acceptsCookieDomain(_ domain: String) -> Bool {
        domain == host || domain == "." + host
    }
}
