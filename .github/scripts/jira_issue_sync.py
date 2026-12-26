"""GitHub 이슈에 연결되는 Jira 티켓을 만든다."""

import base64
import json
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

PROJECT_KEY = "WAY"
ISSUE_TYPE_ID = "10010"  # WAY 프로젝트의 '작업'
AREA_LABEL = "backend"
# Jira 자동화는 gh-way-server-<번호> 라벨로 완료한 티켓의 GitHub 이슈를 찾는다.
LINK_LABEL_PREFIX = "gh-way-server-"
SUMMARY_LIMIT = 255
WRITE_PERMISSIONS = {"admin", "write"}


def github_api(path):
    command = ["gh", "api", f"repos/{os.environ['GITHUB_REPOSITORY']}/{path}"]
    return json.loads(subprocess.check_output(command, timeout=15))


def jira_api(path, body=None):
    credential = f"{os.environ['JIRA_USER_EMAIL']}:{os.environ['JIRA_API_TOKEN']}"
    request = urllib.request.Request(
        f"{os.environ['JIRA_API_URL'].rstrip('/')}/rest/api/3/{path}",
        data=None if body is None else json.dumps(body).encode(),
        headers={
            "Authorization": "Basic " + base64.b64encode(credential.encode()).decode(),
            "Accept": "application/json",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(request, timeout=15) as response:
        return json.load(response)


def find_ticket(link_label):
    query = urllib.parse.urlencode({
        "jql": f'project = {PROJECT_KEY} AND labels = "{link_label}"',
        "fields": "summary",
        "maxResults": 1,
    })
    issues = jira_api(f"search/jql?{query}")["issues"]
    return issues[0]["key"] if issues else None


def ticket_fields(issue):
    title = issue["title"]
    summary = re.sub(r"^\s*\[[^\]]*\]\s*", "", title).strip() or title
    url = issue["html_url"]
    return {
        "project": {"key": PROJECT_KEY},
        "issuetype": {"id": ISSUE_TYPE_ID},
        "summary": summary[:SUMMARY_LIMIT],
        "labels": [AREA_LABEL, "github-sync", f"{LINK_LABEL_PREFIX}{issue['number']}"],
        # 본문은 복사하지 않는다. 내용의 원본은 GitHub 이슈다.
        "description": {
            "type": "doc",
            "version": 1,
            "content": [{
                "type": "paragraph",
                "content": [
                    {"type": "text", "text": "GitHub 이슈: "},
                    {"type": "text", "text": url, "marks": [{"type": "link", "attrs": {"href": url}}]},
                ],
            }],
        },
    }


def sync(number, event_name):
    """티켓을 만들었거나 건너뛴 결과를 한 줄로 반환한다."""
    issue = github_api(f"issues/{number}")
    if "pull_request" in issue:
        return f"#{number}은 PR이라 건너뜁니다."
    # 공개 저장소라 누구나 이슈를 만들 수 있다. 직접 실행은 쓰기 권한자만 할 수 있어 다시 확인하지 않는다.
    if event_name == "issues":
        author = issue["user"]["login"]
        if github_api(f"collaborators/{author}/permission")["permission"] not in WRITE_PERMISSIONS:
            return f"#{number} 작성자에게 저장소 쓰기 권한이 없어 건너뜁니다."

    fields = ticket_fields(issue)
    existing = find_ticket(f"{LINK_LABEL_PREFIX}{number}")
    if existing:
        return f"#{number}은 이미 {existing}에 연결되어 있습니다."
    created = jira_api("issue", {"fields": fields})
    return f"#{number}의 Jira 티켓 {created['key']}를 만들었습니다."


def main():
    missing = [name for name in ("JIRA_API_URL", "JIRA_USER_EMAIL", "JIRA_API_TOKEN") if not os.environ.get(name)]
    if missing:
        print(f"::error::Jira 설정이 없습니다: {', '.join(missing)}")
        return 1
    try:
        print(sync(int(os.environ["ISSUE_NUMBER"]), os.environ["GITHUB_EVENT_NAME"]))
    except urllib.error.HTTPError as error:
        detail = error.read().decode(errors="replace")[:500].replace("\n", " ")
        print(f"::error::Jira 요청이 실패했습니다 (HTTP {error.code}): {detail}")
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
