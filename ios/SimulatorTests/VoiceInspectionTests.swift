import Foundation
import XCTest
import UIKit
import PDFKit
import AVFoundation

final class VoiceInspectionTests: XCTestCase {
    private let archive = Archive(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    override func tearDown() { try? FileManager.default.removeItem(at: archive.directory) }

    private func image(_ color: UIColor) throws -> Data {
        let bitmap = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 210)).image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 320, height: 210))
        }
        return try XCTUnwrap(bitmap.jpegData(compressionQuality: 0.9))
    }

    func testClipPDFAndRevision() async throws {
        try archive.write([])
        var job = Inspection(asset: "Roof", customer: "", inspector: "Pat")
        // One second of solid blue H.264 at 320x240, generated with ffmpeg.
        let source = archive.directory.appendingPathComponent("test.mp4")
        let fixture = """
        AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAPubW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAAD6AAAA+gA
        AQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
        AAAAAAAAAAAAAgAAAxl0cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAABAAAAAAAAA+gAAAAAAAAAAAAAAAAAAAAAAAEA
        AAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAUAAAADwAAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAAAPo
        AAAIAAABAAAAAAKRbWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAAA8AAAAPABVxAAAAAAALWhkbHIAAAAAAAAAAHZpZGUA
        AAAAAAAAAAAAAABWaWRlb0hhbmRsZXIAAAACPG1pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACRkaW5mAAAAHGRyZWYA
        AAAAAAAAAQAAAAx1cmwgAAAAAQAAAfxzdGJsAAAAwHN0c2QAAAAAAAAAAQAAALBhdmMxAAAAAAAAAAEAAAAAAAAAAAAA
        AAAAAAAAAUAA8ABIAAAASAAAAAAAAAABFUxhdmM2MS4xOS4xMDEgbGlieDI2NAAAAAAAAAAAAAAAGP//AAAANmF2Y0MB
        ZAAM/+EAGWdkAAys2UFB+wEQAAADABAAAAMB4PFCmWABAAZo6+PLIsD9+PgAAAAAEHBhc3AAAAABAAAAAQAAABRidHJ0
        AAAAAAAAHvAAAAAAAAAAGHN0dHMAAAAAAAAAAQAAAA8AAAQAAAAAFHN0c3MAAAAAAAAAAQAAAAEAAACIY3R0cwAAAAAA
        AAAPAAAAAQAACAAAAAABAAAUAAAAAAEAAAgAAAAAAQAAAAAAAAABAAAEAAAAAAEAABQAAAAAAQAACAAAAAABAAAAAAAA
        AAEAAAQAAAAAAQAAFAAAAAABAAAIAAAAAAEAAAAAAAAAAQAABAAAAAABAAAMAAAAAAEAAAQAAAAAHHN0c2MAAAAAAAAA
        AQAAAAEAAAAPAAAAAQAAAFBzdHN6AAAAAAAAAAAAAAAPAAAC+AAAABEAAAAOAAAADgAAAA4AAAAXAAAAEAAAAA4AAAAO
        AAAAFwAAABAAAAAOAAAADgAAABcAAAAOAAAAFHN0Y28AAAAAAAAAAQAABB4AAABhdWR0YQAAAFltZXRhAAAAAAAAACFo
        ZGxyAAAAAAAAAABtZGlyYXBwbAAAAAAAAAAAAAAAACxpbHN0AAAAJKl0b28AAAAcZGF0YQAAAAEAAAAATGF2ZjYxLjcu
        MTAzAAAACGZyZWUAAAPmbWRhdAAAAq4GBf//qtxF6b3m2Ui3lizYINkj7u94MjY0IC0gY29yZSAxNjQgcjMxMDggMzFl
        MTlmOSAtIEguMjY0L01QRUctNCBBVkMgY29kZWMgLSBDb3B5bGVmdCAyMDAzLTIwMjMgLSBodHRwOi8vd3d3LnZpZGVv
        bGFuLm9yZy94MjY0Lmh0bWwgLSBvcHRpb25zOiBjYWJhYz0xIHJlZj0zIGRlYmxvY2s9MTowOjAgYW5hbHlzZT0weDM6
        MHgxMTMgbWU9aGV4IHN1Ym1lPTcgcHN5PTEgcHN5X3JkPTEuMDA6MC4wMCBtaXhlZF9yZWY9MSBtZV9yYW5nZT0xNiBj
        aHJvbWFfbWU9MSB0cmVsbGlzPTEgOHg4ZGN0PTEgY3FtPTAgZGVhZHpvbmU9MjEsMTEgZmFzdF9wc2tpcD0xIGNocm9t
        YV9xcF9vZmZzZXQ9LTIgdGhyZWFkcz03IGxvb2thaGVhZF90aHJlYWRzPTEgc2xpY2VkX3RocmVhZHM9MCBucj0wIGRl
        Y2ltYXRlPTEgaW50ZXJsYWNlZD0wIGJsdXJheV9jb21wYXQ9MCBjb25zdHJhaW5lZF9pbnRyYT0wIGJmcmFtZXM9MyBi
        X3B5cmFtaWQ9MiBiX2FkYXB0PTEgYl9iaWFzPTAgZGlyZWN0PTEgd2VpZ2h0Yj0xIG9wZW5fZ29wPTAgd2VpZ2h0cD0y
        IGtleWludD0yNTAga2V5aW50X21pbj0xNSBzY2VuZWN1dD00MCBpbnRyYV9yZWZyZXNoPTAgcmNfbG9va2FoZWFkPTQw
        IHJjPWNyZiBtYnRyZWU9MSBjcmY9MjMuMCBxY29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0
        aW89MS40MCBhcT0xOjEuMDAAgAAAAEJliIQAEP/+5sD5lloh44BQh2uGTrSLlJeKTDK3g+nEAy5DQ8ufAAJ6lOvcXEQi
        xXC2AiwAAB0Q2ICtlMlm8WEk5nEAAAANQZokbEP//qmWAABvwAAAAApBnkJ4hv8AAFBBAAAACgGeYXRC/wAAg4AAAAAK
        AZ5jakL/AACDgQAAABNBmmhJqEFomUwIf//+qZYAAG/BAAAADEGehkURLDf/AABQQQAAAAoBnqV0Qv8AAIOBAAAACgGe
        p2pC/wAAg4AAAAATQZqsSahBbJlMCG///qeEAADegAAAAAxBnspFFSw3/wAAUEEAAAAKAZ7pdEL/AACDgAAAAAoBnutq
        Qv8AAIOAAAAAE0Ga7kmoQWyZTBRML//+jLAAA2sAAAAKAZ8NakL/AACDgQ==
        """
        try XCTUnwrap(Data(base64Encoded: fixture, options: .ignoreUnknownCharacters)).write(to: source)
        let clip = try await ClipCodec.compress(source, into: archive)
        XCTAssertNotNil(UIImage(contentsOfFile: archive.poster(clip.id).path))
        job.save(Finding(videos: [clip]))
        let signed = try XCTUnwrap(job.approvedCopy(inspector: "Pat", ink: image(.black), confirmed: true))
        let data = try Report.render(signed, draft: false, archive: archive)
        let pdf = try XCTUnwrap(PDFDocument(data: data))
        let links = (0..<pdf.pageCount).flatMap { pdf.page(at: $0)?.annotations ?? [] }
        XCTAssertTrue(links.contains { $0.url == clip.playback || ($0.action as? PDFActionURL)?.url == clip.playback })
        let copy = try archive.revision(of: signed)
        let cloned = try XCTUnwrap(copy.findings.first?.clips.first)
        XCTAssertNotEqual(cloned.playback, clip.playback)
        try archive.checkFiles(copy)
    }

    func testFailedStagingLeavesNoDetachedPhoto() throws {
        try archive.write([])
        var attempted: UUID?
        XCTAssertThrowsError(try VoiceWalkthrough.attach(image(.red), to: nil, archive: archive) { item in
            attempted = item.photoIDs.first
            throw CocoaError(.fileWriteOutOfSpace)
        })
        let id = try XCTUnwrap(attempted)
        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.photo(id).path))
    }

    // Test doubles are limited to transcript input, the shutter, and manual sign-off.
    private func walkthrough() throws -> [String] {
        let wake = AssistantWake("Riley", seconds: 10)
        var replies: [String] = []
        func hear(_ text: String, prompted: Bool = true) throws -> VoiceIntent {
            try XCTUnwrap(VoiceIntent.parse(text, prompted: prompted, wake: wake))
        }
        let start = "Hey Riley, start a new house inspection at 23 Heirloom Lane SE."
        XCTAssertNil(VoiceIntent.parse("Start a new house inspection", prompted: false, wake: wake))
        _ = try hear(start, prompted: false)
        var profile = try XCTUnwrap(AssetProfile.launch(start, wake: wake))
        let address = try XCTUnwrap(profile.fields["Address"])
        XCTAssertEqual(address, "23 Heirloom Lane SE")
        var setup = InspectionSetup()
        setup.asset = profile.kind.capitalized + " inspection"
        setup.inspector = "Test Inspector"
        var job = try XCTUnwrap(setup.makeInspection())
        job.profile = profile
        var jobs: [Inspection] = []
        try archive.insert(job, into: &jobs)
        replies.append(VoiceWalkthrough.coverPrompt(profile.kind, address))

        let answer = "Yes, let’s add a cover photo."
        _ = try hear(answer)
        XCTAssertTrue(VoiceWalkthrough.wantsCover(SpokenInspection.body(answer, wake: wake)))
        let cover = UUID()
        let coverData = try image(.blue)
        try coverData.write(to: archive.photo(cover))
        profile.cover = cover
        profile.pendingSetup = false
        jobs[0].profile = profile
        jobs[0].asset += " — " + address
        try archive.write(jobs)
        replies.append(VoiceWalkthrough.capturePrompt)

        let observation = "We’re in the kitchen. There’s damage to the lower cabinet beside the dishwasher."
        guard case let .located(room, words) = try hear(observation) else { throw CocoaError(.fileReadCorruptFile) }
        XCTAssertEqual(room, "the kitchen")
        var journal = VoiceJournal(inspectionID: job.id)
        journal.pending = VoiceWalkthrough.finding(in: jobs[0], area: room, words: words)
        try archive.writeVoiceJournal(journal)
        replies.append(VoiceWalkthrough.observationReply(room))

        XCTAssertEqual(try hear("Take a picture."), .photo)
        let evidence = try image(.orange)
        try VoiceWalkthrough.attach(evidence, to: journal.pending, archive: archive) { draft in
            journal.pending = draft
            try archive.writeVoiceJournal(journal)
        }
        replies.append(VoiceWalkthrough.photoReply)
        journal = try XCTUnwrap(archive.voiceJournal(job.id))
        let photo = try XCTUnwrap(journal.pending?.photoIDs.first)
        guard case let .append(extra) = try hear("Add a note that the cabinet needs replacement.") else {
            throw CocoaError(.fileReadCorruptFile)
        }
        journal.pending?.dictate(extra)
        try archive.writeVoiceJournal(journal)
        replies.append(VoiceWalkthrough.noteReply)
        XCTAssertEqual(try hear("Save that."), .confirm)
        try journal.confirm(in: jobs[0])
        try archive.writeVoiceJournal(journal)
        try archive.flushVoiceJournal(job.id, jobs: &jobs)
        try archive.flushVoiceJournal(job.id, jobs: &jobs)
        jobs = try archive.load()
        XCTAssertEqual(jobs.first?.findings.count, 1)
        replies.append("Item saved.")

        guard case let .area(basement) = try hear("Let’s move to the basement.") else { throw CocoaError(.fileReadCorruptFile) }
        replies.append("Area set to " + basement + ".")
        let finding = "There’s a crack in the foundation approximately three feet long."
        guard case let .new(crack) = try hear(finding) else { throw CocoaError(.fileReadCorruptFile) }
        journal = VoiceJournal(inspectionID: job.id)
        journal.pending = VoiceWalkthrough.finding(in: jobs[0], area: basement, words: crack)
        try archive.writeVoiceJournal(journal)
        replies.append(VoiceWalkthrough.observationReply(basement))
        XCTAssertEqual(try hear("Read back the findings."), .readAll)
        let read = VoiceWalkthrough.readback(jobs[0].findings, pending: journal.pending)
        for value in ["kitchen", "replacement", "dishwasher", "Unsaved draft", "basement", "three feet long"] {
            XCTAssertTrue(read.joined(separator: " ").contains(value), value)
        }
        replies += read
        XCTAssertEqual(try hear("Finish the inspection."), .finishCapture)
        XCTAssertNotNil(try archive.voiceJournal(job.id)?.pending)
        replies.append(VoiceWalkthrough.reviewPrompt)
        XCTAssertEqual(try hear("Save and review."), .saveAndReview)
        try journal.confirm(in: jobs[0])
        try archive.writeVoiceJournal(journal)
        try archive.flushVoiceJournal(job.id, jobs: &jobs)
        let reopened = try XCTUnwrap(archive.load().first)
        XCTAssertFalse(reopened.isApproved)
        XCTAssertNil(try archive.voiceJournal(job.id))
        XCTAssertEqual(reopened.findings.count, 2)
        XCTAssertEqual(reopened.profile?.cover, cover)
        XCTAssertEqual(reopened.findings.first?.photoIDs, [photo])
        XCTAssertEqual(reopened.findings.last?.photoIDs, [])
        XCTAssertEqual(try Data(contentsOf: archive.photo(photo)), evidence)
        XCTAssertEqual(try Data(contentsOf: archive.photo(cover)), coverData)
        try archive.checkFiles(reopened)

        let ink = try image(.black)
        let signed = try XCTUnwrap(reopened.approvedCopy(inspector: setup.inspector, ink: ink, confirmed: true))
        let file = try Report.export(signed, archive: archive, signing: true)
        defer { Report.discardExport(file) }
        let doc = try XCTUnwrap(PDFDocument(url: file))
        let text = try XCTUnwrap(doc.string).split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        for value in [address, "kitchen", "dishwasher", "cabinet needs replacement", "basement", "three feet long", "INSPECTOR APPROVAL"] {
            XCTAssertTrue(text.contains(value), "Missing " + value + " in " + text)
        }
        XCTAssertEqual(text.components(separatedBy: "dishwasher").count, 2)
        XCTAssertEqual(text.components(separatedBy: "three feet long").count, 2)
        let second = try Report.export(signed, archive: archive)
        defer { Report.discardExport(second) }
        XCTAssertEqual(try Data(contentsOf: file), try Data(contentsOf: second))
        print("WALKTHROUGH: two findings, two photos, signed PDF pages", doc.pageCount)
        return replies
    }

    func testWalkthroughWithVoiceA() async throws {
        let replies = try walkthrough()
        let renderer = VoiceARenderer(resources: Bundle(for: VoiceInspectionTests.self).resourceURL)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1))
        let start = Date()
        await renderer.prepare()
        print("VOICE-A warmup seconds", Date().timeIntervalSince(start))
        for (i, reply) in replies.enumerated() {
            let began = Date()
            let pcm = try await renderer.render(reply)
            XCTAssertTrue(pcm.allSatisfy { $0.isFinite && abs($0) <= 1 })
            let rms = sqrt(pcm.reduce(0.0) { $0 + Double($1 * $1) } / Double(pcm.count))
            XCTAssertGreaterThan(rms, 0.001)
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count)))
            buffer.frameLength = buffer.frameCapacity
            let channel = try XCTUnwrap(buffer.floatChannelData?[0])
            pcm.withUnsafeBufferPointer { source in
                if let base = source.baseAddress { channel.update(from: base, count: pcm.count) }
            }
            let url = archive.directory.appendingPathComponent("reply-\(i).wav")
            do { try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer) }
            let file = try AVAudioFile(forReading: url)
            XCTAssertEqual(file.length, Int64(pcm.count))
            print("VOICE-A:", i, "frames", file.length, "rms", rms, "seconds", Date().timeIntervalSince(began))
        }
    }
}

