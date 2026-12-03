import Foundation
import Testing
@testable import GitPulseCore

struct DashboardDecodingTests {
    private func decode() throws -> Dashboard {
        try GitHubClient.decodeDashboard(fixture("dashboard"))
    }

    @Test func decodesViewer() throws {
        #expect(try decode().viewer == "octocat")
    }

    @Test func myPullRequestsDedupeAuthoredAndAssignedNewestFirst() throws {
        let dashboard = try decode()
        #expect(dashboard.myPRs.map(\.id) == ["PR_B", "PR_A"])
    }

    @Test func mapsPullRequestFields() throws {
        let pr = try #require(try decode().myPRs.first { $0.id == "PR_A" })
        #expect(pr.number == 101)
        #expect(pr.title == "Add dark mode toggle")
        #expect(pr.url == URL(string: "https://github.com/acme/web/pull/101"))
        #expect(pr.repository == "acme/web")
        #expect(pr.author == "octocat")
        #expect(pr.headBranch == "feature/dark-mode")
        #expect(pr.isDraft == false)
        #expect(pr.isMerged == false)
        #expect(pr.reviewDecision == .approved)
        #expect(pr.checkState == .success)
        #expect(pr.labels == [PullRequest.Label(name: "ui", color: "1d76db")])
        #expect(pr.commentCount == 4)
        #expect(pr.additions == 120)
        #expect(pr.deletions == 8)
        #expect(pr.createdAt == date("2026-01-10T09:00:00Z"))
        #expect(pr.updatedAt == date("2026-01-12T10:00:00Z"))
    }

    @Test func mapsDraftMergeQueueAndCreatedAtFallback() throws {
        let pr = try #require(try decode().myPRs.first { $0.id == "PR_B" })
        #expect(pr.isDraft)
        #expect(pr.isInMergeQueue)
        #expect(pr.mergeQueueState == "QUEUED")
        #expect(pr.checkState == .pending)
        #expect(pr.author == "ghost")
        #expect(pr.createdAt == pr.updatedAt)
    }

