# Cooking_Recipe 1차 ERD 설계서

- 작성일: 2026-12-20
- 문서 상태: 1차 설계 초안 (공동 검토 후 확정)
- 대상 DB: PostgreSQL 17
- 관련 문서: [요구사항 정의서](./requirements.md) · [README](../README.md)

## 핵심 요약

| 구분 | 설계 내용 |
| --- | --- |
| 목적 | 레시피 조회·검색 및 관리자 등록·수정·삭제에 필요한 데이터 구조 설계 |
| 테이블 수 | 6개: 사용자, 카테고리, 레시피, 재료, 레시피별 재료, 조리 단계 |
| 사용자 | 관리자 2명으로 시작, 일반 회원 확장 고려. 비회원은 계정 없이 조회 |
| 재료 | 기본 재료와 레시피별 세부 종류·분량·추가 설명을 분리 |
| 재료 검색 | 기본 재료 ID로 관련 레시피를 조회하며 세부 종류가 달라도 연결 가능 |
| 조리 단계 | 레시피마다 원하는 수만큼 등록, 순서와 선택적 그룹을 관리 |
| 카테고리 | 레시피마다 최대 하나의 대표 카테고리 연결(초안) |
| 확장 | 일반 회원 작성, 복수 카테고리, 유튜브 AI 초안 생성 등은 후속 개발 |

**핵심 설계:** 같은 재료인 두부를 레시피마다 새로 등록하지 않는다. 기본 재료 ID를 연결하고, 레시피에 따라 달라지는 부침용·찌개용·수량·손질 설명만 별도로 저장한다.

## 1. 설계 범위 및 원칙

- 레시피, 재료, 조리 단계, 작성자 및 카테고리를 독립적으로 관리한다.
- 기본 재료명과 레시피에서 달라지는 재료 정보를 분리하여 중복을 줄이고 검색에 활용한다.
- 사용 목적에 따라 재료와 조리 단계를 그룹화할 수 있도록 하되, 일정한 그룹이나 단계 수를 강제하지 않는다.
- 관리자와 일반 회원을 별도 테이블로 구분하지 않고 사용자의 권한(role)으로 구분한다.
- 기능 요구사항에서 2차로 계획한 사진 및 카테고리 필터 관련 컬럼은 미리 고려하되, 기능 구현 완료를 의미하지 않는다.

## 2. 전체 ERD

```mermaid
erDiagram
    users ||--o{ recipes : "작성"
    categories |o--o{ recipes : "분류"
    recipes ||--|{ recipe_ingredients : "포함"
    ingredients ||--o{ recipe_ingredients : "사용"
    recipes ||--|{ recipe_steps : "구성"

    users {
        bigint id PK
        varchar email UK
        varchar password_hash
        varchar nickname
        varchar role
        timestamptz created_at
        timestamptz updated_at
    }

    categories {
        bigint id PK
        varchar name UK
    }

    recipes {
        bigint id PK
        bigint user_id FK
        bigint category_id FK
        varchar title
        text description
        text tips
        varchar thumbnail_url
        integer servings
        integer cooking_time
        text source_url
        timestamptz created_at
        timestamptz updated_at
    }

    ingredients {
        bigint id PK
        varchar name UK
    }

    recipe_ingredients {
        bigint id PK
        bigint recipe_id FK
        bigint ingredient_id FK
        varchar variant
        varchar amount_text
        text note
        varchar group_name
        integer sort_order
    }

    recipe_steps {
        bigint id PK
        bigint recipe_id FK
        integer step_number
        varchar section_name
        text instruction
        varchar image_url
    }
```

- PK(기본키): 테이블 내 각 행을 식별하는 번호
- FK(외래키): 다른 테이블의 기본키를 참조하는 컬럼
- UK(유일키): 중복을 허용하지 않는 컬럼
- 1:N: 하나의 데이터가 여러 데이터와 연결되는 관계
- 완성된 레시피는 최소 한 개의 재료와 조리 단계가 있어야 한다. 이 조건은 레시피 저장 시 서비스에서 검증한다.

### 2.1 테이블 관계

