import XCTest
import WhoopStore
@testable import Strand

/// A question tapped on the Coach page came back as "(no reply)": clearing the handed-over prompt
/// cancelled the view task that was awaiting the send. These run the send against a fake server.
@MainActor
final class CoachPendingPromptTests: XCTestCase {

    private final class FakeServer: URLProtocol {
        static var body = ""
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { [self] in
                let ok = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                client?.urlProtocol(self, didReceive: ok, cacheStoragePolicy: .notAllowed)
                client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
                client?.urlProtocolDidFinishLoading(self)
            }
        }
        override func stopLoading() {}
    }

    private let keys = ["ai.chatBriefFingerprint", AIProvider.customBaseURLKey]
    private var saved: [String: Any] = [:]

    override func setUp() async throws {
        for k in keys { saved[k] = UserDefaults.standard.object(forKey: k) }
    }

    override func tearDown() async throws {
        for k in keys { UserDefaults.standard.set(saved[k], forKey: k) }
    }

    private func makeEngine(reply: String) -> AICoachEngine {
        FakeServer.body = reply
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FakeServer.self]
        let engine = AICoachEngine(repo: Repository(deviceId: "test-coach-pending"),
                                   session: URLSession(configuration: config))
        engine.provider = .custom
        engine.customBaseURL = "http://localhost:1/v1"
        engine.fallbackToDevice = false
        return engine
    }

    private func settle(_ engine: AICoachEngine) async {
        for _ in 0..<100 where engine.messages.isEmpty || engine.sending {
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    func testTappedQuestionIsAnsweredWhenItsViewTaskIsCancelled() async {
        let engine = makeEngine(reply: #"data: {"choices":[{"delta":{"content":"Trending up."}}]}"# + "\n\ndata: [DONE]\n\n")
        engine.pendingPrompt = "How's my charge trending?"
        // What `.task(id:)` does the moment the prompt is cleared.
        let viewTask = Task { engine.sendPendingPrompt() }
        viewTask.cancel()
        await viewTask.value
        await settle(engine)
        XCTAssertNil(engine.pendingPrompt)
        XCTAssertEqual(engine.messages.map(\.text), ["How's my charge trending?", "Trending up."])
        XCTAssertNil(engine.errorText)
        XCTAssertNil(engine.fallbackNote)
    }

    func testEmptyAnswerIsAnErrorNotABubble() async {
        let engine = makeEngine(reply: "data: [DONE]\n\n")
        engine.pendingPrompt = "How did I sleep?"
        engine.sendPendingPrompt()
        await settle(engine)
        XCTAssertEqual(engine.messages.map(\.text), ["How did I sleep?"])
        XCTAssertNotNil(engine.errorText)
    }

    func testBriefWrittenFromOtherNumbersIsDroppedButAConversationIsNot() {
        let engine = makeEngine(reply: "")
        engine.repo.days = [DailyMetric(day: "2026-08-22", totalSleepMin: 400, efficiency: nil, deepMin: nil,
                                        remMin: nil, lightMin: nil, disturbances: nil, restingHr: 52, avgHrv: 65,
                                        recovery: 70, strain: nil, exerciseCount: nil)]
        UserDefaults.standard.set("written from something else", forKey: "ai.chatBriefFingerprint")
        engine.messages = [ChatMessage(role: .assistant, text: "Old brief"), ChatMessage(role: .user, text: "Why?")]
        engine.dropOutdatedBrief()
        XCTAssertEqual(engine.messages.count, 2)
        engine.messages = [ChatMessage(role: .assistant, text: "Old brief")]
        engine.dropOutdatedBrief()
        XCTAssertTrue(engine.messages.isEmpty)
    }
}
