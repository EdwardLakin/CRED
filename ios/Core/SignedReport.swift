import Foundation

struct SignedReceipt: Codable, Equatable {
    let id: UUID
    let revision: String
    let signer: String
    let signedAt: Int64
    let pdfHash: String
    let inkHash: String
    let pdfSize: Int
    let inkSize: Int
}

enum ApprovalTransfer: Equatable {
    case none, publish, restore(SignedReceipt)
}

extension Inspection {
    var approvalPending: Bool {
        guard isApproved, let id = signature?.copyID else { return false }
        return web?.approval?.id != id
    }

    func approvalTransfer(remote: WebSnapshot) throws -> ApprovalTransfer {
        guard remote.id == id, remote.title == asset, remote.customer == customer,
              remote.items.count == findings.count,
              zip(remote.items, webItems).allSatisfy({ $0.matches($1) }) else { throw SyncFailure.conflict }
        if let receipt = remote.approval, receipt.revision != remote.revision { throw SyncFailure.conflict }
        if isApproved {
            guard let local = signature?.copyID else { return .none }
            if remote.approval?.id == local { return .none }
            // A previously acknowledged approval may not be replayed on a new revision.
            if web?.approval?.id == local || (remote.approval != nil && remote.approval != web?.approval) {
                throw SyncFailure.conflict
            }
            guard remote.revision != nil else { throw SyncFailure.deployment }
            return .publish
        }
        if let approval = remote.approval {
            guard approval != web?.approval else { throw SyncFailure.conflict }
            return .restore(approval)
        }
        return .none
    }
}

extension Archive {
    func signedPDF(_ copyID: UUID) -> URL {
        directory.appendingPathComponent("signed-\(copyID.uuidString).pdf")
    }
}
