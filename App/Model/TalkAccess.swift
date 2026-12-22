import Foundation
import LanguageCore
import Network
import Observation
import TalkKit
#if compiler(>=6.4)
import FoundationModels
#endif

/// Whether the learner can talk about a text (HANDOFF.md 3.12). Talk runs only on Apple's cloud model, which
/// needs iOS or macOS 27, a device with Apple Intelligence and a connection.
@MainActor @Observable final class TalkAccess {
    enum Status {
        /// This device can't run it, so the app doesn't mention it.
        case absent
        case offline
        /// The device could run it, but the system isn't ready, such as with Apple Intelligence turned off.
        case notReady
        case ready
    }

    /// What the device allows, whatever the connection. The system doesn't say when it changes, so `refresh`
    /// reads it again.
    private var device = Status.absent
    private var isOnline = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            Task { @MainActor in self?.isOnline = online }
        }
        monitor.start(queue: DispatchQueue(label: "TalkAccess"))
        refresh()
    }

    var status: Status { device != .absent && !isOnline ? .offline : device }

    /// Call it when the app comes back, since the learner may have turned Apple Intelligence on or off.
    func refresh() { device = Self.device() }

    private static func device() -> Status {
        #if DEBUG
        if UITestLaunch.talk { return .ready }
        // Other UI tests expect the same screens on every simulator.
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") { return .absent }
        #endif
        #if compiler(>=6.4)
        if #available(iOS 27.0, macOS 27.0, *) {
            switch PrivateCloudComputeLanguageModel().availability {
            case .available: return .ready
            case .unavailable(.deviceNotEligible): return .absent
            case .unavailable: return .notReady
            }
        }
        #endif
        return .absent
    }

    /// The model a conversation runs on; nil where Talk is absent.
    var model: (any TalkModel)? {
        #if DEBUG
        if UITestLaunch.talk { return ScriptedTalkModel() }
        #endif
        #if compiler(>=6.4)
        if #available(iOS 27.0, macOS 27.0, *) { return CloudTalkModel() }
        #endif
        return nil
    }
}

// Only Xcode 27 (Swift 6.4) has the cloud model. Built with an older one, the app has no Talk.
#if compiler(>=6.4)
/// Apple's cloud model, which each request starts a session of its own with.
@available(iOS 27.0, macOS 27.0, *)
private struct CloudTalkModel: TalkModel {
    // The model fills in the fields in this order. The instructions say what goes in each.
    @Generable struct Reply {
        let meaning: String
        let concern: Bool
        let needsHelp: Bool
        let point: String
        let reply: String
    }

    @Generable struct Correction {
        let meaning: String
        let corrected: String
    }

    @Generable struct Judgment {
        let sameMeaning: Bool
        let correctAndNatural: Bool
    }

    func reply(instructions: String, prompt: String) async throws -> TalkReply {
        let r = try await fill(Reply.self, instructions, prompt)
        return TalkReply(meaning: r.meaning, concern: r.concern, needsHelp: r.needsHelp, point: r.point, reply: r.reply)
    }

    func correct(instructions: String, prompt: String) async throws -> TalkTip.Correction {
        let c = try await fill(Correction.self, instructions, prompt)
        return TalkTip.Correction(meaning: c.meaning, corrected: c.corrected)
    }

    func judge(instructions: String, prompt: String) async throws -> TalkTip.Judgment {
        let j = try await fill(Judgment.self, instructions, prompt)
        return TalkTip.Judgment(sameMeaning: j.sameMeaning, correctAndNatural: j.correctAndNatural)
    }

    private func fill<Content: Generable>(_ type: Content.Type, _ instructions: String, _ prompt: String) async throws -> Content {
        let session = LanguageModelSession(model: PrivateCloudComputeLanguageModel()) { instructions }
        do {
            return try await session.respond(to: prompt, generating: type).content
        } catch {
            throw Self.failure(error)
        }
    }

    private static func failure(_ error: any Error) -> TalkFailure {
        if let error = error as? PrivateCloudComputeLanguageModel.Error {
            return switch error {
            case .quotaLimitReached: .limitReached
            case .networkFailure: .offline
            default: .other
            }
        }
        if let error = error as? LanguageModelError {
            return switch error {
            case .refusal, .guardrailViolation: .refused
            default: .other
            }
        }
        return error is URLError ? .offline : .other
    }
}
#endif

#if DEBUG
/// Stands in for the cloud model with `-uiTalk`, for UI tests, screenshots and trying the screen without
/// Apple's entitlement: it asks the topic's questions in order, and corrects "ho andato".
private struct ScriptedTalkModel: TalkModel {
    func reply(instructions: String, prompt: String) async throws -> TalkReply {
        try await Task.sleep(for: .milliseconds(300))
        let point = prompt.components(separatedBy: "POINTS LEFT\n").dropFirst().first?
            .split(separator: "\n").first.map(String.init) ?? ""
        guard let colon = point.firstIndex(of: ":") else {
            // No points: it's the end, or a request for help, which gets the last question again.
            let question = prompt.components(separatedBy: "\n").last { $0.hasPrefix("You: ") }?.dropFirst(5)
            let isTheEnd = prompt.contains("This is the end")
            return TalkReply(meaning: "", needsHelp: !isTheEnd, point: "", reply: isTheEnd ? "Ciao!" : String(question ?? ""))
        }
        let line = point[point.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        return TalkReply(meaning: "", needsHelp: false, point: String(point[..<colon]), reply: line)
    }

    func correct(instructions: String, prompt: String) async throws -> TalkTip.Correction {
        let said = prompt.components(separatedBy: "\n").last ?? ""
        return TalkTip.Correction(meaning: "", corrected: said.replacingOccurrences(of: "ho andato", with: "sono andato"))
    }

    func judge(instructions: String, prompt: String) async throws -> TalkTip.Judgment {
        TalkTip.Judgment(sameMeaning: true, correctAndNatural: true)
    }
}
#endif
