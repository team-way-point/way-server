# WAY 서버 기여 가이드

## 브랜치와 PR

`develop`은 작업을 모으는 기본 브랜치이고, `main`은 배포 기준 브랜치다. 두 브랜치 모두 PR로만 변경한다.

1. 최신 `develop`에서 작업 브랜치를 만든다. PR 하나에 한 가지 변경 목적을 담는다.
2. 작업 브랜치를 푸시하고 `develop`을 대상으로 PR을 연다. 제목은 `[Feat] 픽업 조회 API 추가`처럼 `[Feat]`, `[Fix]`, `[Chore]`, `[Docs]`, `[Refactor]` 중 하나로 시작한다. 이모지는 생략한다.
3. PR에 변경 이유, 연동 영향, 검증 방법과 결과를 적는다. 작업을 완료하는 이슈는 `Closes #12`, 참고할 이슈는 `Refs #13`처럼 연결한다.
4. 서버 담당자가 검증 결과를 확인한 뒤 squash merge 한다. 필수 검사가 설정되어 있으면 통과를 확인한다. PR 제목을 squash 커밋 제목으로 사용한다.

### 릴리스

1. `develop`에서 `main`으로 PR을 연다. 제목은 `[Chore] develop 변경 사항 릴리스`처럼 쓴다. 작업 브랜치에서 `main`으로는 PR을 열지 않는다.
2. 필수 검사를 확인한 뒤 **merge commit**(Create a merge commit)으로 병합한다. squash하면 `develop`의 커밋이 `main`의 이력에 남지 않아 다음 릴리스 PR에 다시 나타난다.
3. 배포와 배포 완료 알림은 `main`에 반영된 변경만 대상으로 한다. 다만 [cd.yml](.github/workflows/cd.yml)의 워크플로 정의는 기본 브랜치인 `develop`의 것이 실행된다. cd.yml 수정은 `develop`에 병합하는 순간 다음 배포부터 적용되고, cd.yml이 호출하는 스크립트는 `main`의 것을 쓴다.

REST API, WebSocket 메시지, 접근 권한 또는 픽업 상태 전이가 바뀌면 관련 팀 명세를 확인한다. 차량 앱이나 동승자 웹에서 대응할 내용이 있다면 해당 담당자와 변경 내용을 맞추고 PR에 기록한다. 명세는 [WAY 서버 맥락](docs/project-context.md)에서 찾을 수 있다.

## 커밋

- 커밋 메시지는 prefix: 내용 형식으로 쓴다. prefix는 feat, fix, chore, docs, refactor, test 중 하나다.
- 커밋 메시지는 그 커밋의 변경만 설명한다. PR 전체나 앞선 커밋의 내용을 다시 요약하지 않는다.
- 기본은 제목 한 줄이다. 이유를 남겨야 하면 본문에 문장으로 쓴다.
- 본문에 변경 목록(-, *)을 나열하지 않는다. 나열할 변경이 여러 개면 커밋을 나눈다.
- squash 커밋의 목록은 병합할 때 PR 내부 커밋들로 만든다.

## 패키지 구조

```text
com.hyundai.way
├── WayApplication
├── domain
│   ├── pickup
│   │   ├── controller
│   │   ├── service
│   │   ├── repository
│   │   ├── entity
│   │   └── dto
│   │       ├── request
│   │       └── response
│   └── vehicle
└── global
    ├── config
    ├── exception
    └── entity
```

패키지는 해당 역할을 맡는 코드가 생길 때 만든다. 업무 엔티티, 규칙, 오류 정의는 다른 도메인에서도 사용하더라도 소유 도메인에 둔다. 여러 도메인이 함께 쓰는 코드는 역할에 맞는 패키지에 둔다. 공통 설정은 `global.config`, 공통 오류 정의와 예외 처리는 `global.exception`, 생성·수정 시각을 공유하는 `BaseTimeEntity`는 `global.entity`에 둔다.

## Java와 Spring

| 항목 | 기준 |
| --- | --- |
| 클래스 | `PascalCase`. 예를 들어 `PickupController`, `PickupService`, `PickupRepository`를 사용한다. |
| 메서드·변수 | `camelCase`. 예를 들어 `createPickup`, `pickupId`를 사용한다. Spring Data Repository의 메서드는 프레임워크 명명 규칙을 따른다. |
| 상수 | `UPPER_SNAKE_CASE`를 사용한다. |
| 요청·응답 DTO | `dto.request`와 `dto.response`에 각각 `CreatePickupRequest`, `PickupResponse`처럼 용도가 드러나는 이름으로 `record`를 선언한다. API에는 DTO를 사용한다. |
| Controller | 요청 바인딩, 입력 검증, 서비스 호출, HTTP 응답 구성을 담당한다. |
| Service | 구체 클래스로 시작하고 별도 계약이나 구현 교체가 필요할 때 인터페이스를 분리한다. |
| 의존성 주입 | `private final` 필드에 생성자로 주입한다. 단순 생성자는 `@RequiredArgsConstructor`를 사용하고, 로깅이 필요하면 `@Slf4j`를 사용한다. |

