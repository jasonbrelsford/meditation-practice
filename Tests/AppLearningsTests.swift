import XCTest
@testable import MeditationPractice

@MainActor
final class AppLearningsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var posts: [(path: String, body: [String: Any])] = []
    private var status: Int? = 200

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: "learnings-tests")
        defaults.removePersistentDomain(forName: "learnings-tests")
        posts = []
        status = 200
    }

    private func make(open: Bool = true) -> AppLearnings {
        AppLearnings(app: "orbit", isOpen: open, defaults: defaults) { [weak self] url, body in
            await self?.record(url, body)
        }
    }

    private func record(_ url: URL, _ body: Data) -> Int? {
        let json = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        posts.append((url.lastPathComponent, json))
        return status
    }

    private func sit(_ learnings: AppLearnings, _ activity: String = "open-sit", rating: Int? = nil) async {
        learnings.begin(activity, setMinutes: 30, options: ["voice": .one("off"), "sounds": .many(["chord"])])
        learnings.ended(.finished, minutes: 30)
        learnings.close(rating: rating)
        await learnings.sync()
    }

    func testOrbitShipsSwitchedOff() {
        XCTAssertFalse(OrbitSharing.isOpen)
    }

    func testNothingHappensWhileClosedOrUnlessSharing() async {
        let closed = make(open: false)
        closed.setSharing(true)
        await sit(closed)
        XCTAssertFalse(closed.isSharing)
        let open = make()
        await sit(open)
        open.setSharing(true)
        await open.sync()
        XCTAssertTrue(posts.isEmpty, "a sit from before sharing was on must never be sent")
    }

    func testSummaryHoldsOnlyWhatWasPromised() async throws {
        let learnings = make()
        learnings.setSharing(true)
        await sit(learnings, rating: 4)
        let summaries = try XCTUnwrap(posts.first?.body["summaries"] as? [[String: Any]])
        XCTAssertEqual(Set(summaries[0].keys), ["receipt", "activity", "result", "minutes", "setMinutes", "rating", "options",
                                                "firstThisWeek", "firstHereThisWeek"])
        XCTAssertEqual((summaries[0]["receipt"] as? String)?.count, 32)
    }

    func testDeleteSendsEveryReceiptAndRetriesWhenOffline() async throws {
        var learnings = make()
        learnings.setSharing(true)
        await sit(learnings)
        await sit(learnings, "sleep")
        status = nil
        await learnings.deleteShared()
        XCTAssertFalse(learnings.isSharing)
        XCTAssertTrue(learnings.isDeleting)
        status = 200
        learnings = make()
        await learnings.launch()
        XCTAssertFalse(learnings.isDeleting)
        XCTAssertEqual(posts.last?.path, "delete")
        XCTAssertEqual((posts.last?.body["receipts"] as? [String])?.count, 2)
    }

    func testACrashIsNoticedNextTime() async throws {
        let first = make()
        first.setSharing(true)
        first.begin("sleep")
        let second = make()
        await second.launch()
        let summaries = try XCTUnwrap(posts.first { $0.path == "share" }?.body["summaries"] as? [[String: Any]])
        XCTAssertEqual(summaries[0]["result"] as? String, "cut-off")
    }
}
