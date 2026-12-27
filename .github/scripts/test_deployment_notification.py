import unittest
from unittest.mock import patch

from deployment_notification import build_payload, compare_commits, previous_verified_sha


REPO = "https://github.com/team-way-point/way-server"
RUN = f"{REPO}/actions/runs/50453003604"
PR_41 = ("3862ad11b714f9e56d0c28974b2395c9fbfe96aa", "[Docs] 픽업 조회 API Swagger 문서화 (#41)")
PR_42 = ("7494410cd61ec76c4bfaace61a8dd8356a54b4d4", "[Refactor] 픽업 ID를 64비트 정수로 통일 (#42)")
PR_47 = ("2f6e4aeafaf2aa675cc74a968b062bcaa290ac37", "[Feat] 익명 운전자 계정과 픽업 소유 관계 추가 (#47)")
PR_49 = ("faf22fc5c6fbe050594944fe7e5845ce6c1119e9", "[Feat] Discord 웹훅으로 WAY 서버 배포 완료 알림 전송 (#49)")


def payload(previous, commits, current=PR_49):
    return build_payload(REPO, "13", RUN, current, previous, commits)


class DeploymentHistoryTest(unittest.TestCase):
    @patch("deployment_notification.github_api")
    def test_latest_verified_attempt_from_cd_is_the_baseline(self, api):
        def marker(run_id, attempt, sha, time):
            return {
                "id": run_id, "created_at": time, "expired": False,
                "name": f"verified-way-server-{attempt}-{sha}",
                "workflow_run": {"id": run_id},
            }

        # workflow_run 실행의 head_branch는 배포한 브랜치가 아니라 기본 브랜치다.
        cd = {"path": ".github/workflows/cd.yml", "event": "workflow_run", "head_branch": "develop"}
        first = marker(12, 1, PR_47[0], "2026-12-06T11:00:00Z")
        retry = marker(11, 2, PR_42[0], "2026-12-19T06:00:00Z")
        other_workflow = marker(13, 1, PR_49[0], "2026-12-19T07:00:00Z")
        api.side_effect = [
            [{"artifacts": [first, other_workflow]}, {"artifacts": [retry]}],
            {**cd, "path": ".github/workflows/ci.yml"},
            cd,
        ]
        self.assertEqual(previous_verified_sha("way-server"), PR_42[0])
        api.assert_called_with("actions/runs/11")

    @patch("deployment_notification.github_api")
    def test_first_deployment_and_redeployment_do_not_need_a_compare_request(self, api):
        self.assertIsNone(compare_commits(None, PR_49[0]))
        self.assertEqual(compare_commits(PR_49[0], PR_49[0]), [])
        api.assert_not_called()

    @patch("deployment_notification.github_api")
    def test_complete_range_includes_all_pages_and_omits_commit_bodies(self, api):
        api.return_value = [
            {
                "status": "ahead", "total_commits": 2,
                "commits": [{"sha": sha, "parents": [{}], "commit": {"message": title + "\n\n본문"}}],
            }
            for sha, title in (PR_47, PR_49)
        ]
        self.assertEqual(compare_commits(PR_42[0], PR_49[0]), [PR_47, PR_49])
        api.return_value.pop()
        self.assertIsNone(compare_commits(PR_42[0], PR_49[0]))

    @patch("deployment_notification.github_api")
    def test_release_merge_commit_is_not_listed_as_a_change(self, api):
        def commit(sha, title, parent_count):
            return {"sha": sha, "parents": [{}] * parent_count, "commit": {"message": title}}

        api.return_value = [{
            "status": "ahead", "total_commits": 2,
            "commits": [commit(*PR_49, 1), commit("a" * 40, "Merge pull request #61", 2)],
        }]
        self.assertEqual(compare_commits(PR_47[0], "a" * 40), [PR_49])


class DeploymentNotificationTest(unittest.TestCase):
    def test_single_change_links_to_pr_and_run(self):
        content = payload(PR_47[0], [PR_49])["content"]
        self.assertIn("변경 1건", content)
        self.assertIn("Discord 웹훅으로 WAY 서버 배포 완료 알림 전송", content)
        self.assertIn(f"{REPO}/pull/49", content)
        self.assertIn(RUN, content)

    def test_failed_deployment_is_included_in_next_verified_range(self):
        content = payload(PR_42[0], [PR_47, PR_49])["content"]
        self.assertIn("변경 2건", content)
        self.assertEqual(content.count(f"{REPO}/pull/47"), 1)
        self.assertEqual(content.count(f"{REPO}/pull/49"), 1)
        self.assertIn(f"{REPO}/compare/{PR_42[0]}...{PR_49[0]}", content)

    def test_only_latest_three_changes_are_listed(self):
        base = "614b9e16a0e38ea5b8d00ff44435a1f7ae59636b"
        content = payload(base, [PR_41, PR_42, PR_47, PR_49])["content"]
        self.assertIn("변경 4건", content)
        self.assertIn("외 1건", content)
        self.assertNotIn("/pull/41", content)
        for number in (42, 47, 49):
            self.assertIn(f"{REPO}/pull/{number}", content)

    def test_unavailable_range_only_identifies_latest_change(self):
        content = payload(None, None)["content"]
        self.assertIn("전체 변경 범위 미확인", content)
        self.assertIn(f"{REPO}/pull/49", content)
        self.assertNotIn("변경 1건", content)
        self.assertNotIn("/compare/", content)

    def test_same_revision_is_a_redeployment(self):
        content = payload(PR_49[0], [])["content"]
        self.assertIn("재배포", content)
        self.assertIn("변경 0건", content)
        self.assertNotIn("/pull/", content)

    def test_unlinked_commit_uses_commit_url(self):
        direct = (PR_49[0], "문서 링크 정리")
        content = payload(PR_47[0], [direct], direct)["content"]
        self.assertIn("문서 링크 정리", content)
        self.assertIn(f"{REPO}/commit/{direct[0]}", content)
        self.assertNotIn("/pull/", content)

    def test_long_titles_preserve_links_and_disable_mentions(self):
        commits = [
            (sha, "@everyone " + "가" * 2000 + f" (#{n})")
            for n, (sha, _) in [(42, PR_42), (47, PR_47), (49, PR_49)]
        ]
        result = payload(PR_41[0], commits, commits[-1])
        self.assertLessEqual(len(result["content"]), 2000)
        self.assertIn(f"{REPO}/pull/49", result["content"])
        self.assertIn(RUN, result["content"])
        self.assertEqual(result["allowed_mentions"]["parse"], [])


if __name__ == "__main__":
    unittest.main()
