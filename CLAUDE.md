# CLAUDE.md

<!-- Replace every TODO. The code reviewer checks pull requests against this
     file, so specific beats long. -->

## Project overview

TODO: What this app is and who it is for, in two or three sentences.

- **Platforms / deployment targets:** TODO (e.g. iOS 18, macOS 15)
- **Xcode version:** TODO
- **Swift language mode:** TODO (e.g. Swift 6, strict concurrency complete)
- **UI framework:** SwiftUI
- **Persistence:** TODO (SwiftData / Core Data / files / none)
- **Dependencies:** TODO (Swift Package Manager; list the important ones)

## Architecture

TODO: The key decisions and the reason for each. For example:

- TODO: App structure (e.g. feature folders, MVVM with `@Observable` view models)
- TODO: Data layer (e.g. SwiftData store behind a repository protocol)
- TODO: Networking (e.g. one `APIClient` actor, async/await)
- TODO: How dependencies are injected

## Build and test

```bash
# TODO: replace scheme and destination
xcodebuild -workspace Parse.xcworkspace -scheme ParseSwift -destination 'platform=iOS Simulator,name=iPhone 16' build
xcodebuild -workspace Parse.xcworkspace -scheme ParseSwift -destination 'platform=iOS Simulator,name=iPhone 16' test
```

- **Test framework:** TODO (Swift Testing / XCTest)
- Run the relevant test command before claiming a task is done.

## Swift conventions

- Follow modern SwiftUI patterns.
- Prefer Swift Concurrency (async/await) over completion handlers.
- Do not silence concurrency diagnostics with `@unchecked Sendable`,
  `nonisolated(unsafe)`, or `@preconcurrency` without a comment explaining
  why it is safe.
- Prefer structures over classes (value types over reference types) for
  concrete data structures, unless reference semantics or subclassing is
  necessary.
- Prefer protocol-oriented design over class inheritance; use classes only
  where a reference type is required.
- Mark classes `final` unless inheritance is intended.
- Use dependency injection for testability.
- Keep view models on `@MainActor` and use `@Observable` or `ObservableObject`.
- No force unwraps, `try!`, or `as!` outside tests and previews.
- Use `Logger` (os), not `print`, for diagnostics.
- New logic comes with tests. New screens come with a `#Preview`.

## Accessibility and localization

- Every interactive control has an accessibility label; layouts support
  Dynamic Type.
- User-facing strings are localized through the String Catalog.
- **Supported languages:** TODO

## Data and dependencies

- Changes to persisted models include a migration path.
- New Swift packages need a reason in the PR description and a pinned
  version or range. `Package.resolved` is committed.
- Secrets never go in source, plists, or committed xcconfig files.
  TODO: where they come from instead.

## Pull requests and commits

Pull request titles follow
[Conventional Commits 1.0.0](https://www.conventionalcommits.org/en/v1.0.0/):
`<type>[(scope)][!]: <description>`, for example
`feat(onboarding): add passkey sign-in`.

- Types: `feat`, `fix`, `docs`, `style`, `refactor`, `perf`, `test`, `build`,
  `ci`, `chore`, `revert`. Add `!` before the colon for a breaking change.
- Scopes used in this project: TODO (e.g. feature or target names).
- PRs are squash-merged, so the title becomes the commit message. The review
  workflow renames a title that does not conform.
- Reference the issue a PR resolves (`Closes #12`) so the reviewer can check
  the change against it.

## CHANGELOG.md

Every pull request with a user-facing change adds an entry to `CHANGELOG.md`
in the same PR, under the unreleased section at the top, in the style of the
entries already there.

- Needs an entry: `feat`, `fix`, `perf`, and any breaking change (`!`).
- No entry needed: `docs`, `style`, `refactor`, `test`, `build`, `ci`,
  `chore`, unless users would notice the change.

## Quirks and gotchas

TODO: Anything that has bitten someone before.

## Code review

Pull requests are reviewed automatically by Claude
(`.github/workflows/claude-code-review.yml`). The reviewer's standards and
voice are defined in `.github/claude/swift-reviewer.md`; the conventions above are
what it checks against. It reviews by reading; building and testing are left
to the CI checks. Mention `@claude` in a PR or issue comment to ask a
follow-up question or request another review.

When reviewing, do not create or modify files, including `CHANGELOG.md`;
suggest the entry to the author instead.
