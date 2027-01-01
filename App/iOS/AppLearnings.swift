import Foundation
import Observation
import UIKit

/// Opt-in sharing for Brelsford Software apps: a short summary of each session, sent only if the
/// person turned sharing on, and only for sessions that start after they did. The same file is used in
/// every app, so keep it the same here as there.
///
/// What never goes in a summary: names, accounts, device ids, notes or anything typed, audio, location,
/// heart rate, breathing, movement, or the time of day. The service refuses anything it wasn't told to expect.
///
/// Each summary carries its own random receipt, kept only on this device, so the summaries can't be tied
/// to a person or to each other, and "delete what I shared" can still find them.
@MainActor
@Observable
final class AppLearnings {
    enum Option: Codable, Equatable {
        case one(String)
        case many([String])

        init(from decoder: Decoder) throws {
            let box = try decoder.singleValueContainer()
            if let list = try? box.decode([String].self) { self = .many(list) } else { self = .one(try box.decode(String.self)) }
        }

        func encode(to encoder: Encoder) throws {
            var box = encoder.singleValueContainer()
            switch self {
            case .one(let value): try box.encode(value)
            case .many(let list): try box.encode(list)
            }
        }
    }

    enum Outcome: String, Codable {
        case finished
        /// Carried on past the set end.
        case keptGoing = "kept-going"
        /// Ended by the person before the end.
        case stopped
        /// The app closed without the session ending: a crash, or the app was swiped away.
        case cutOff = "cut-off"
    }

    struct Summary: Codable, Equatable {
        var receipt: String
        var activity: String
        var result: Outcome
        var minutes: Int?
        var setMinutes: Int?
        var stoppedAt: String?
        var rating: Int?
        var options: [String: Option] = [:]
        /// This device's first summary this week, and the first of this activity this week. They let the
        /// totals count people without following anyone.
        var firstThisWeek = false
        var firstHereThisWeek = false
    }

    private struct Receipt: Codable, Equatable {
        var id: String
        var sent: Date
    }

    private struct Saved: Codable, Equatable {
        var sharing = false
        var offered = false
        var waiting: [Summary] = []
        var receipts: [Receipt] = []
        var toDelete: [String] = []
        var week = 0
        var seen: [String] = []
        /// The session going on now. It's saved as cut off until it ends, so a crash is noticed next time.
        var running: Summary?
    }

    private struct ShareBody: Encodable {
        var app: String
        var build: String
        var platform: String
        var summaries: [Summary]
    }

    private struct DeleteBody: Encodable {
        var app: String
        var receipts: [String]
    }

    /// Whether this app may ask and send at all. While false nothing is shown, kept or sent.
    let isOpen: Bool

    private var saved: Saved
    @ObservationIgnored private let app: String
    @ObservationIgnored private let endpoint: URL
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let now: () -> Date
    /// Posts JSON to a path and returns the HTTP status, or nil when it couldn't be sent.
    @ObservationIgnored private let post: (URL, Data) async -> Int?
    @ObservationIgnored private var isSyncing = false
    @ObservationIgnored private var syncAgain = false

    private static let keepReceipts: TimeInterval = 200 * 86400
    private static let maxWaiting = 50
    private static let maxDelete = 200
    private var key: String { "learnings." + app }

    init(app: String, isOpen: Bool,
         endpoint: URL = URL(string: "https://brelsfordsoftware.com/learn/v1")!,
         defaults: UserDefaults = .standard,
         now: @escaping () -> Date = { Date() },
         post: @escaping (URL, Data) async -> Int? = AppLearnings.send) {
        self.app = app
        self.isOpen = isOpen
        self.endpoint = endpoint
        self.defaults = defaults
        self.now = now
        self.post = post
        let data = defaults.data(forKey: "learnings." + app)
        self.saved = data.flatMap { try? JSONDecoder().decode(Saved.self, from: $0) } ?? Saved()
    }

    // MARK: - What the screens need

    var isSharing: Bool { isOpen && saved.sharing }
    /// Something was sent that can still be deleted.
    var hasShared: Bool { !saved.receipts.isEmpty }
    /// A delete is waiting to go through.
    var isDeleting: Bool { !saved.toDelete.isEmpty }
    /// Ask once, and never again after any answer.
    var shouldOffer: Bool { isOpen && !saved.offered && !saved.sharing }

    func markOffered() { change { $0.offered = true } }

    func setSharing(_ on: Bool) {
        guard isOpen else { return }
        change {
            $0.sharing = on
            $0.offered = true
            if !on {
                $0.waiting = []
                $0.running = nil
            }
        }
    }

    /// Stop sharing and delete everything this device has shared. If there's no connection, it's done
    /// as soon as there is one.
    func deleteShared() async {
        change {
            $0.sharing = false
            $0.waiting = []
            $0.running = nil
            $0.toDelete += $0.receipts.map(\.id)
            $0.receipts = []
        }
        await sync()
    }