    @Test func activityMergesCommentsReviewsAndInlineThreadsOldestFirst() throws {
        let pr = try #require(try decode().myPRs.first { $0.id == "PR_A" })
        #expect(pr.activity == [
            .init(kind: .comment, author: "hubot", createdAt: date("2026-01-11T08:00:00Z")),
            .init(kind: .comment, author: "monalisa", createdAt: date("2026-01-11T12:00:00Z")),
            .init(kind: .review(state: "APPROVED"), author: "monalisa", createdAt: date("2026-01-12T09:00:00Z")),
        ])
    }

    /// PR_A from the fixture with the given reviews and review-thread comments.
    private func prA(reviews: [[String: Any]], threadComments: [[String: Any]]) throws -> PullRequest {
        var envelope = try #require(try JSONSerialization.jsonObject(with: fixture("dashboard")) as? [String: Any])
        var data = try #require(envelope["data"] as? [String: Any])
        var mine = try #require(data["mine"] as? [String: Any])
        var nodes = try #require(mine["nodes"] as? [Any])
        var node = try #require(nodes.first as? [String: Any])
        node["comments"] = ["nodes": []]
        node["reviews"] = ["nodes": reviews]
        node["reviewThreads"] = ["nodes": [["comments": ["nodes": threadComments]]]]
        nodes[0] = node
        mine["nodes"] = nodes
        data["mine"] = mine
        envelope["data"] = data
        let dashboard = try GitHubClient.decodeDashboard(JSONSerialization.data(withJSONObject: envelope))
        return try #require(dashboard.myPRs.first { $0.id == node["id"] as? String })
    }

    @Test func reviewWithInlineCommentsIsOneEvent() throws {
        let pr = try prA(
            reviews: [["id": "R1", "author": ["login": "monalisa"], "state": "APPROVED", "submittedAt": "2026-01-12T09:00:00Z"]],
            threadComments: [
                ["author": ["login": "monalisa"], "createdAt": "2026-01-12T08:50:00Z", "pullRequestReview": ["id": "R1"]],
                ["author": ["login": "monalisa"], "createdAt": "2026-01-12T08:55:00Z", "pullRequestReview": ["id": "R1"]],
            ]
        )
        #expect(pr.activity == [.init(kind: .review(state: "APPROVED"), author: "monalisa", createdAt: date("2026-01-12T09:00:00Z"))])
    }

    @Test func threadReplyIsOneCommentEvent() throws {
        let pr = try prA(
            reviews: [["id": "R2", "author": ["login": "hubot"], "state": "COMMENTED", "submittedAt": "2026-01-13T10:00:00Z"]],
            threadComments: [["author": ["login": "hubot"], "createdAt": "2026-01-13T10:00:00Z", "pullRequestReview": ["id": "R2"]]]
        )
        #expect(pr.activity.count == 1)
        #expect(pr.activity.first.map { NotificationEvent.activity($0).subtitle } == "@hubot commented")
    }

    @Test func commentWhoseReviewIsNotFetchedStillCounts() throws {
        let pr = try prA(
            reviews: [],
            threadComments: [["author": ["login": "hubot"], "createdAt": "2026-01-13T10:00:00Z", "pullRequestReview": ["id": "R_OLD"]]]
        )
        #expect(pr.activity == [.init(kind: .comment, author: "hubot", createdAt: date("2026-01-13T10:00:00Z"))])
    }

    @Test func reviewRequestsApplyPaneRules() throws {
        // PR_C: requested + commented (deduped). PR_E: viewer's latest review is CHANGES_REQUESTED.
        // PR_D: approved, then a comment-only review. PR_F: approval only in latestOpinionatedReviews.
        // PR_A: already in My pull requests.
        #expect(try decode().reviewRequests.map(\.id) == ["PR_E", "PR_C"])
    }

    @Test func requestedReviewIDsComeOnlyFromReviewRequestedSearch() throws {
        // PR_C is requested; PR_A is requested but already in My pull requests; PR_E is only reviewed.
        #expect(try decode().requestedReviewIDs == ["PR_C"])
    }

    @Test func approvedPullRequestReturnsWhenReviewIsRequestedAgain() throws {
        var envelope = try #require(try JSONSerialization.jsonObject(with: fixture("dashboard")) as? [String: Any])
        var data = try #require(envelope["data"] as? [String: Any])
        let reviewed = try #require(data["reviewed"] as? [String: Any])
        let approved = try #require((reviewed["nodes"] as? [[String: Any]])?.first { $0["id"] as? String == "PR_D" })
        var requested = try #require(data["reviews"] as? [String: Any])
        requested["nodes"] = (requested["nodes"] as? [Any] ?? []) + [approved]
        data["reviews"] = requested
        envelope["data"] = data

        let dashboard = try GitHubClient.decodeDashboard(JSONSerialization.data(withJSONObject: envelope))
        #expect(dashboard.reviewRequests.map(\.id).sorted() == ["PR_C", "PR_D", "PR_E"])
    }

    @Test func recentlyMergedCombinesSearchesAndTrackedMergedNodes() throws {
        let merged = try decode().recentlyMerged
        #expect(merged.map(\.id) == ["PR_M2", "PR_M1"])
        #expect(merged.allSatisfy { $0.isMerged })
        #expect(merged.map(\.mergedAt) == [date("2026-01-10T09:00:00Z"), date("2026-01-08T10:00:00Z")])
    }

    /// The dashboard fixture with `issueCount` set on the given searches.
    private func withIssueCounts(_ counts: [String: Int]) throws -> Data {
        var envelope = try #require(try JSONSerialization.jsonObject(with: fixture("dashboard")) as? [String: Any])
        var data = try #require(envelope["data"] as? [String: Any])
        for (search, count) in counts {
            var result = try #require(data[search] as? [String: Any])
            result["issueCount"] = count
            data[search] = result
        }
        envelope["data"] = data
        return try JSONSerialization.data(withJSONObject: envelope)
    }

    @Test func searchesWithMoreMatchesThanReturnedMarkTheirPaneTruncated() throws {
        let complete = try GitHubClient.decodeDashboard(withIssueCounts(["mine": 1, "commented": 1]))
        #expect(!complete.myPRsTruncated)
        #expect(!complete.reviewRequestsTruncated)

        let capped = try GitHubClient.decodeDashboard(withIssueCounts(["commented": 250]))
        #expect(!capped.myPRsTruncated)
        #expect(capped.reviewRequestsTruncated)

        let cappedMine = try GitHubClient.decodeDashboard(withIssueCounts(["assigned": 75]))
        #expect(cappedMine.myPRsTruncated)
        #expect(!cappedMine.reviewRequestsTruncated)
    }

    /// The dashboard fixture with `tracked` replaced and the given GraphQL errors added.
    private func partialResponse(tracked: [Any], errors: [[String: Any]]) throws -> Data {
        var envelope = try #require(try JSONSerialization.jsonObject(with: fixture("dashboard")) as? [String: Any])
        var data = try #require(envelope["data"] as? [String: Any])
        data["tracked"] = tracked
        envelope["data"] = data
        envelope["errors"] = errors
        return try JSONSerialization.data(withJSONObject: envelope)
    }

    @Test func decodesRateLimit() throws {
        let json = try #require(String(data: fixture("dashboard"), encoding: .utf8))
            .replacingOccurrences(of: #""viewer": { "login": "octocat" },"#, with: #""viewer": { "login": "octocat" }, "rateLimit": { "limit": 5000, "remaining": 4321, "resetAt": "2026-01-10T12:00:00Z" },"#)
        let rateLimit = try #require(try GitHubClient.decodeDashboard(Data(json.utf8)).rateLimit)
        #expect(rateLimit == Dashboard.RateLimit(limit: 5000, remaining: 4321, resetAt: date("2026-01-10T12:00:00Z")))
        #expect(try GitHubClient.decodeDashboard(fixture("dashboard")).rateLimit == nil)
    }

    @Test func decodesHeadCommit() throws {
        let json = try #require(String(data: fixture("dashboard"), encoding: .utf8))
            .replacingOccurrences(of: #""statusCheckRollup": { "state": "SUCCESS" }"#, with: #""oid": "abc123", "statusCheckRollup": { "state": "SUCCESS" }"#)
        let pr = try #require(try GitHubClient.decodeDashboard(Data(json.utf8)).myPRs.first { $0.id == "PR_A" })
        #expect(pr.headCommit == "abc123")
    }

    @Test func unknownGitHubEnumValuesDecodeAsNil() throws {
        let json = try #require(String(data: fixture("dashboard"), encoding: .utf8))
            .replacingOccurrences(of: #""reviewDecision": "APPROVED""#, with: #""reviewDecision": "SOMETHING_NEW""#)
            .replacingOccurrences(of: #""statusCheckRollup": { "state": "SUCCESS" }"#, with: #""statusCheckRollup": { "state": "SOMETHING_NEW" }"#)
        let pr = try #require(try GitHubClient.decodeDashboard(Data(json.utf8)).myPRs.first { $0.id == "PR_A" })
        #expect(pr.reviewDecision == nil)
        #expect(pr.checkState == nil)
    }

    @Test func unresolvableTrackedPullRequestIsIgnored() throws {
        let data = try partialResponse(tracked: [NSNull()], errors: [[
            "type": "NOT_FOUND",
            "path": ["tracked", 0],
            "message": "Could not resolve to a node with the global id of 'PR_GONE'",
        ]])
        let dashboard = try GitHubClient.decodeDashboard(data)
        #expect(dashboard.myPRs.map(\.id) == ["PR_B", "PR_A"])
    }

    @Test func partialErrorsOutsideTrackedStillThrow() throws {
        let data = try partialResponse(tracked: [], errors: [[
            "path": ["mine"],
            "message": "Search failed",
        ]])
        #expect(throws: GitHubError.graphQL(["Search failed"])) {
            try GitHubClient.decodeDashboard(data)
        }
    }

    @Test func graphQLErrorsThrow() throws {
        let data = Data(#"{"data": null, "errors": [{"message": "Something broke"}]}"#.utf8)
        #expect(throws: GitHubError.graphQL(["Something broke"])) {
            try GitHubClient.decodeDashboard(data)
        }
    }

    @Test func emptyPayloadThrows() throws {
        #expect(throws: GitHubError.graphQL(["empty response"])) {
            try GitHubClient.decodeDashboard(Data(#"{"data": null}"#.utf8))
        }
    }
}

struct GitHubErrorTests {
    @Test func usesGitHubMessageWhenPresent() {
        let error = GitHubError.http(status: 401, body: Data(#"{"message": "Bad credentials"}"#.utf8))
        #expect(error.localizedDescription == "GitHub returned HTTP 401: Bad credentials")
    }

    @Test func omitsNonJSONBodies() {
        let error = GitHubError.http(status: 502, body: Data("<html>secret upstream page</html>".utf8))
        #expect(error.localizedDescription == "GitHub returned HTTP 502")
    }

    private func response(_ headers: [String: String]) -> HTTPURLResponse {
        HTTPURLResponse(url: URL(string: "https://api.github.com/graphql")!, statusCode: 200, httpVersion: nil, headerFields: headers)!
    }

    @Test func exhaustedBudgetResumesAtReset() {
        let now = Date(timeIntervalSince1970: 1_000)
        let headers = ["x-ratelimit-remaining": "0", "x-ratelimit-reset": "4600"]
        #expect(GitHubClient.rateLimitResume(from: response(headers), now: now) == Date(timeIntervalSince1970: 4_600))
    }

    @Test func retryAfterResumesAfterDelay() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(GitHubClient.rateLimitResume(from: response(["retry-after": "60"]), now: now) == Date(timeIntervalSince1970: 1_060))
    }

    @Test func remainingBudgetIsNotRateLimited() {
        let headers = ["x-ratelimit-remaining": "12", "x-ratelimit-reset": "4600"]
        #expect(GitHubClient.rateLimitResume(from: response(headers), now: Date()) == nil)
    }
}