| 관계 | 설명 |
| --- | --- |
| users → recipes | 사용자 1명이 여러 레시피를 작성할 수 있다. 레시피는 작성자 1명을 가진다. |
| categories → recipes | 카테고리 1개에 여러 레시피가 속할 수 있다. 초기에는 대표 카테고리를 최대 1개 연결한다. |
| recipes → recipe_ingredients | 레시피마다 여러 재료 사용 정보를 저장한다. |
| ingredients → recipe_ingredients | 기본 재료 하나가 여러 레시피 또는 그룹에 사용될 수 있다. |
| recipes → recipe_steps | 한 레시피에 여러 조리 단계가 순서대로 연결된다. |
| recipes ↔ ingredients | 다대다(N:M) 관계를 recipe_ingredients를 통해 표현한다. |

## 3. 테이블별 상세 설계

아래 자료형, 최대 길이, 필수 여부 및 제약조건은 1차 물리 설계를 위한 제안이다. PK는 DB에서 자동 생성하고, 시간 정보에는 시간대 처리가 가능한 TIMESTAMPTZ를 사용한다.

### 3.1 users (사용자)

| 컬럼 | 자료형 | 필수 | 제약조건 | 설명 |
| --- | --- | :---: | --- | --- |
| id | BIGINT | O | PK, 자동 생성 | 사용자 식별자 |
| email | VARCHAR(254) | O | UNIQUE | 로그인 이메일 |
| password_hash | VARCHAR(255) | O | NOT NULL | 해시 처리된 비밀번호 |
| nickname | VARCHAR(50) | O | NOT NULL | 표시 이름 |
| role | VARCHAR(20) | O | ADMIN 또는 MEMBER | 사용자 권한 |
| created_at | TIMESTAMPTZ | O | 등록 시 기록 | 가입 일시 |
| updated_at | TIMESTAMPTZ | O | 변경 시 갱신 | 수정 일시 |

- 초기에 ADMIN 권한의 두 계정만 등록한다. MEMBER 계정 등록·작성 기능은 향후 제공한다.
- 비회원은 users 테이블에 저장하지 않는다.
- 비밀번호 원문을 저장하지 않고 서버에서 인증 및 작성·수정·삭제 권한을 검증한다.
- 관리자끼리 서로의 레시피를 수정·삭제할 수 있는지 추가 협의한다.

### 3.2 categories (카테고리)

| 컬럼 | 자료형 | 필수 | 제약조건 | 설명 |
| --- | --- | :---: | --- | --- |
| id | BIGINT | O | PK, 자동 생성 | 카테고리 식별자 |
| name | VARCHAR(100) | O | UNIQUE | 분류 이름 |

예시: 국·찌개, 볶음, 구이, 면 요리, 디저트. 분류 기준과 복수 카테고리 필요 여부는 공동 검토 후 확정한다.

### 3.3 recipes (레시피)

| 컬럼 | 자료형 | 필수 | 제약조건 | 설명 |
| --- | --- | :---: | --- | --- |
| id | BIGINT | O | PK, 자동 생성 | 레시피 식별자 |
| user_id | BIGINT | O | FK → users.id | 작성자 |
| category_id | BIGINT | X | FK → categories.id | 대표 카테고리 |
| title | VARCHAR(200) | O | NOT NULL | 요리명 |
| description | TEXT | X | | 요리 소개 |
| tips | TEXT | X | | 요리 팁 |
| thumbnail_url | VARCHAR(2048) | X | | 대표 이미지 주소 |
| servings | INTEGER | X | 입력 시 1 이상 | 기준 인분 |
| cooking_time | INTEGER | X | 입력 시 0 이상 | 조리 시간(분) |
| source_url | TEXT | X | | 참고 레시피 또는 영상 주소 |
| created_at | TIMESTAMPTZ | O | 등록 시 기록 | 작성 일시 |
| updated_at | TIMESTAMPTZ | O | 변경 시 갱신 | 수정 일시 |

- 카테고리·인분·조리 시간은 초기 요구사항에서 권장 항목이므로 일단 선택으로 제안한다.
- 요리 소개와 요리 팁은 기존 요구사항에 맞춰 구분한다.
- 원본 출처를 확인할 수 있을 때만 source_url에 기록한다.
- 동일 요리명은 다른 조리법이 있을 수 있으므로 제목에 UNIQUE를 부여하지 않는 안을 제안한다.

### 3.4 ingredients (기본 재료)

| 컬럼 | 자료형 | 필수 | 제약조건 | 설명 |
| --- | --- | :---: | --- | --- |
| id | BIGINT | O | PK, 자동 생성 | 재료 식별자 |
| name | VARCHAR(100) | O | UNIQUE | 기본 재료명 |

