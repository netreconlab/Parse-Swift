# Make the `testThreadSafe*` tests deterministic on iOS and visionOS

**Status:** Approved · **Issue:** [#278](https://github.com/netreconlab/Parse-Swift/issues/278) · **Size:** S (one story; test-only edits to 11 tests in 5 test files, no source changes)

## Problem

The iOS Simulator and visionOS Simulator `test` jobs in `.github/workflows/ci.yml` fail on most runs, on `main` and on pull requests. The failures are always `Asynchronous wait failed: Exceeded timeout of 20 seconds` in tests named `testThreadSafe*`. Every pull request is affected, because a red CI hides real regressions.

Evidence from CI runs 48491899589 (visionOS), 48491659129 (iOS), and 48492018789 (iOS):

- 11 to 16 failures per run, all timeouts, all in `testThreadSafe*` tests.
- macOS and tvOS pass with the same tests. watchOS only builds.
- Tests with one iteration and no mock delay also time out (`ParseQueryTests.testThreadSafeFirstAsync`, `ParseQueryTests.testThreadSafeCountAsync`).
- `ParseSwift.xctestplan` already retries on failure (`"testRepetitionMode": "retryOnFailure"`); the same test fails two or three times in a row and the job still exits 65.

## Goals and non-goals

**Goals**

- The 11 `testThreadSafe*` tests pass reliably on all CI destinations.
- They keep testing what they are meant to test: many concurrent calls to the completion-handler API, completing on a non-main callback queue, with the correct results.

**Non-goals**

- No changes under `Sources/`.
- No changes to `.github/workflows/`, the test plan's retry settings, or `MockURLProtocol` behavior for other tests.
- No skipping of tests.

## Current behavior

All 11 tests have the same shape. For example, `ParseQueryTests.testThreadSafeFindAsync`:

1. The mock response is registered with `delay: MockURLResponse.addRandomDelay(2)`, which is 0, 1, or 2 whole seconds (`Utility.reconnectInterval(2)` returns `Int.random(in: 0..<3)`).
2. `DispatchQueue.concurrentPerform(iterations: 3)` calls a helper (`findAsync(scoreOnServer:callbackQueue:)`) on each worker thread.
3. The helper starts `query.find(options:callbackQueue:completion:)` with `callbackQueue: .global(qos: .background)`, then blocks that worker thread in `wait(for:timeout: 20.0)`.
4. The SDK delivers the result with `callbackQueue.async { completion(...) }` (`API.Command.execute`).

`MockURLProtocol.startLoading` calls `Thread.sleep(forTimeInterval: response.delay)` on the URL loading thread, so the random delays are blocking sleeps, not timers.

| File | Test | Iterations | Mock delay (before) |
|---|---|---|---|
| `ParseQueryTests.swift` | `testThreadSafeFindAsync` | 3 | random 0–2 s |
| `ParseQueryTests.swift` | `testThreadSafeFirstAsync` | 1 | 0 s |
| `ParseQueryTests.swift` | `testThreadSafeFirstAsyncNoObjectFound` | 3 | random 0–2 s |
| `ParseQueryTests.swift` | `testThreadSafeCountAsync` | 1 | 0 s |
| `ParseObjectTests.swift` | `testThreadSafeFetchAsync` | 1 | 0 s |
| `ParseObjectTests.swift` | `testThreadSafeSaveAsync` | 1 | 0 s |
| `ParseObjectTests.swift` | `testThreadSafeUpdateAsync` | 3 (2 saves each) | random 0–2 s |
| `ParseObjectTests.swift` | `testThreadSafeDeleteAsync` | 3 (2 deletes each) | random 0–2 s |
| `ParseObjectBatchTests.swift` | `testThreadSafeFetchAllAsync` | 3 | random 0–2 s |
| `ParseUserTests.swift` | `testThreadSafeUpdateAsync` | 3 (2 saves each) | random 0–2 s |
| `ParsePointerTests.swift` | `testThreadSafeFetchAsync` | 1 | 0 s |

**Root cause (inferred from the CI logs, not reproduced locally):**

1. **`.background` QoS starvation (primary).** The one-iteration, zero-delay tests time out even though `concurrentPerform(iterations: 1)` runs inline on the test thread, the same setup as the passing `*MainQueue` tests. The only difference is the callback queue. Work at `.background` QoS can be deferred for a long time under load, and on the iOS and visionOS simulators the tests run inside a host app on a busy CI runner. The tests depend on scheduling the OS does not promise.
2. **Blocked waiter threads (aggravating).** In the three-iteration tests, each `concurrentPerform` worker blocks in its own `wait(for:)`, competing with the `.background` callback it is waiting for.
3. **Serialized multi-second sleeps (aggravating).** Several mocked requests each sleep 0–2 s in `startLoading`. If the loading thread is shared, the update and delete tests can spend up to about 12 s sleeping.

## Design

Test-only changes, applied the same way to all 11 tests.

1. **Callback queue.** Replace `.global(qos: .background)` with `.global(qos: .default)`. A non-main queue is what the tests need to exercise; the `.background` level is not part of the SDK's contract. `.default` rather than `.userInteractive` keeps the helpers' existing `if callbackQueue.qos == .userInteractive { XCTAssertTrue(Thread.isMainThread) }` checks meaning "this is `.main`".
2. **Wait once, outside `concurrentPerform`.** The helpers no longer wait. They take the expectation(s) to fulfill as parameters (`expectation:` for one call, `expectation1:` and `expectation2:` for two). The test creates the expectations on the test thread, starts the calls inside `concurrentPerform`, and makes one `wait(for:timeout:)` call after it. The `*MainQueue` tests that share the helpers create their expectations and wait the same way.

   ```swift
   let expectations = (0..<3).map { XCTestExpectation(description: "Find object \($0)") }
   DispatchQueue.concurrentPerform(iterations: expectations.count) { index in
       self.findAsync(
           scoreOnServer: immutableScoreOnServer,
           callbackQueue: .global(qos: .default),
           expectation: expectations[index]
       )
   }
   wait(for: expectations, timeout: 20.0)
   ```

   The `[weak self]` / `XCTFail("self should not be nil")` guard goes away: `concurrentPerform` is synchronous, so `self` cannot be released while it runs.
3. **Short jitter instead of second-long sleeps.** In these tests, `MockURLResponse.addRandomDelay(2)` becomes `TimeInterval.random(in: 0...0.2)`. Responses still interleave, but total sleep time stays small. `MockURLResponse` and `MockURLProtocol` do not change.
4. **Expectation descriptions.** The copy-pasted `"Count object1"` descriptions in `findAsync`, `firstAsync`, and `firstAsyncNoObjectFound` are replaced by descriptions that name the call, so failure messages point at the right request.

No new isolation or `Sendable` annotations. The closures capture the same values as before plus arrays of `XCTestExpectation`, which the existing `@Sendable` completion handlers already capture.

## Alternatives considered

- **Skip the tests on iOS and visionOS** (`#if os(iOS) || os(visionOS)` plus `XCTSkip`). Removes the only concurrent completion-handler coverage on two platforms and hides the cause.
- **Skip only on CI** (environment variable plus `XCTSkip`). Same loss of coverage, and local and CI results differ.
- **Raise the timeout.** Does not fix starvation; only slows every failing run, and the job's time limit is already being approached.
- **Make `MockURLProtocol` use timers instead of `Thread.sleep`.** Worth doing separately, but affects every networking test; point 3 gets the benefit for these tests without that blast radius.
- **Convert the tests to `async` with `await fulfillment(of:)`.** These tests exist to cover the completion-handler API from many threads; the async forms already have their own tests.

## Impact

- **API and compatibility:** none. Tests only, no `public` changes.
- **Performance:** CI gets faster. The three-iteration tests drop from up to about 12 s of sleeps to under about 1.2 s.
- **Security, privacy, accessibility, localization:** not affected.
- **Dependencies:** none.

## Test plan

- The 11 modified tests, plus the `*MainQueue` tests that share their helpers, are the test plan. CI must pass them on iOS, visionOS, tvOS, and macOS. Linux, Android, and Windows exclude them through the existing `#if` guards.
- Before merging, re-run the iOS and visionOS jobs at least once more to show the failures are gone and not just lucky.
- Failure paths are unchanged: the helpers keep their `.failure` branches and `XCTFail`s, so a real SDK regression still fails the test, now with a correctly named expectation.

## Rollout

Merge like any test change; revert the commit to back out. If CI is still red on iOS or visionOS after this lands, come back with the new logs and a revised design rather than skipping tests (open question 2, answer A).

## Decisions on open questions

1. **Scope:** fix all 11 `testThreadSafe*` tests, not only the five named in the issue.
2. **Fallback if CI still fails:** report back with new logs and a revised design; do not add `XCTSkip` in this change.
3. **`MockURLProtocol` sleeps:** replacing `Thread.sleep` with non-blocking delays is a separate follow-up, not part of this change.

## Implementation plan

1. `test: make thread safety tests deterministic on iOS and visionOS` (3 points). Single story, one pull request, no epic. No changelog entry (`test` type).
