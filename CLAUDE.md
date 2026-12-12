# CLAUDE.md

## Project overview

ParseSwift is a pure-Swift SDK for [Parse Server](https://github.com/parse-community/parse-server),
used by app developers on Apple platforms and by server-side Swift developers
writing Cloud Code. It is a library, not an app: everything `public` is API
that other people's code depends on.

- **Platforms:** iOS 13, macCatalyst 13, macOS 10.15, tvOS 13, watchOS 6,
  visionOS, Linux, Android, Windows
- **Swift:** Swift 6 language mode (`Package.swift`, tools 6.0), with a
  Swift 5.10 manifest kept alongside it (`Package_5_10.swift`)
- **Distribution:** Swift Package Manager, and CocoaPods as `ParseSwiftOG`
- **Dependencies:** none. See the next section.

## Zero dependencies

ParseSwift has no third-party dependencies and must stay that way. This is a
promise to the developers who adopt it, not a current state of affairs.

- Never add a package to `Package.swift`, `Package_5_10.swift`, or the
  podspec, for the library target or the test target. `dependencies: []`
  stays empty.
- Do not vendor or copy in third-party source to get around this.
- Use only the Swift standard library, Foundation (and `FoundationNetworking`
  off Apple platforms), and system frameworks behind `#if canImport(...)`.
- If a task seems to need a dependency, stop and say so. The answer is to
  implement what is needed here or to leave the feature out, and that is the
  maintainer's call.
- In review, a pull request that adds a dependency is a blocking finding.

## Architecture

- **Protocol-oriented.** Developers conform their own value types to
  `ParseObject`, `ParseUser`, `ParseInstallation`, `ParseSession`,
  `ParseRole`, `ParseCloudable`, and similar protocols. Behavior is added in
  protocol extensions, not base classes.
- **Three forms of each network call.** A completion-handler version in the
  main file, an async/await version in `+async.swift`, and a Combine
  publisher in `+combine.swift`. The async and Combine versions wrap the
  completion-handler one. A new or changed call is added in all three, with
  tests for each. LiveQuery is the exception; see below.
- **Networking** goes through `API.Command` and its relatives in
  `Sources/ParseSwift/API`, over `URLSession`. No call builds its own
  request.
- **Encoding** goes through `ParseCoding` and `ParseEncoder`. How objects are
  encoded is the wire contract with Parse Server; treat changes to it as
  breaking until shown otherwise.
- **Push notifications** (`ParsePush`, `Sources/ParseSwift/Types/ParsePushPayload`)
  have a longer wire contract than the encoding alone. Three sources read
  what the SDK sends:
  - Parse Server reads some fields of `data` itself. `PushController` reads
    `data.badge` to update the installations, and `PushWorker` replaces an
    `Increment` badge with each installation's own count.
  - `parse-server-push-adapter` (`src/APNS.js`) turns `data` into an APNs
    request. It reads `data.aps` and the header fields, defaults the push
    type to `alert`, and adds the topic suffix for the push type (for
    example `.push-type.liveactivity`). It reads the header fields under
    their camelCase names (`pushType`, `collapseId`, `expiry`, `topic`) only
    from version 6.9.1; earlier versions read only the snake_case names
    (`push_type`, `collapse_id`, `expiration_time`). Parse Server 8.0.0
    shipped with adapter 6.10.0; check the `package.json` of the Parse
    Server version you target.
  - `@parse/node-apn` sets the remaining defaults, such as a priority of 10.
    It does not fill in Live Activity fields such as `event` or `timestamp`;
    the payload must carry them.

  Read those sources before changing how a push is encoded, and state in the
  pull request the minimum adapter and Parse Server versions the change needs.
- **Storage** is the Keychain on Apple platforms and an in-memory or
  developer-supplied store elsewhere (`Sources/ParseSwift/Storage`).
- **LiveQuery** uses `URLSessionWebSocketTask` (`Sources/ParseSwift/LiveQuery`).
  It works over a socket, not `API.Command`, so the three-forms rule does not
  apply: new or changed LiveQuery API is async/await only. Do not add
  completion-handler or Combine versions, and do not ask for them in review.
  The existing completion-handler and Combine forms of `open` and `sendPing`
  stay for compatibility.
- **SwiftUI** is supported through the view models (`CloudViewModel`,
  `QueryViewModel`, `Subscription`), which run on the `@MainActor`.

Source layout under `Sources/ParseSwift`: `API`, `Authentication`, `Coding`,
`Extensions`, `InternalObjects`, `LiveQuery`, `Objects`, `Protocols`,
`Storage`, `Types`, and the DocC catalog `Documentation.docc`.

## Cross-platform rules

Code that compiles in Xcode can still break Linux, Android, or Windows.

- Networking files need
  `#if canImport(FoundationNetworking)` / `import FoundationNetworking` / `#endif`.
- Combine, SwiftUI, Security, CoreLocation, UIKit, and other Apple-only
  frameworks go behind `#if canImport(...)`, with the rest of the library
  still working without them.
- The minimum OS versions above are supported. Newer API needs
  `@available` or `#available` and a fallback.
- Avoid Objective-C runtime features and Apple-only Foundation API in shared
  code.

## Public API and compatibility

- Keep access control as narrow as works. Every addition, change, or removal
  of `public` API is called out in the pull request description.
- Removing or renaming public API, changing a signature or a default, or
  changing encoded output is a breaking change: mark the title with `!` and
  list it under "Breaking Changes" in the changelog. Prefer deprecating
  with `@available(*, deprecated, ...)` first.
- Public types are `Sendable` where they can be. Do not add
  `@unchecked Sendable`, `nonisolated(unsafe)`, or `@preconcurrency` without
  a comment explaining why it is safe.
- All public API has documentation comments. New features also get a
  Playground page or an addition to one (`ParseSwift.playground`), and a
  DocC tutorial update where one covers the feature.

## Testing and CI

- **CI builds and tests every pull request** (`.github/workflows/ci.yml`):
  Xcode builds for iOS, tvOS, watchOS, macOS, and visionOS; `swift test` on
  macOS, Linux, and Windows; an Android build; a documentation build; and
  CocoaPods lint. CI is the source of truth for whether a change builds
  and passes.
- **On GitHub, Relay does not build the project or run its tests,** in a
  review or in a task. This is deliberate: no single machine covers all the
  platforms above, and CI does. When Relay writes code there, it opens the
  pull request, lets CI check it, and states in the description what it did
  not verify itself.
- **In a local session** (Claude Code on a developer's machine), Relay may
  build and run the tests with the commands at the end of this section, and
  should before saying a change works. A local pass covers one platform; CI
  is still what decides.
- **Test framework:** XCTest, in `Tests/ParseSwiftTests`. Follow the existing
  file naming: `<Type>Tests.swift`, `<Type>AsyncTests.swift`,
  `<Type>CombineTests.swift`.
- **No test talks to a real server.** Network responses are mocked with
  `MockURLProtocol` (`Tests/ParseSwiftTests/NetworkMocking`).
- Every change comes with tests, and coverage should not drop (Codecov
  reports on each pull request).
- **Zero warnings.** The SDK builds without warnings; fix any your change
  introduces.
- **SwiftLint** uses `.swiftlint.yml`. Do not disable or weaken a rule to get
  a change through.

For people working locally:

```bash
swift test
xcodebuild -workspace Parse.xcworkspace -scheme ParseSwift -destination 'platform=macOS' test
```

## Playgrounds

`ParseSwift.playground` shows features working against a real Parse Server
(CONTRIBUTING.md, "Swift Playgrounds"). Keep every page runnable that way.

- A page runs from top to bottom against the server configured in
  `ParseSwift.playground/Sources/Common.swift`. The reader steps through it
  and lets each step finish before the next, so a later step can use a value
  that an earlier callback stored.
- Every page starts by calling `initializeParse()` in a `Task`.
- Steps that depend on an earlier step use the completion-handler form, so
  they run in the order written. To show the async/await form, put it in a
  self-contained `Task` block: steps that depend on each other `await` inside
  that block, and top-level code does not read a value set inside it.
  LiveQuery pages are async/await only, like the LiveQuery API.
- The playground targets macOS. Code that needs an iOS-only framework, such
  as ActivityKit, goes in the page's markup as text, not in code.
- Server-side pages say at the top that they need the primary key. Keys,
  tokens, URLs, and bundle identifiers are placeholders that the reader
  replaces (`api.example.com`, not a real host).
- A new page gets the next number, `[Previous](@previous)` and
  `[Next](@next)` links, and an entry in
  `ParseSwift.playground/contents.xcplayground`.
- Relay does not run playgrounds. A pull request that adds or changes a page
  says that it was not run.

## Swift conventions

- Prefer structures over classes for data. Use a class or an actor only
  where reference semantics or isolation is required, and mark classes
  `final` unless inheritance is intended.
- Prefer protocol-oriented design over class inheritance.
- New asynchronous work uses Swift Concurrency; the completion-handler and
  Combine forms stay for compatibility.
- Completion handlers that can be called from another thread are
  `@Sendable`, and a `callbackQueue` parameter is honored where the
  surrounding API takes one.
- Errors surface as `ParseError`. Do not swallow an error or replace it with
  a generic one.
- No force unwraps, `try!`, or `as!` outside tests.
- Do not log tokens, session data, keys, or request bodies.
- Match the surrounding file's style and indentation.

## Security and privacy

This SDK handles session tokens, credentials, and, in some adopting apps,
health data.

- Credentials and session tokens are stored only through the Keychain or the
  configured store, never in `UserDefaults` or files.
- The primary key (`primaryKey`, formerly the master key) is for server-side
  use only. Do not add a code path that sends it from a client by default.
- A change that makes the SDK use a new "required reason" API or collect a
  new kind of data needs a matching update to `PrivacyInfo.xcprivacy`.
- Tests and examples use invented data and placeholder keys.
- Report vulnerabilities as `SECURITY.md` describes, not in a public issue.

## Files that change together

- `Package.swift` and `Package_5_10.swift`: targets, resources, and platforms
  stay in step.
- `ParseSwiftOG.podspec` and `ParseSwiftOG.podtemplate`: deployment targets
  and Swift versions match the package. The podspec is generated from the
  template, so a change goes in both.
- The version in `ParseConstants.swift` and the podspec is set by the release
  process (`Scripts/update_build`); do not change it in a feature pull
  request.

## Pull requests and commits

Pull request titles follow
[Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):
`<type>[!]: <description>`, for example
`fix: decode pointers nested in arrays`.

- Types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`,
  `ci`, `chore`, `revert`. Add `!` before the colon for a breaking change.
- This project does not use scopes.
- The description is present tense, lower case, with no trailing period and
  no abbreviations (`LiveQuery`, not `LQ`). It becomes the changelog entry,
  so it must make sense on its own.
- PRs are squash-merged, so the title becomes the commit message. The review
  workflow renames a title that does not conform.
- Reference the issue a PR resolves (`Closes #12`) so the reviewer can check
  the change against it.

## CHANGELOG.md

Every pull request with a user-facing change adds an entry to `CHANGELOG.md`
in the same PR, under `### main` at the top.

- Put it under the matching heading, adding the heading if it is not there
  yet: `__Breaking Changes__`, `__New features__`, `__Improvements__`, or
  `__Fixes__`.
- Use the form of the existing entries:
  `* Description of the change ([#123](https://github.com/netreconlab/Parse-Swift/pull/123)), thanks to [Name](https://github.com/handle).`
- Needs an entry: `feat`, `fix`, `perf`, and any breaking change (`!`).
- No entry needed: `docs`, `style`, `refactor`, `test`, `build`, `ci`,
  `chore`, unless developers using the SDK would notice the change.

## Relay: reviews and tasks

Relay is the lab's AI teammate: it reviews pull requests and takes tasks
in named roles. Its prompts and process live in the organization's Relay
repository, not in this one.

- **Reviews.** Pull requests from branches of this repository are reviewed
  automatically (`.github/workflows/relay-review.yml`). A maintainer can add
  the `relay-review` label or comment `/relay review` to request another
  review. A pull request from a fork is reviewed only when a maintainer
  comments `/relay review` on it. Anything written after `/relay review` is
  a note for the reviewer and is never carried out as a task; to have
  something changed, use `/relay as engineer: <task>`. On GitHub, Relay reviews by reading;
  building and testing are left to the CI checks.
- **Tasks.** A maintainer assigns work with `/relay <task>` in an issue or PR
  comment, or the `relay-task` label on an issue
  (`.github/workflows/relay-tasks.yml`). Relay posts a plan and its open
  questions first (a design doc for coding tasks) and continues only after
  `/relay approved`. Requests from people without write access are ignored.
- **Roles.** `/relay as <role>: <task>` picks a role: `engineer` (default),
  `phd-student`, `postdoc`, `statistician`, `paper-reviewer`,
  `grant-reviewer`, `grant-writer`, `teaching-assistant`, `professor`,
  `lab-manager`.
- **Help.** `/relay help` in a comment explains the roles and how to ask.
- **More than one role.** When a task needs several roles, they plan
  together first and post one agreed plan. Add "check with me first" to a
  request to have them wait for `/relay approved` before starting.
- **Teaching.** When Relay suggests a fundamental change to a student's or
  postdoc's work, it says why, names the principle, and invites questions.
  Ask "why" on any suggestion.
- **Authorship marks.** Work led by a person carries no AI co-author
  trailer or "generated with" footer; work Relay was asked to lead may.
- **Design docs** for approved work live in `docs/design/`.
- **Action versions.** The workflows use major-version tags (`@v7`, `@v3`,
  `@v1`) for actions published by GitHub and Anthropic, on purpose, so
  patches arrive without a pull request. Do not suggest pinning these to
  commit SHAs. An action from any other publisher should be pinned.

When reviewing, do not create or modify files, including `CHANGELOG.md`;
suggest the entry to the author instead.
