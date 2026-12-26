import contextlib
import io
import unittest
from unittest.mock import patch

from jira_issue_sync import main, sync

ISSUE = {
    "number": 54,
    "title": "[Chore] Flyway 도입과 배포 환경 스키마 검증 설정",
    "html_url": "https://github.com/team-way-point/way-server/issues/54",
    "user": {"login": "jwon0523"},
}


@patch("jira_issue_sync.jira_api")
@patch("jira_issue_sync.github_api")
class JiraIssueSyncTest(unittest.TestCase):
    def test_issue_by_a_writer_creates_a_ticket_linked_by_label(self, github, jira):
        github.side_effect = [ISSUE, {"permission": "admin"}]
        jira.side_effect = [{"issues": []}, {"key": "WAY-38"}]

        self.assertIn("WAY-38", sync(54, "issues"))

        fields = jira.call_args.args[1]["fields"]
        self.assertEqual(fields["summary"], "Flyway 도입과 배포 환경 스키마 검증 설정")
        self.assertEqual(fields["labels"], ["backend", "github-sync", "gh-way-server-54"])
        link = fields["description"]["content"][0]["content"][1]
        self.assertEqual(link["marks"][0]["attrs"]["href"], ISSUE["html_url"])

    def test_rerun_does_not_create_a_second_ticket(self, github, jira):
        github.return_value = ISSUE
        jira.return_value = {"issues": [{"key": "WAY-38"}]}

        self.assertIn("WAY-38", sync(54, "workflow_dispatch"))

        jira.assert_called_once()
        self.assertIn("gh-way-server-54", jira.call_args.args[0])

    def test_issue_by_an_outsider_never_reaches_jira(self, github, jira):
        github.side_effect = [ISSUE, {"permission": "read"}]

        self.assertIn("건너뜁니다", sync(54, "issues"))

        jira.assert_not_called()

    def test_manual_run_sends_an_outsider_issue(self, github, jira):
        github.return_value = ISSUE
        jira.side_effect = [{"issues": []}, {"key": "WAY-38"}]

        self.assertIn("WAY-38", sync(54, "workflow_dispatch"))

        github.assert_called_once_with("issues/54")

    def test_pull_request_number_is_ignored(self, github, jira):
        github.return_value = {**ISSUE, "pull_request": {}}

        self.assertIn("PR", sync(54, "workflow_dispatch"))

        jira.assert_not_called()

    def test_missing_configuration_fails_the_run(self, github, jira):
        output = io.StringIO()
        with patch.dict("os.environ", {}, clear=True), contextlib.redirect_stdout(output):
            self.assertEqual(main(), 1)

        self.assertIn("JIRA_API_TOKEN", output.getvalue())
        github.assert_not_called()


if __name__ == "__main__":
    unittest.main()
