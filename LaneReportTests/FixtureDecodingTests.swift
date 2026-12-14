import XCTest

final class FixtureDecodingTests: XCTestCase {

    func testGitHubRunsDecode() throws {
        let json = """
        {"workflow_runs": [{
          "id": 1234,
          "name": "ci",
          "head_branch": "main",
          "head_sha": "abcdef1234567890",
          "status": "completed",
          "conclusion": "success",
          "html_url": "https://github.com/x/y/actions/runs/1234",
          "run_number": 42,
          "run_started_at": "2026-11-30T10:00:00Z",
          "updated_at": "2026-11-30T10:05:00Z"
        }]}
        """
        let runs = try APIClientDefaults.decoder.decode(
            GitHubProvider.WorkflowRuns.self, from: Data(json.utf8))
        let run = try XCTUnwrap(runs.workflow_runs.first)
        XCTAssertEqual(run.name, "ci")
        XCTAssertEqual(run.head_branch, "main")
        XCTAssertEqual(run.status, "completed")
        XCTAssertEqual(run.conclusion, "success")
        XCTAssertEqual(run.run_number, 42)
        XCTAssertNotNil(run.updated_at)
    }

    func testGitHubWorkflowsDecode() throws {
        let json = """
        {"total_count": 2, "workflows": [
          {"id": 41, "name": "CI", "state": "active",
           "path": ".github/workflows/ci.yml"},
          {"id": 42, "name": "Release", "state": "active",
           "path": ".github/workflows/release.yml"}
        ]}
        """
        let res = try APIClientDefaults.decoder.decode(
            GitHubProvider.Workflows.self, from: Data(json.utf8))
        XCTAssertEqual(res.total_count, 2)
        XCTAssertEqual(res.workflows.map(\.name), ["CI", "Release"])
        XCTAssertEqual(res.workflows[1].id, 42)
    }

    /// Shape verified against Forgejo 15 on git.abc-lab.dev.
    func testForgejoWrappedRunsDecode() throws {
        let json = """
        {"total_count": 22, "workflow_runs": [{
          "id": 22,
          "status": "success",
          "title": "feat: partial gig dates",
          "workflow_id": "deploy.yaml",
          "prettyref": "main",
          "html_url": "https://git.abc-lab.dev/a/b/actions/runs/22",
          "event": "push",
          "commit_sha": "1875d5698d779e78c5aafe0ccc30ab9a125875a0",
          "index_in_repo": 22,
          "started": "2026-11-27T11:02:16Z",
          "stopped": "2026-11-27T11:02:47Z",
          "created": "2026-11-27T11:02:16Z",
          "updated": "2026-11-27T11:02:47Z"
        }]}
        """
        let list = try APIClientDefaults.decoder.decode(
            ForgejoProvider.RunList.self, from: Data(json.utf8))
        let run = try XCTUnwrap(list.runs.first)
        XCTAssertEqual(run.status, "success")
        XCTAssertEqual(run.sha, "1875d5698d779e78c5aafe0ccc30ab9a125875a0")
        XCTAssertEqual(run.branch, "main")
        XCTAssertEqual(run.workflow, "deploy.yaml")
        XCTAssertEqual(run.number, 22)
        XCTAssertEqual(run.label, "feat: partial gig dates")
        XCTAssertNotNil(run.stamp)
    }

    func testForgejoBareArrayRunsDecode() throws {
        let json = """
        [{"id": 3, "status": "running", "title": "ci",
          "head_branch": "develop", "head_sha": "aaaabbbb",
          "run_number": 5, "created_at": "2026-11-30T08:00:00Z"}]
        """
        let list = try APIClientDefaults.decoder.decode(
            ForgejoProvider.RunList.self, from: Data(json.utf8))
        let run = try XCTUnwrap(list.runs.first)
        XCTAssertEqual(run.status, "running")
        XCTAssertEqual(run.label, "ci")
        XCTAssertEqual(run.number, 5)
        XCTAssertEqual(run.sha, "aaaabbbb")
    }

    func testGitHubJobsDecode() throws {
        let json = """
        {"total_count": 2, "jobs": [
          {"id": 100, "name": "test",
           "status": "completed", "conclusion": "success",
           "started_at": "2026-11-30T10:00:00Z",
           "completed_at": "2026-11-30T10:02:30Z",
           "html_url": "https://github.com/x/y/actions/runs/1/job/100"},
          {"id": 101, "name": "deploy",
           "status": "in_progress", "conclusion": null,
           "started_at": "2026-11-30T10:03:00Z",
           "completed_at": null,
           "html_url": "https://github.com/x/y/actions/runs/1/job/101"}
        ]}
        """
        let res = try APIClientDefaults.decoder.decode(
            GitHubProvider.JobsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(res.jobs.count, 2)
        let first = try XCTUnwrap(res.jobs.first)
        XCTAssertEqual(first.name, "test")
        XCTAssertEqual(try XCTUnwrap(first.duration), 150, accuracy: 0.5)
        XCTAssertNil(res.jobs[1].duration)
    }

    func testCloudflareScriptsDecode() throws {
        let json = """
        {"success": true, "errors": [],
         "result": [{"id": "brain", "tag": "abc123tag",
                     "modified_on": "2026-11-29T12:00:00.000Z"}]}
        """
        let env = try APIClientDefaults.decoder.decode(
            CloudflareProvider.Envelope<[CloudflareProvider.Script]>.self,
            from: Data(json.utf8))
        let script = try XCTUnwrap(env.result?.first)
        XCTAssertEqual(script.id, "brain")
        XCTAssertEqual(script.tag, "abc123tag")
    }

    func testCloudflareDeploymentsDecode() throws {
        let json = """
        {"success": true, "errors": [], "result": {"deployments": [{
          "id": "dep-1",
          "created_on": "2026-11-30T11:00:00.000000Z",
          "source": "wrangler",
          "versions": [{"version_id": "ver-9f8e7d6c", "percentage": 100}]
        }]}}
        """
        let env = try APIClientDefaults.decoder.decode(
            CloudflareProvider.Envelope<CloudflareProvider.Deployments>.self,
            from: Data(json.utf8))
        let dep = try XCTUnwrap(env.result?.deployments.first)
        XCTAssertEqual(dep.source, "wrangler")
        XCTAssertEqual(dep.versions?.first?.percentage, 100)
        XCTAssertNotNil(dep.created_on)
    }

    func testCloudflareBuildsDecode() throws {
        let json = """
        {"success": true, "errors": [], "result": [{
          "build_uuid": "uuid-1",
          "build_outcome": "fail",
          "status": "completed",
          "created_on": "2026-11-30T10:30:00.000000Z",
          "build_trigger_metadata": {"branch": "main", "commit_hash": "ffeeddcc"}
        }]}
        """
        let env = try APIClientDefaults.decoder.decode(
            CloudflareProvider.Envelope<[CloudflareProvider.Build]>.self,
            from: Data(json.utf8))
        let build = try XCTUnwrap(env.result?.first)
        XCTAssertEqual(build.build_outcome, "fail")
        XCTAssertEqual(build.build_trigger_metadata?.branch, "main")
    }

    func testFractionalSecondsDates() {
        XCTAssertNotNil(ISO8601Parser.parse("2026-11-30T10:00:00Z"))
        XCTAssertNotNil(ISO8601Parser.parse("2026-11-30T10:00:00.123456Z"))
    }
}
