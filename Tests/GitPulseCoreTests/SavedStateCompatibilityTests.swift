import Foundation
import Testing
@testable import GitPulseCore

/// Saved state exactly as GitPulse v0.1.0 wrote it (default `JSONEncoder`, dates as seconds since 2001).
/// If a model change breaks decoding, these tests fail instead of users silently losing state.
@MainActor
struct SavedStateCompatibilityTests {
    private static let v010State: [String: String] = [
        "lastActivityAt": #"{"A":790000000}"#,
        "unreadURLs": #"["https://github.com/acme/web/pull/A","https://github.com/acme/web/pull/M"]"#,
        "unreadNotifications": #"{"https://github.com/acme/web/pull/A":[{"id":"activity-A-789000000.0","repository":"acme/web","subtitle":"@hubot commented","title":"PR A","createdAt":789000000}]}"#,
        "knownMergedIDs": #"["PR_M"]"#,
        "pendingMergedPullRequests": #"[{"id":"PR_M","number":7,"title":"Merged thing","url":"https://github.com/acme/web/pull/M","repository":"acme/web","author":"octocat","headBranch":"fix","isDraft":false,"isMerged":true,"reviewDecision":"APPROVED","checkState":"SUCCESS","isInMergeQueue":false,"labels":[{"name":"bug","color":"d73a4a"}],"activity":[{"kind":{"comment":{}},"author":"hubot","createdAt":789000000},{"kind":{"review":{"state":"APPROVED"}},"author":"monalisa","createdAt":789000100}],"commentCount":1,"additions":3,"deletions":1,"createdAt":788000000,"updatedAt":789000100}]"#,
        "lastMyPullRequestIDs": #"["A","PR_GONE"]"#,
        "hiddenPullRequests": #"[{"url":"https://github.com/acme/web/pull/H","title":"Hidden one","repository":"acme/web","number":9}]"#,
    ]

    private func v010Defaults() -> UserDefaults {
        let defaults = makeDefaults()
        for (key, json) in Self.v010State {
            defaults.set(Data(json.utf8), forKey: key)
        }
        return defaults
    }

    @Test func v010StateLoadsBeforeTheFirstRefresh() throws {
        let harness = SessionHarness(defaults: v010Defaults())
        let session = harness.session
        let urlA = try #require(URL(string: "https://github.com/acme/web/pull/A"))

        #expect(session.hiddenPullRequests.map(\.number) == [9])
        #expect(session.unreadPRURLs.count == 2)
        #expect(session.unreadNotificationsByURL[urlA]?.map(\.subtitle) == ["@hubot commented"])
    }

    @Test func v010StateSurvivesTheMoveToTheFirstAccount() async throws {
        let defaults = v010Defaults()
        let harness = SessionHarness(defaults: defaults)
        let open = makePR("A", activity: [comment(by: "hubot", at: "2026-02-01T00:00:00Z")])
        await harness.load(makeDashboard(mine: [open]))

        #expect(await harness.source.trackedIDsPerCall.first == ["A", "PR_GONE"])
        // The saved cursor makes the newer comment a banner instead of a silent seed.
        #expect(harness.notifier.posts == [.activity("A", author: "hubot")])
        #expect(harness.dashboard?.myPRs.map(\.id) == ["A", "PR_M"])
        #expect(harness.session.hiddenPullRequests.map(\.number) == [9])
        for key in Self.v010State.keys {
            #expect(defaults.object(forKey: key) == nil)
            #expect(defaults.object(forKey: "accounts.octocat.\(key)") != nil)
        }

        let relaunched = SessionHarness(defaults: defaults)
        await relaunched.load(makeDashboard(mine: [open]))
        #expect(relaunched.dashboard?.myPRs.map(\.id) == ["A", "PR_M"])
        #expect(relaunched.session.hiddenPullRequests.map(\.number) == [9])
    }
}
