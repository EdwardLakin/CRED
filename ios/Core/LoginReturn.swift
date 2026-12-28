import Foundation

enum LoginReturn {
    // A URL change only triggers verification. The server supplies the workspace.
    static func shouldVerify(_ url: URL?, site: URL) -> Bool {
        guard let url, url.scheme == "https", url.host == site.host,
              url.port == site.port, url.user == nil, url.password == nil else { return false }
        return url.path == "/dashboard" || url.path.hasPrefix("/dashboard/")
    }
}
