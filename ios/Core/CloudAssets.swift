import Foundation

struct CloudDetails: Codable, Equatable {
    var inspector: String
    var profile: AssetProfile?
    init(_ job: Inspection) {
        inspector = job.inspector
        profile = job.profile
        // Camera prompts and consent for a VIN lookup belong to this device.
        profile?.queuedVIN = nil
        profile?.pendingSetup = false
    }
}
struct AssetBaseline: Codable, Equatable {
    let version: UUID
    let details: CloudDetails
}
enum AssetDirection { case keep, send, receive }

extension Inspection {
    var assetPending: Bool {
        guard let assetBaseline else { return profile != nil && profile?.pendingSetup != true }
        return CloudDetails(self) != assetBaseline.details
    }

    func assetDirection(version: UUID?, details: CloudDetails?) throws -> AssetDirection {
        guard (details == nil) == (version == nil) else { throw SyncFailure.conflict }
        if let details, details == CloudDetails(self) { return .keep }
        if assetBaseline?.version == version {
            if assetPending { return .send }
            if details == nil { return .keep }
            throw SyncFailure.conflict
        }
        guard version != nil, !assetPending, !isApproved, profile?.pendingSetup != true else {
            throw SyncFailure.conflict
        }
        return .receive
    }
}