| id | name |
| --- | --- |
| 1 | 두부 |
| 2 | 간장 |
| 3 | 대파 |
| 4 | 마늘 |

- 동일한 기본 재료는 같은 ID를 재사용한다.
- 기본 재료명은 입력 공백을 정리하고 기존 등록 여부를 확인한다. 동의어 및 표준명 병합 규칙은 추후 논의한다.
- 부침용, 찌개용 등 구체적인 종류와 수량은 이 테이블에 저장하지 않는다.

### 3.5 recipe_ingredients (레시피별 재료)

| 컬럼 | 자료형 | 필수 | 제약조건 | 설명 |
| --- | --- | :---: | --- | --- |
| id | BIGINT | O | PK, 자동 생성 | 재료 사용 정보 식별자 |
| recipe_id | BIGINT | O | FK → recipes.id | 사용되는 레시피 |
| ingredient_id | BIGINT | O | FK → ingredients.id | 기본 재료 |
| variant | VARCHAR(100) | X | | 세부 종류 |
| amount_text | VARCHAR(100) | O | NOT NULL | 수량 및 단위 |
| note | TEXT | X | | 손질 방법 및 추가 설명 |
| group_name | VARCHAR(100) | X | | 재료 그룹 |
| sort_order | INTEGER | O | 1 이상, 레시피 내 중복 금지 | 표시 순서 |

- variant(세부 종류): 부침용, 찌개용, 진간장 등.
- note(추가 설명): 물기 제거, 송송 썰기, 선택 사항 등.
- amount_text(분량): 수량과 단위를 문자열로 저장한다. 예: 1/2모, 150g, 적당량, 조금.
- group_name(그룹): 기본 재료, 양념장, 육수 등 해당 레시피에 필요한 이름을 사용한다. 생략 시 기본 재료 목록으로 표시한다.
- 동일한 재료가 밑간, 양념 등 서로 다른 목적으로 사용될 수 있어 recipe_id와 ingredient_id 조합의 중복을 허용한다.
- 재료 그룹별로 연속된 sort_order를 배정하여 입력 순서대로 표시한다.

#### 저장 예시

| id | recipe_id | ingredient_id | variant | amount_text | note | group_name | sort_order |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 10 | 1 | 부침용 | 1모 | 물기 제거 | 기본 재료 | 1 |
| 2 | 11 | 1 | 찌개용 | 1/2모 | 깍둑썰기 | 기본 재료 | 1 |
| 3 | 10 | 3 | NULL | 1대 | 송송 썰기 | 기본 재료 | 2 |
| 4 | 10 | 2 | 진간장 | 2큰술 | NULL | 양념장 | 3 |
| 5 | 10 | 4 | NULL | 1큰술 | 다진 것 | 양념장 | 4 |

레시피 10과 11은 서로 다른 요리지만, 둘 다 ingredient_id가 1인 두부를 사용한다.

### 3.6 recipe_steps (조리 단계)

| 컬럼 | 자료형 | 필수 | 제약조건 | 설명 |
| --- | --- | :---: | --- | --- |
| id | BIGINT | O | PK, 자동 생성 | 조리 단계 식별자 |
| recipe_id | BIGINT | O | FK → recipes.id | 해당 레시피 |
| step_number | INTEGER | O | 1 이상, 레시피 내 중복 금지 | 조리 순서 |
| section_name | VARCHAR(100) | X | | 조리 단계 그룹 |
| instruction | TEXT | O | NOT NULL | 조리 방법 |
| image_url | VARCHAR(2048) | X | | 조리 과정 이미지 주소 |

| step_number | section_name | instruction |
| --- | --- | --- |
| 1 | 재료 손질 | 두부를 먹기 좋은 크기로 자른다. |
| 2 | 재료 손질 | 대파를 송송 썬다. |
| 3 | 양념 준비 | 간장과 다진 마늘을 섞는다. |
| 4 | 조리 | 두부의 앞뒤를 굽는다. |
| 5 | 조리 | 양념을 넣고 졸인다. |

- step_number는 레시피 전체에서 순서를 지정한다. 그룹마다 순서를 다시 시작하지 않는다.
- section_name은 선택 항목으로, 그룹 내 단계는 연속되게 배치한다. 그룹 없이 단계만 입력해도 된다.
- 조리 단계 수를 고정하지 않는다.

