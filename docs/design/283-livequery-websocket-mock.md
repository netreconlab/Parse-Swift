# Deterministic WebSocket mocking for LiveQuery tests

**Status:** Approved · **Issue:** [#283](https://github.com/netreconlab/Parse-Swift/issues/283) · **Epic:** [#285](https://github.com/netreconlab/Parse-Swift/issues/285) · **Discussion:** [#284](https://github.com/netreconlab/Parse-Swift/discussions/284) · **Size:** M (three stories: [#286](https://github.com/netreconlab/Parse-Swift/issues/286), [#287](https://github.com/netreconlab/Parse-Swift/issues/287), [#288](https://github.com/netreconlab/Parse-Swift/issues/288))

## Problem

LiveQuery unit tests fail at random in CI. In [run 48632670274](https://github.com/netreconlab/Parse-Swift/actions/runs/48632670274/job/149469140594), `ParseLiveQueryTests.testSubscriptionUpdate` failed on `spm-test` with `XCTAssertFalse failed` and `XCTAssertEqual failed: ("1") is not equal to ("0")`. The same run skipped `testCloseAll` and two other tests. This blocks unrelated pull requests (#271 in that run) and teaches contributors to re-run CI until it passes.

## Goals and non-goals

**Goals**

- LiveQuery unit tests never open a real network socket.
- Tests can script what the "server" sends (messages, receive errors, ping results) and assert what the client sent.
- The flaky race behind `testSubscriptionUpdate` is gone, and the `throw XCTSkip` guards that cover the same nondeterminism become real assertions.
- No public API change, no dependency, and no behavior change for SDK users.

**Non-goals**

- Changing `MockURLProtocol`. Issue #281 covers its blocking `Thread.sleep`.
- An end-to-end test against a real or in-process WebSocket server.
- Replacing the fixed 1 s `Task.sleep` waits for `notificationQueue` handlers with expectations.
- LiveQuery on Linux, Android, Windows, or WASI. It is compiled out there (`#if !os(Linux) ...`), and that stays the same.

## Current behavior

- `ParseLiveQuery.init` creates a real task with `URLSession.liveQuery.createTask(url, taskDelegate:)`, which calls `session.webSocketTask(with:)` in `LiveQuerySocket.createTask`. The initializer then starts `Task { try? await self.resumeTask() }`, which resumes the task and connects to `ws://localhost:1337/parse`, where no server is listening.
- `Query.subscribe()` → `ParseLiveQuery.send(record:requestId:)`: if `status != .connected`, it calls `open()`. In `open(isUserWantsToConnect:completion:)` (else branch), `attempts` goes from 1 to 2. The method sleeps for `Utility.reconnectInterval(2)` seconds, a random value of 0, 1, or 2, and then calls `resumeTask()`.
- Tests fake a connection with `pretendToBeConnected()`. It swaps in a new task that is never resumed, sets status, and feeds `client.received(_:)` directly.
- When the deferred `resumeTask()` from `open()` fires after `pretendToBeConnected()`, it resumes the test's task (`.suspended` → `task.resume()` + `LiveQuerySocket.receive`). That starts a real connection in the middle of the test. Its failure goes through `LiveQuerySocket.receive` → `delegate.receivedError` → `ParseLiveQuery.isPosixError` / `isURLError`. For `ENOTCONN` or URL errors −1001/−1005/−1011, those call `setStatus(.socketNotEstablished)` and try to `open()` again.
- After that, the next `client.received(subscribed)` in `testSubscriptionUpdate` is rejected as "Received message out of order", because status is no longer `.connected`. So `pending.count` stays 1 and `subscribed.isNew` stays `true`, which matches the two assertions that failed. The test's two `Task.sleep(1 s)` calls fall inside the 0–2 s window, which explains why it only fails sometimes.
- `LiveQuerySocket.receive` reads the delegate map before `await task.receive()`, so a socket that `pretendToBeConnected()` has already replaced can still report errors to the client.
- The tests work around this nondeterminism in two ways:
  - `throw XCTSkip` guards on `tasks.receivers[task]`, in `testConnectedState`, `testDisconnectedState`, `testCloseExternal`, `testCloseAll`, and `pretendToBeConnected`.
  - 32 `_ = XCTSkip("...")` statements across `ParseLiveQueryTests`, `ParseLiveQueryCombineTests`, `InitializeSDKTests`, and `ParseFileAsyncTests`. These create an error value and discard it, so the test continues and passes without checking the condition.
- `testPing`, `testPingSocketNotEstablished`, and `testOpenSocket` assert that the real connection fails ("Should always fail since WS is not intercepted").

This trace comes from reading the code and the CI log; the flake was not reproduced locally.

## Proposed design

### 1. An internal seam over the socket task

New file `Sources/ParseSwift/LiveQuery/LiveQueryWebSocketTask.swift`, inside the existing `#if !os(Linux) ...` guard:

```swift
/// The subset of `URLSessionWebSocketTask` that LiveQuery uses.
protocol LiveQueryWebSocketTask: AnyObject, Sendable {
    var state: URLSessionTask.State { get }
    func resume()
    func cancel(with closeCode: URLSessionWebSocketTask.CloseCode, reason: Data?)
    func send(_ message: URLSessionWebSocketTask.Message) async throws
    func receive() async throws -> URLSessionWebSocketTask.Message
    func sendPing(pongReceiveHandler: @escaping @Sendable (Error?) -> Void)
}

extension URLSessionWebSocketTask: LiveQueryWebSocketTask {}
```

- `ParseLiveQuery.task` and `LiveQuerySocket.createTask/removeTask/connect/send/receive/sendPing` take and return `any LiveQueryWebSocketTask` in place of `URLSessionWebSocketTask`. All of these are `internal`.
- `SocketTasks` is keyed by `ObjectIdentifier(task)`. It also keeps each task that has a delegate in a private map, so the task stays alive (as it did when the task itself was the key) and its identifier cannot be reused while entries for it remain. The `URLSessionWebSocketDelegate` callbacks look up `ObjectIdentifier(webSocketTask)`.
- `LiveQuerySocket` gets an injectable factory, guarded by its existing `lock`:

  ```swift
  var makeTask: @Sendable (URLSession, URL) -> any LiveQueryWebSocketTask
  // default: { session, url in session.webSocketTask(with: url) }
  ```

  Production code never sets it. `createTask` calls it.
- The public `ParseLiveQueryDelegate` API keeps `URLSessionWebSocketTask.CloseCode` and `.Message` unchanged.
- No new `@unchecked Sendable`, `nonisolated(unsafe)`, or `@preconcurrency` in `Sources`. If `URLSessionWebSocketTask` does not meet the `Sendable` requirement on some SDK, drop `Sendable` from the protocol rather than add an escape hatch, and say so in the pull request.

### 2. A WebSocket mocker for tests

New file `Tests/ParseSwiftTests/NetworkMocking/MockWebSocketTask.swift`:

```swift
final class MockWebSocketTask: LiveQueryWebSocketTask, @unchecked Sendable {
    // @unchecked: all mutable state is guarded by `lock`, the same pattern as MockURLProtocol.
    let url: URL
    var state: URLSessionTask.State          // .suspended → .running on resume(), .completed on cancel
    var sentMessages: [URLSessionWebSocketTask.Message]
    var pingResult: Error?                   // what sendPing reports
    func serverSends(_ message: URLSessionWebSocketTask.Message)
    func serverFails(with error: Error)      // next/pending receive() throws
}
```

- `receive()` returns a buffered message right away. Otherwise it parks a `CheckedContinuation` until `serverSends`, `serverFails`, or `cancel` resumes it. `cancel` fails a parked receive with `URLError(.cancelled)`. No sleeps and no timers.
- A test helper `MockWebSocket.install()` / `.uninstall()` sets `URLSession.liveQuery.makeTask` to produce mocks and records them, so tests can reach `client.task as? MockWebSocketTask`. The three LiveQuery test classes call it in `setUp` before `ParseLiveQuery.configure()`, and `uninstall()` in `tearDown`.
- With this in place, the deferred `resumeTask()` from `open()` only flips a mock to `.running`. Nothing fails unless the test asks it to.

```mermaid
sequenceDiagram
    participant T as Test
    participant C as ParseLiveQuery
    participant S as LiveQuerySocket
    participant M as MockWebSocketTask
    T->>S: install mock factory
    C->>S: createTask(url)
    S->>M: makeTask(session, url)
    C->>M: resume() / send(connect)
    T->>M: serverSends(connected / subscribed / event)
    M-->>S: receive() returns message
    S-->>C: received(data)
    T->>M: serverFails(URLError(.networkConnectionLost))
    M-->>S: receive() throws
    S-->>C: receivedError → status .socketNotEstablished
```

## Alternatives considered

- **A. Extend `MockURLProtocol` to intercept WebSocket tasks.** Rejected. `URLProtocolClient` has no way to deliver WebSocket frames; after the HTTP upgrade, framing happens inside `URLSession`, out of reach of a `URLProtocol`. Apple does not document `URLProtocol` support for `webSocketTask`.
- **B. An in-process WebSocket server using Network.framework** (`NWListener` + `NWProtocolWebSocket`). No third-party dependency and tests end to end. Rejected for unit tests: it binds real ports on every CI simulator, timing stays asynchronous, it is about three times the code, and `NWListener` is restricted on watchOS. A reasonable later addition as a small integration suite.
- **C. A test-only flag** (for example `isTestingLiveQueryDontResumeSocket`) that makes `resumeTask()` skip `task.resume()`. About 10 lines. Rejected as the main fix: it adds another test branch to production code, cannot script server messages or errors, and leaves sends on tasks that never resume.
- **D. Skip on unexpected results.** Rejected: it hides real regressions. The 32 `_ = XCTSkip` no-ops show how this goes wrong.

## Impact

- **API and compatibility:** no public API added, changed, or removed. Only `internal` signatures change. No semver impact.
- **Performance:** none at runtime; one existential call per socket operation. Tests get faster because real connection attempts and their timeouts are gone.
- **Security and privacy:** none. No credentials or data paths change.
- **Accessibility and localization:** not affected.
- **Dependencies:** none. Foundation and XCTest only.

## Test plan

- **Seam (story 1):** the existing LiveQuery tests pass with changes only for the `SocketTasks` key type and the task type (`ObjectIdentifier(...)` lookups, and `===` in place of `==` where two tasks are compared). This shows the refactor does not change behavior.
- **Mock (story 2):** new tests in `ParseLiveQueryTests`:
  - `open()` sends a `connect` message (assert `sentMessages`).
  - `serverSends(connected)` moves status to `.connected`.
  - `serverFails(POSIXError(.ENOTCONN))` and `serverFails(URLError(.networkConnectionLost))` move status to `.socketNotEstablished` and call `open` again.
  - Another `URLError` is passed to `receiveDelegate` without a status change.
  - `subscribe` → `subscribed` → `update` → `subscribed` gives `isNew == false`. This is the regression test for #283.
- `testPing`, `testPingSocketNotEstablished`, and `testOpenSocket` assert on scripted results (`pingResult = nil` and `pingResult = URLError(.cannotConnectToHost)`) in place of real network failures. They currently pass only because a real socket fails.
- **Cleanup (story 3):** the `throw XCTSkip` guards and the `_ = XCTSkip` no-ops in the LiveQuery test files become `XCTUnwrap` / `XCTAssert…`. Skipped LiveQuery tests in CI drop from 3 to 0.
- Relay does not build or run the project's tests (CLAUDE.md, "Testing and CI"). CI is the check, and each pull request says so.

## Rollout and migration

None for users, since only internal and test code changes. To back out, revert the pull requests. Story 1 alone has no effect on behavior.

## Risks

- **`Sendable` conformance of `URLSessionWebSocketTask` differs across SDKs** (low–medium). Xcode CI shows it as a warning or error. Mitigation is in "Proposed design".
- **Some tests depend on the real failure by accident** (medium). They change result once the mock is installed. Story 2 lists every assertion it changes and why.
- **Missed cases in `SocketTasks` re-keying** (low). A missing lookup shows up as a delegate that is never called, which the existing tests cover.

## Decisions on open questions

Approved by the maintainer on #283 with the recommendations below.

1. **Seam or test-only flag:** seam and mock. The flag (alternative C) stays the fallback only if the seam turns out to be unexpectedly costly.
2. **`throw XCTSkip` guards after story 2:** they become hard failures, since the conditions are deterministic with the mock.
3. **`_ = XCTSkip` no-ops in `InitializeSDKTests` and `ParseFileAsyncTests`:** a separate issue, not part of this epic.
4. **Fixed `Task.sleep(1 s)` waits for `notificationQueue` handlers:** a follow-up, not part of this epic.

## Implementation plan

| # | Story (pull request title) | Acceptance criteria | Points |
|---|---|---|---|
| 1 ([#286](https://github.com/netreconlab/Parse-Swift/issues/286)) | `refactor: route LiveQuery socket operations through an internal task protocol` | `LiveQueryWebSocketTask` exists and `URLSessionWebSocketTask` conforms. `ParseLiveQuery`, `LiveQuerySocket`, and `SocketTasks` use it. `makeTask` factory defaults to `webSocketTask(with:)`. No public API diff. No new escape hatches. Existing tests updated only for the key and task types. | 5 |
| 2 ([#287](https://github.com/netreconlab/Parse-Swift/issues/287)) | `test: add a WebSocket mock and use it in LiveQuery tests` | `MockWebSocketTask` + `install/uninstall` in `NetworkMocking`. All three LiveQuery test classes install it. No LiveQuery test opens a real socket. New tests from the test plan, including the `testSubscriptionUpdate` regression. Ping/open tests assert scripted results. | 5 |
| 3 ([#288](https://github.com/netreconlab/Parse-Swift/issues/288)) | `test: replace no-op and defensive skips in LiveQuery tests with assertions` | No `_ = XCTSkip` and no `throw XCTSkip` left in `ParseLiveQueryTests`, `ParseLiveQueryAsyncTests`, `ParseLiveQueryCombineTests`. Each becomes a real assertion. | 3 |

Stories merge in order 1 → 2 → 3, each on its own. No `CHANGELOG.md` entry: these are `refactor` and `test` changes that users do not notice.

New source and test files are also added to `ParseSwift.xcodeproj/project.pbxproj`, because the Xcode project lists its files explicitly.
