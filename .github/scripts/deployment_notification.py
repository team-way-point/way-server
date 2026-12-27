"""직전 검증 버전과 이번 배포를 비교해 Discord 메시지를 만든다."""

import json
import os
import re
import subprocess
import sys

CHANGE_LIMIT = 3
TITLE_LIMIT = 120
SUPPRESS_EMBEDS = 4


def github_api(path, *, paginate=False):
    command = ["gh", "api", f"repos/{os.environ['GITHUB_REPOSITORY']}/{path}"]
    if paginate:
        command.extend(["--paginate", "--slurp"])
    return json.loads(subprocess.check_output(command, timeout=15))


def previous_verified_sha(service):
    # 재실행도 별도 배포이므로 실행 번호 대신 검증 기록 생성 시각을 사용한다.
    pages = github_api("actions/artifacts?per_page=100", paginate=True)
    artifacts = [artifact for page in pages for artifact in page["artifacts"]]
    artifacts.sort(key=lambda item: (item["created_at"], item["id"]), reverse=True)
    marker = re.compile(rf"verified-{re.escape(service)}-\d+-([0-9a-f]{{40}})")
    for artifact in artifacts:
        match = marker.fullmatch(artifact["name"])
        if not match:
            continue
        run = github_api(f"actions/runs/{artifact['workflow_run']['id']}")
        # workflow_run은 기본 브랜치의 cd.yml만 실행하고 head_branch도 기본 브랜치로 남는다.
        # 배포 대상은 cd.yml의 트리거가 main으로 제한하므로 여기서 브랜치를 비교하지 않는다.
        if run["path"] == ".github/workflows/cd.yml" and run["event"] == "workflow_run":
            return None if artifact["expired"] else match.group(1)
    return None


def compare_commits(previous_sha, current_sha):
    if previous_sha is None:
        return None
    if previous_sha == current_sha:
        return []

    pages = github_api(f"compare/{previous_sha}...{current_sha}?per_page=100", paginate=True)
    items = [item for page in pages for item in page["commits"]]
    # 롤백이나 일부만 조회된 이력을 신규 변경 목록으로 표시하지 않는다.
    if not items or pages[0]["status"] != "ahead" or len(items) != pages[0]["total_commits"]:
        return None
    # 릴리스 병합 커밋은 변경 건수와 목록에서 뺀다.
    return [
        (item["sha"], item["commit"]["message"].partition("\n")[0])
        for item in items if len(item["parents"]) < 2
    ]


def change_line(repo_url, sha, title):
    pr = re.search(r" \(#([0-9]{1,10})\)$", title)
    if pr:
        link = f"[#{pr[1]}]({repo_url}/pull/{pr[1]})"
        title = title[:pr.start()]
    else:
        link = f"[{sha[:7]}]({repo_url}/commit/{sha})"
    title = re.sub(r"^\[(Feat|Fix|Chore|Docs|Refactor)\]\s*", "", title)
    if len(title) > TITLE_LIMIT:
        title = title[:TITLE_LIMIT - 1] + "…"
    title = re.sub(r"([\\*_~|`<>\[\]])", r"\\\1", title)
    return f"{link} {title}"


def build_payload(repo_url, run_number, run_url, current, previous_sha, commits):
    current_sha, current_title = current
    links = [
        f"[배포 기록 #{run_number}]({run_url})",
        f"[{current_sha[:7]}]({repo_url}/commit/{current_sha})",
    ]
    if commits is None:
        lines = [
            "✅ WAY 서버 배포 완료 · 전체 변경 범위 미확인",
            "마지막 변경 · " + change_line(repo_url, current_sha, current_title),
        ]
    elif not commits:
        lines = ["✅ WAY 서버 재배포 완료 · 소스 변경 0건"]
    else:
        lines = [f"✅ WAY 서버 배포 완료 · 변경 {len(commits)}건"]
        lines.extend(change_line(repo_url, sha, title) for sha, title in commits[-CHANGE_LIMIT:])
        if len(commits) > CHANGE_LIMIT:
            lines.append(f"외 {len(commits) - CHANGE_LIMIT}건")
        links.insert(0, f"[전체 변경 보기]({repo_url}/compare/{previous_sha}...{current_sha})")

    lines.append(" · ".join(links))
    return {"content": "\n".join(lines), "allowed_mentions": {"parse": []}, "flags": SUPPRESS_EMBEDS}


def main():
    sha = os.environ["CI_SHA"]
    title = subprocess.check_output(["git", "log", "-1", "--format=%s", sha], text=True).strip()
    repo_url = f"{os.environ['GITHUB_SERVER_URL']}/{os.environ['GITHUB_REPOSITORY']}"
    run_url = (
        f"{repo_url}/actions/runs/{os.environ['GITHUB_RUN_ID']}"
        f"/attempts/{os.environ['GITHUB_RUN_ATTEMPT']}"
    )
    try:
        previous = previous_verified_sha(os.environ["ECS_SERVICE"])
        commits = compare_commits(previous, sha)
    except (subprocess.SubprocessError, OSError, ValueError, KeyError, TypeError) as error:
        print(f"::warning::Could not determine the deployment range ({type(error).__name__}).", file=sys.stderr)
        previous, commits = None, None
    payload = build_payload(repo_url, os.environ["GITHUB_RUN_NUMBER"], run_url, (sha, title), previous, commits)
    print(json.dumps(payload, ensure_ascii=False))


if __name__ == "__main__":
    main()
