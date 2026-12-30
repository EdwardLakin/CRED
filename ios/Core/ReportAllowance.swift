import Foundation

struct ReportAllowance: Decodable, Identifiable {
    let userID: UUID
    let organizationID: UUID
    let plan: String
    let freeReportsUsed: Int
    let freeReportLimit: Int
    let preview: Bool
    var id: UUID { userID }

    func matches(user: UUID, organization: UUID) -> Bool {
        userID == user && organizationID == organization &&
        freeReportLimit > 0 && (0...freeReportLimit).contains(freeReportsUsed)
    }
}

