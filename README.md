# Cooking Recipe

## 핵심 요약

| 구분 | 내용 |
| --- | --- |
| 프로젝트 목적 | 직접 만든 요리 레시피를 기록·관리하고 누구나 조회·검색할 수 있는 웹서비스 |
| 1차 개발 | 비회원 조회·검색, 관리자 2명의 레시피 등록·수정·삭제 |
| 핵심 설계 | 재료 기본 정보와 레시피별 재료 정보 분리, 재료를 선택하면 관련 레시피 조회 |
| 이후 확장 | 카테고리 필터, 이미지 관리, 유튜브 기반 AI 초안 생성, 일반 회원 작성 기능 |
| 현재 상태 | 개발 환경 구축 및 기존 PC 실행 검증 완료, 요구사항 및 1차 ERD 검토 중 (레시피 기능 미구현) |

### 빠른 안내

- 처음 설치하는 PC: [최초 개발 환경 구축](#0-최초-개발-환경-구축)
- 설치가 완료된 PC: [개발 시작](#1-개발-시작) · [개발 종료](#2-개발-종료)
- 기능 및 운영 범위: [요구사항 정의서](./docs/requirements.md)
- 데이터베이스 구조 및 설계 근거: [1차 ERD 설계서](./docs/erd.md)

## 프로젝트 소개

두 명의 관리자가 직접 만든 레시피를 등록·수정·삭제하는 방식으로 운영한다.
일반 방문자는 회원가입이나 로그인 없이 공개 레시피를 조회하고 검색할 수 있다.
향후 유튜브 링크를 바탕으로 AI 레시피 초안을 생성하고 관리자가 검토한 뒤 저장하는 기능으로 확장한다.

## 주요 기능 (개발 예정)

- 레시피 목록 및 상세 조회
- 요리명 및 기본 재료 기반 검색, 재료 선택 시 관련 레시피 조회
- 관리자 로그인 및 접근 권한 관리
- 레시피 등록·수정·삭제
- 카테고리별 조회 및 이미지 관리
- 유튜브 기반 AI 레시피 초안 생성

## 기술 스택

| 구분 | 기술 |
| --- | --- |
| Frontend | React, TypeScript, Vite, Tailwind CSS |
| Backend | Java 21, Spring Boot, Spring Data JPA |
| Database | PostgreSQL 17 |
| Build | npm, Gradle |
| Environment | Docker, WSL 2, PowerShell |
| Version Control | Git, GitHub |

## 개발 문서

| 문서 | 내용 |
| --- | --- |
| [요구사항 정의서](./docs/requirements.md) | 서비스 목표, 사용자 권한, 기능 우선순위 및 완료 기준 |
| [1차 ERD 설계서](./docs/erd.md) | 테이블 관계, 컬럼, 재료 구조, 제약조건 및 검토 항목 |

## 개발 현황

- [x] 초기 개발 환경 구축
- [x] 개발 환경 구축 자동화 및 실행 검증
- [ ] 요구사항 확정
- [x] 1차 ERD 초안 작성
- [ ] ERD 공동 검토 및 데이터베이스 설계 확정
- [ ] 백엔드 API 개발
- [ ] 프론트엔드 구현
- [ ] API 연동 및 통합 테스트
- [ ] 배포

Windows PowerShell 기준입니다. 처음 개발하는 PC는 0번에서 환경을 구축하고, 이미 준비된 PC는 1번부터 진행하세요.

## 0. 최초 개발 환경 구축

### 설치 및 초기 설정

[setup.ps1](./setup.ps1)을 사용하면 Windows에서 개발 도구 설치부터 프로젝트 초기 설정까지 한 번에 진행할 수 있습니다.

- **개발 환경** · WinGet 등록/복구, Git, Node.js 26, npm, Java JDK 21, WSL 2, Docker Desktop, VS Code
- **계정 이전 대응** · 기본 설치 위치에서 아직 PATH에 없는 실행 파일을 찾아 현재 사용자 환경변수를 복구합니다.
- **프로젝트 설정** · GitHub Clone(저장소가 없는 경우), 프론트엔드 패키지 설치 및 빌드, Gradle Wrapper 실행 및 백엔드 컴파일
- **데이터베이스 설정** · 누락된 `.env` 생성, PostgreSQL 17 실행, SQL 연결 테스트
- **안전한 재실행** · 이미 설치된 도구는 확인하고 건너뛰며 기존 `.env`와 DB 볼륨은 보존합니다. 실패한 단계에서 중단되며 npm 패키지는 `npm ci`로 다시 설치합니다.

인터넷에 연결된 Windows 11 PC를 기준으로 하며, WSL 2를 지원하는 하드웨어 가상화가 필요합니다. 시스템 드라이브에는 40GB 이상의 여유 공간을 권장합니다. WinGet(App Installer)이 누락되었을 때는 자동 등록 및 복구를 시도하며, 실패하면 Microsoft Store에서 App Installer를 설치하거나 업데이트한 뒤 다시 실행합니다.

저장소를 Clone한 상태라면 프로젝트 최상위 폴더에서 실행합니다.

```powershell
Set-Location "$HOME\Cooking_Recipe"
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\setup.ps1
```

Git이 없는 새 PC에서는 GitHub에서 [setup.ps1](./setup.ps1)을 다운로드한 후 파일 내용을 검토하고 Windows PowerShell에서 실행합니다. 아래 예시는 다운로드 폴더에 저장한 경우입니다. 기존 프로젝트가 없으면 기본 경로인 `$HOME\Cooking_Recipe`에 Clone합니다. 별도의 Ubuntu 배포판을 설치할 필요는 없습니다. 관리자 권한 요청과 Docker Desktop 첫 실행 화면은 직접 확인하고, 재부팅이 필요한 경우 재시작 후 같은 명령으로 이어서 진행합니다.

```powershell
Unblock-File "$HOME\Downloads\setup.ps1"
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "$HOME\Downloads\setup.ps1"
```

> **초기 설치** · WSL 설치, Docker Desktop 초기 설정, 관리자 권한 승인 또는 재부팅이 필요할 수 있습니다. 완료한 후 스크립트를 다시 실행하세요. 기존 Node.js가 버전 관리 도구로 설치되어 있거나 다른 상위 버전을 사용하는 경우 Node.js 26 환경을 선택한 뒤 다시 실행하세요. 기존 `.env` 파일이나 DB 볼륨을 자동으로 삭제하지 않습니다. 대상 DB 볼륨이나 컨테이너는 존재하는데 `.env`가 없으면 새 비밀번호를 만들지 않고 중단하므로, 이전 계정의 `.env`를 복구한 후 다시 실행합니다.

> **Java 환경변수** · 설치 모드(`All`, `Tools`, `Project`)에서는 새 터미널에서도 Gradle을 실행할 수 있도록 누락되거나 잘못된 `JAVA_HOME` 및 사용자 `PATH` 설정을 보완합니다. 다른 정상적인 JDK 설정은 덮어쓰지 않고 안내합니다. `Check` 모드는 영구 환경변수를 변경하지 않습니다. 설정을 수정한 후에는 PowerShell을 다시 열고 VS Code도 완전히 종료한 뒤 재실행하세요.

### 실행 모드

| 명령어 | 용도 |
| --- | --- |
| `.\setup.ps1` | 개발 도구 설치, 프로젝트 초기 설정, DB 실행 |
| `.\setup.ps1 -Mode Check` | 개발 도구 및 버전 확인 (설치하지 않음) |
| `.\setup.ps1 -Mode Tools` | 개발 도구 설치 및 검증 |
| `.\setup.ps1 -Mode Project` | 이미 설치된 도구로 프로젝트 초기 설정 및 DB 검증 |

스크립트 실행이 완료되면 로그 경로가 출력됩니다. 설치나 구성이 실패하면 해당 단계의 오류를 확인하고 다시 실행합니다. `.env`는 Git에서 제외되며 초기 비밀번호는 자동 생성합니다. 비밀번호를 공유하거나 커밋하지 마세요. Spring Boot와 Vite 개발 서버는 자동 실행하지 않으므로 설치 완료 후 1번의 개발 시작 절차를 따릅니다.

프로젝트 위치가 다르다면 `-ProjectPath "C:\dev\Cooking_Recipe"`를 지정하세요. 아래 개발 시작/종료 명령의 폴더 경로도 동일하게 변경합니다.

## 1. 개발 시작

Docker Desktop이 실행되면 터미널 탭 두 개를 열어 아래 순서로 시작하세요. 각 명령 블록은 어느 폴더에서든 실행할 수 있습니다.

### 탭 1 · PostgreSQL → Spring Boot

```powershell
Set-Location "$HOME\Cooking_Recipe"
docker compose up -d --wait
if ($LASTEXITCODE -eq 0) {
    Set-Location .\backend
    .\gradlew.bat bootRun
}
```

DB가 준비되면 백엔드가 실행됩니다. 로그에 `Started BackendApplication`이 나타나면 이 탭을 켜 둡니다.

### 탭 2 · React + Vite

```powershell
Set-Location "$HOME\Cooking_Recipe\frontend"
npm.cmd run dev
```

브라우저에서 [레시피 사이트 열기](http://localhost:5173)로 접속합니다. 두 탭 모두 서버가 실행되는 동안 명령 입력창이 돌아오지 않는 것이 정상입니다.

## 2. 개발 종료

1. 탭 2에서 **Ctrl + C**를 눌러 Vite를 종료합니다.
2. 탭 1에서 **Ctrl + C**를 눌러 Spring Boot를 종료합니다.
3. 탭 1에 명령을 입력할 수 있게 되면 아래 명령으로 DB를 중지합니다.

```powershell
Set-Location "$HOME\Cooking_Recipe"
docker compose stop
```

> **데이터 보존** · 다음에도 같은 레시피를 사용하려면 `stop`으로 충분합니다. `docker compose down -v`는 DB 데이터가 들어 있는 볼륨까지 삭제하므로 일상적인 종료에 사용하지 마세요.

## 3. 연결 확인

서버 두 개를 실행 중이라면 새 탭에서 확인합니다.

| 대상 | 주소 | 정상 상태 |
| --- | --- | --- |
| 프론트엔드 | [localhost:5173](http://localhost:5173) | 화면이 열림 |
| 백엔드 | [상태 확인](http://localhost:8080/actuator/health) | `UP` |
| PostgreSQL | `127.0.0.1:5432` | `healthy` |

```powershell
Set-Location "$HOME\Cooking_Recipe"
docker compose ps
docker compose exec postgres sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c "SELECT 1;"'
Invoke-RestMethod http://localhost:8080/actuator/health
```

SQL 결과가 `1`이면 DB가 쿼리에 응답한 것입니다. 프론트엔드의 `/api` 요청은 Vite가 백엔드 8080 포트로 전달합니다.

## 4. 변경 사항 확인

### Git 작업 상태와 수정 내용

```powershell
Set-Location "$HOME\Cooking_Recipe"
git status -sb
git diff
git diff --staged
```

첫 줄에서 현재 브랜치를 확인합니다. `git diff`는 아직 스테이징하지 않은 수정 내용을, `git diff --staged`는 다음 커밋에 들어갈 내용을 보여줍니다.

### 프론트엔드 검사와 빌드

```powershell
Set-Location "$HOME\Cooking_Recipe\frontend"
npm.cmd run lint
npm.cmd run build
```

### 백엔드 테스트

DB를 켜 둔 상태에서 실행합니다.

```powershell
Set-Location "$HOME\Cooking_Recipe\backend"
.\gradlew.bat test
```

## 5. 실행이 안 될 때

### Docker 연결 오류 또는 DB 시작 실패

새로운 Windows 계정에서는 Docker Desktop의 최초 실행 전 `docker compose`가 인식되지 않을 수 있습니다. `setup.ps1`은 Desktop을 먼저 실행한 다음 Compose를 확인하며, 필요한 경우 기존에 설치된 Compose 플러그인 경로를 사용자 Docker CLI 설정에 추가합니다. 기존 설정과 DB 볼륨은 유지합니다. 플러그인 파일을 찾지 못하는 경우 Docker Desktop의 설치 상태를 확인합니다.

Docker Desktop 실행 파일은 존재하지만 Windows 설치 등록 정보(HKLM/HKCU)가 누락된 경우, 시작이 불가능할 수 있습니다. 자동화 스크립트는 이를 감지하면 중단합니다. 중요한 기존 Docker 데이터와 `.env`를 백업한 후 복구를 승인하려면 다음처럼 실행합니다. 설치 관리자를 다시 실행하되 자동 제거·초기화는 하지 않습니다.

```powershell
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File .\setup.ps1 -RepairDockerDesktop
```

설치 관리자가 제거 또는 데이터 초기화를 요청하면 진행하지 말고 백업 상태를 확인합니다.

Docker Desktop이 실행 중인지 확인하고 최근 로그를 읽습니다.

```powershell
Set-Location "$HOME\Cooking_Recipe"
docker info
docker compose ps -a
docker compose logs --tail 50 postgres
```

### 포트가 이미 사용 중일 때

```powershell
Get-NetTCPConnection -State Listen -LocalPort 5173,8080,5432 -ErrorAction SilentlyContinue |
    Select-Object LocalPort, OwningProcess, @{Name='Process'; Expression={(Get-Process -Id $_.OwningProcess).ProcessName}}
```

이전에 열어 둔 개발 서버가 실행 중이라면 해당 탭에서 **Ctrl + C**로 종료한 뒤 다시 시작합니다. 5432는 PostgreSQL이 실행 중이면 사용 중으로 표시됩니다.

### Vite를 찾지 못하거나 프론트엔드 패키지가 누락됐을 때

```powershell
Set-Location "$HOME\Cooking_Recipe\frontend"
npm.cmd ci
npm.cmd run dev
```

### 백엔드가 환경변수를 읽지 못할 때

```powershell
Set-Location "$HOME\Cooking_Recipe\backend"
Test-Path ..\.env
java -version
.\gradlew.bat --version
```

첫 결과가 `True`인지 확인합니다. Spring Boot가 `../.env`를 읽도록 설정되어 있으므로 IntelliJ에서도 실행 작업 폴더를 `Cooking_Recipe\backend`로 지정합니다.


### 환경 구축 검증

Windows 11 환경에서 개발 환경 구축 및 프로젝트 실행을 검증했습니다.

- 개발 도구 설치 및 버전 확인
- 프론트엔드 의존성 설치 및 빌드
- 백엔드 Gradle 초기화 및 컴파일
- 환경변수 생성 및 기존 설정 보존
- PostgreSQL 컨테이너 실행 및 SQL 테스트
- 신규 터미널에서 Java 환경변수 유지 확인
- Spring Boot 및 React 개발 서버 실행 확인

신규 PC 또는 신규 사용자 검증 시 아래 순서로 확인합니다.

1. 대상 Windows 사용자로 로그인한 후 다운로드한 스크립트를 기본 모드로 실행합니다.
2. 관리자 권한 승인, Docker Desktop 약관 동의 또는 재부팅이 요청되면 완료한 뒤 같은 파일을 다시 실행합니다.
3. 설치 완료 후 새 PowerShell에서 `git --version`, `node --version`, `java -version`, `docker compose version`을 확인합니다.
4. 프로젝트 폴더의 `setup.ps1 -Mode Check`를 실행하고 DB 상태, SQL 응답 및 프론트엔드·백엔드 실행을 확인합니다.
5. 기존 PC에서 반복 실행하여 기존 `.env`와 DB 볼륨이 보존되는지 확인합니다.

기존 개발 환경에서 초기 자동화 스크립트의 재실행을 검증했습니다. 신규 계정의 PATH 복구 및 WinGet 자동 등록·복구 로직을 추가했으며, 개발 도구가 설치되지 않은 Windows 11 PC에서의 전체 자동 설치 검증은 별도로 진행해야 합니다.