엔티티는 단수 명사로 이름을 짓고 일반 클래스에 `@Entity`를 선언한다. 필요한 접근자에 `@Getter`를 사용하고, 기본 생성자는 `@NoArgsConstructor(access = AccessLevel.PROTECTED)`로 둔다. DTO와 엔티티에는 `@Data`를 사용하지 않는다. 엔티티 상태는 `startWaiting()`처럼 변경 의도가 드러나는 메서드로 바꾼다. Builder는 생성 인자가 많아 의미를 읽기 어려울 때 사용하고, `equals`와 `hashCode`는 엔티티의 식별 기준과 사용처에 맞춰 설계한다.

## REST API와 오류

- REST 경로는 `/api/v1`으로 시작한다. 컬렉션 경로에는 `/pickups`처럼 소문자 복수 명사를 쓰고, JSON 필드에는 `pickupId`처럼 `camelCase`를 쓴다.
- 일반 성공은 `200 OK`, 리소스 생성은 `201 Created`, 본문 없이 성공을 알릴 때는 `204 No Content`를 사용한다. 생성 응답에는 리소스 식별자를 포함한다.
- 본문이 있는 성공 응답은 API별 응답 DTO를 JSON 본문으로 직접 반환한다.
- 값이 없는 응답 필드는 `null`, 빈 목록은 `[]`로 표현한다. 날짜는 `2026-11-17`과 같은 ISO 날짜 형식으로, 실제 발생 시각은 UTC 기준 ISO 8601 문자열로 전달한다.
- 입력 검증 실패는 `400 Bad Request`로 응답한다. 예상하지 못한 오류는 `500 Internal Server Error`와 일반 안내 문구를 반환하고, 내부 예외 정보는 서버 로그에 기록한다.
- 실패 응답은 오류에 맞는 HTTP 상태를 반환하고, JSON 최상위에 오류 코드인 `code`와 안내 문구인 `message`를 담는다. 클라이언트는 `code`로 오류별 동작을 결정하고 `message`는 표시에 사용한다.
- 필드 검증 실패일 때만 최상위에 `errors` 배열을 포함한다. 각 항목에 잘못된 필드 경로인 `field`와 필드별 안내 문구인 `message`를 담는다.
- API별 요청·응답 예시는 [팀 API 명세](docs/project-context.md)를 확인한다.

## DB 마이그레이션

스키마 변경은 `src/main/resources/db/migration`의 Flyway SQL 파일로 관리한다. 엔티티를 바꿔 테이블 구조가 달라지면 같은 PR에 새 마이그레이션 파일을 추가한다.

- 파일 이름은 `V{번호}__{동사}_{대상}.sql`로 짓는다. 예를 들어 `V2__add_pickup_memo.sql`을 사용한다. 최초 스키마인 `V1__init.sql`은 예외다.
- 번호는 앞 번호에 1을 더한 정수를 쓰고 `0`으로 자릿수를 맞추지 않는다. 번호 뒤에는 언더스코어를 두 개 쓴다.
- 설명은 소문자 `snake_case`로 쓴다. 동사는 `create`, `add`, `alter`, `drop`처럼 변경 내용이 드러나는 것을 고른다.
- 파일 하나에는 변경 목적 하나만 담는다. MySQL의 DDL은 롤백되지 않아, 파일 중간에서 실패하면 앞 문장까지 적용된 상태로 남는다.
- `develop`에 병합했거나 배포 DB에 적용한 파일은 수정, 이름 변경, 삭제를 하지 않는다. 고칠 내용은 새 번호의 파일로 추가한다.
- PR을 병합하기 전에 최신 `develop`의 마지막 번호를 확인한다. 번호가 겹치면 나중에 병합하는 쪽이 번호를 올린다. 파일 이름이 다르면 번호가 같아도 Git 충돌이 나지 않는다.

## 컨테이너 이미지 태그

ECR 이미지 태그는 그 이미지를 빌드한 커밋 해시로 시작한다. 태그만 보고 어떤 코드인지 확인하기 위해서다.

- 수동으로 push할 때는 `git rev-parse --short HEAD`로 얻은 짧은 해시를 쓴다.
- CD는 [cd.yml](.github/workflows/cd.yml)에서 `{전체 해시}-{실행 ID}-{시도 번호}` 형식의 태그를 붙인다.
- 커밋하지 않은 변경이 있으면 빌드하지 않는다. 태그가 가리키는 코드와 이미지에 담긴 코드가 달라진다.
- ECR은 태그 덮어쓰기를 막는다([infra/dev/main.tf](infra/dev/main.tf)의 `IMMUTABLE`). 같은 태그를 다시 push하면 거절된다.

## 변경 검증

[README의 실행 및 테스트 절차](README.md#기술-스택과-실행)를 따라 변경 범위를 검증한다. PR에는 실행한 명령이나 재현 절차와 관찰한 결과를 적고, 차량 앱·동승자 웹에서 확인한 내용이 있으면 함께 기록한다.
