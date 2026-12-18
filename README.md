Windows PowerShell 기준입니다. Docker Desktop이 실행되면 터미널 탭 두 개를 열어 아래 순서로 시작하세요. 각 명령 블록은 어느 폴더에서든 실행할 수 있습니다.

## 1. 개발 시작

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
npm.cmd install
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