    // MARK: - Around a session

    /// Call when a session starts. Does nothing unless sharing is on.
    func begin(_ activity: String, setMinutes: Int? = nil, options: [String: Option] = [:]) {
        guard isSharing else { return }
        change { $0.running = Summary(receipt: Self.newReceipt(), activity: activity, result: .cutOff, setMinutes: setMinutes, options: options) }
    }

    /// Call when the session is over but the person may still rate it.
    func ended(_ result: Outcome, minutes: Int, stoppedAt: String? = nil, options: [String: Option] = [:]) {
        change {
            $0.running?.result = result
            $0.running?.minutes = Self.clamp(minutes)
            $0.running?.stoppedAt = result == .stopped ? stoppedAt : nil
            for (name, value) in options { $0.running?.options[name] = value }
        }
    }

    /// Call when the session's last screen closes. Calling it twice does nothing the second time.
    func close(rating: Int? = nil) {
        change {
            guard var summary = $0.running else { return }
            $0.running = nil
            if let rating, (1...5).contains(rating) { summary.rating = rating }
            Self.queue(summary, into: &$0, week: Self.week(now()))
        }
        Task { await sync() }
    }

    /// Call at launch: notices a session that was cut off, and sends anything still waiting.
    func launch() async {
        if saved.running != nil { close() }
        await sync()
    }

    // MARK: - Sending

    /// Finish any waiting delete, then send what's waiting. One at a time, so a delete can never
    /// overtake the summary it's meant to remove.
    func sync() async {
        guard isOpen || isDeleting else { return }
        if isSyncing {
            syncAgain = true
            return
        }
        isSyncing = true
        repeat {
            syncAgain = false
            if await sendDeletes() { await sendWaiting() }
        } while syncAgain
        isSyncing = false
    }

    private func sendDeletes() async -> Bool {
        while !saved.toDelete.isEmpty {
            let some = Array(saved.toDelete.prefix(Self.maxDelete))
            guard let body = try? JSONEncoder().encode(DeleteBody(app: app, receipts: some)),
                  await post(endpoint.appendingPathComponent("delete"), body) == 200 else { return false }
            let gone = Set(some)
            change { $0.toDelete.removeAll { gone.contains($0) } }
        }
        return true
    }

    private func sendWaiting() async {
        guard isSharing, !saved.waiting.isEmpty else { return }
        let batch = saved.waiting
        // Keep the receipts before sending: if the reply is lost, a delete can still find these.
        let date = now()
        change { saved in
            saved.receipts.removeAll { date.timeIntervalSince($0.sent) > Self.keepReceipts }
            let known = Set(saved.receipts.map(\.id))
            saved.receipts += batch.filter { !known.contains($0.receipt) }.map { Receipt(id: $0.receipt, sent: date) }
        }
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        let platform = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        guard let body = try? JSONEncoder().encode(ShareBody(app: app, build: build, platform: platform, summaries: batch)) else { return }
        let status = await post(endpoint.appendingPathComponent("share"), body)
        // 200: stored. Other refusals will never be accepted, so drop it. Anything else: try again later.
        if let status, status == 200 || ((400..<500).contains(status) && status != 429) {
            let sent = Set(batch.map(\.receipt))
            change { $0.waiting.removeAll { sent.contains($0.receipt) } }
        }
    }

    private static func queue(_ summary: Summary, into saved: inout Saved, week: Int) {
        guard saved.sharing else { return }
        var summary = summary
        if saved.week != week {
            saved.week = week
            saved.seen = []
        }
        summary.firstThisWeek = saved.seen.isEmpty
        summary.firstHereThisWeek = !saved.seen.contains(summary.activity)
        if summary.firstHereThisWeek { saved.seen.append(summary.activity) }
        saved.waiting = Array((saved.waiting + [summary]).suffix(maxWaiting))
    }

    private func change(_ edit: (inout Saved) -> Void) {
        var copy = saved
        edit(&copy)
        guard copy != saved else { return }
        saved = copy
        if let data = try? JSONEncoder().encode(copy) { defaults.set(data, forKey: key) }
    }

    private static func clamp(_ minutes: Int) -> Int { max(0, min(600, minutes)) }

    /// Weeks from Monday, in UTC, the same count the report uses.
    static func week(_ date: Date) -> Int { Int(((date.timeIntervalSince1970 / 86400).rounded(.down) + 3) / 7) }

    /// 128 random bits as hex.
    private static func newReceipt() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    /// No cookies, no cache, nothing kept between requests.
    nonisolated static func send(_ url: URL, _ body: Data) async -> Int? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request) else { return nil }
        return (response as? HTTPURLResponse)?.statusCode
    }
}