extension VoiceInspectionTests {
    func testWakeAudioAllowsSystemAlertsThroughReplyAndRestoresPreviousSetting() throws {
        let session = AVAudioSession.sharedInstance()
        let prior = session.allowHapticsAndSystemSoundsDuringRecording
        let category = session.category
        let mode = session.mode
        let options = session.categoryOptions
        defer {
            try? session.setCategory(category, mode: mode, options: options)
            try? session.setAllowHapticsAndSystemSoundsDuringRecording(prior)
        }
        var audio = VoiceAudioSession()
        try session.setCategory(.playAndRecord, mode: .default)
        for initial in [false, true] {
            try session.setAllowHapticsAndSystemSoundsDuringRecording(initial)
            for speaking in [false, true, false] {
                try audio.configure(session, listening: true, speaking: speaking)
                XCTAssertTrue(session.allowHapticsAndSystemSoundsDuringRecording)
                XCTAssertTrue(session.categoryOptions.contains(.mixWithOthers))
                XCTAssertEqual(session.categoryOptions.contains(.duckOthers), speaking)
            }
            audio.restore(session)
            XCTAssertEqual(session.allowHapticsAndSystemSoundsDuringRecording, initial)
            try audio.configure(session, listening: false)
            XCTAssertEqual(session.allowHapticsAndSystemSoundsDuringRecording, initial)
        }
    }
}
