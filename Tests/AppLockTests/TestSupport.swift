import Foundation
@testable import AppLock

/// A clock the test moves forward by hand.
final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date

    init(_ date: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        self.date = date
    }

    var now: Date { lock.withLock { date } }

    func advance(by seconds: TimeInterval) {
        lock.withLock { date = date.addingTimeInterval(seconds) }
    }
}

/// An authenticator that answers with scripted results and counts its prompts.
final class FakeAuthenticator: Authenticator, @unchecked Sendable {
    private let lock = NSLock()
    private var storedCapability: AuthenticationCapability
    private var results: [AuthenticationResult]
    private var count = 0

    init(
        capability: AuthenticationCapability = AuthenticationCapability(biometry: .faceID, canAuthenticate: true),
        results: [AuthenticationResult] = [.success]
    ) {
        storedCapability = capability
        self.results = results
    }

    var promptCount: Int { lock.withLock { count } }

    func setCapability(_ capability: AuthenticationCapability) {
        lock.withLock { storedCapability = capability }
    }

    func enqueue(_ result: AuthenticationResult) {
        lock.withLock { results.append(result) }
    }

    func capability() -> AuthenticationCapability {
        lock.withLock { storedCapability }
    }

    func authenticate(reason: String) async -> AuthenticationResult {
        lock.withLock {
            count += 1
            return results.isEmpty ? .cancelled : results.removeFirst()
        }
    }
}

extension Data {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}