## 4. 재료별 레시피 조회 방식

1. 방문자가 레시피 상세 화면에서 '두부'를 선택한다.
2. 해당 기본 재료 ID(예: 1)를 백엔드에 전달한다.
3. recipe_ingredients에서 그 ID를 사용하는 레시피를 찾는다.
4. recipes에서 실제 목록 정보를 조회한다.

```sql
-- 예시: 기본 재료 ID 1을 사용하는 레시피 조회
-- EXISTS를 사용해 한 레시피에 같은 재료가 여러 번 등장해도
-- 레시피가 목록에 중복 표시되지 않도록 한다.
SELECT r.id, r.title, r.thumbnail_url
FROM recipes AS r
WHERE EXISTS (
    SELECT 1
    FROM recipe_ingredients AS ri
    WHERE ri.recipe_id = r.id
      AND ri.ingredient_id = 1
)
ORDER BY r.created_at DESC, r.id DESC;
```

위 쿼리는 설계를 설명하기 위한 예시이며 아직 실행 가능한 DB가 구성된 것은 아니다. 실제 API에서는 요청 값을 바인딩하고 공개 범위가 추가되면 공개 조건도 적용한다.

## 5. 제약조건 및 데이터 관리 원칙 (제안)

| 항목 | 적용 방법 |
| --- | --- |
| 식별자 | 모든 테이블의 id에 PK 및 자동 생성 적용 |
| 유일성 | users.email, ingredients.name, categories.name에 UNIQUE 적용 |
| 순서 | UNIQUE(recipe_id, sort_order), UNIQUE(recipe_id, step_number) |
| 입력 검증 | 필수 문자열은 공백만 입력 불가, 숫자 필드는 위 범위 검증 |
| 레시피 저장 | 기본 정보·재료·조리 단계가 모두 유효한 경우 하나의 트랜잭션으로 저장 |
| 레시피 삭제 | 삭제 정책 확정 후 적용. 물리 삭제 시 연결된 재료 사용 정보와 단계만 함께 제거하고 기본 재료는 유지하는 안을 제안 |
| 기본 정보 삭제 | 참조 중인 사용자, 재료, 카테고리는 임의로 삭제하지 않도록 제한 |
| 수정 일시 | 생성 시 기록, 수정 시 서버에서 갱신 |
| 조회 인덱스 | recipe_ingredients(ingredient_id, recipe_id), recipes(user_id), recipes(category_id) 등을 초기 후보로 검토 |

## 6. 1차 설계와 향후 확장

| 1차 설계 | 향후 검토 |
| --- | --- |
| 관리자와 회원을 users.role로 구분 | 일반 회원 가입·작성·작성자별 수정 권한 |
| 단일 대표 카테고리 | 복수 선택 시 recipe_categories 연결 테이블 |
| 표준 기본 재료 + 선택적 세부 종류 | 재료 별칭, 종류별 조건 검색, 대체 재료 |
| 문자열 분량 | 수량·단위 분리, 인분 조정, 장보기 목록 |
| 문자열 그룹 | 그룹을 별도 엔티티로 관리할 필요가 있는 경우 확장 |
| 레시피 및 조리 단계 이미지 주소 | 실제 파일 저장·관리 방식 |
| 출처 URL | 유튜브 AI 초안 생성, 검토 및 저장 이력 |

초기에는 확장 가능성만 고려하고 미확정 기능의 테이블은 미리 생성하지 않는다.

## 7. 공동 검토 및 구현 준비

- [x] 6개 테이블의 역할 및 관계 초안 작성
- [x] 기본 재료와 레시피별 정보 분리, 선택적 그룹 구조 반영
- [ ] 카테고리 분류 기준과 필수 여부 결정
- [ ] 수량 문자열 방식, 세부 종류 입력 방식과 기본 재료 표준화 기준 검토
- [ ] 관리자 간 수정·삭제 권한과 레시피 삭제 방식 결정
- [ ] 컬럼 길이, 자료형, 제약조건 최종 확정
- [ ] ERD 공동 검토 및 승인
- [ ] 실제 DB 스키마 작성 및 데이터베이스 테스트
- [ ] Spring Boot Entity와 API 작성

이 문서는 설계 기준을 설명하는 초안이다. PostgreSQL 테이블 생성, 백엔드 코드 수정, 레시피 기능 구현은 아직 완료되지 않았다.
