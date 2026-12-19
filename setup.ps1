#Requires -Version 5.1
<#
.SYNOPSIS
    Reproducible Windows setup for eu-ne/Cooking_Recipe.
.DESCRIPTION
    All (default): check/install tools, clone if necessary, install project
    dependencies, build, create .env if missing, and start PostgreSQL.
    Tools:       check/install development tools only.
    Project:     use already installed tools to prepare the project and DB.
    Check:       check tool versions and Docker engine without installing.
    Re-run after a reboot or a failed step. Existing source files, .env and
    Docker volumes are not overwritten or deleted. npm ci reinstalls node_modules.
    The script does not start Spring Boot or Vite, push Git commits, or reboot.
.EXAMPLE
    .\setup.ps1
.EXAMPLE
    .\setup.ps1 -Mode Check
.EXAMPLE
    .\setup.ps1 -Mode Project -ProjectPath "C:\dev\Cooking_Recipe"
#>
[CmdletBinding()]
param(
    [ValidateSet('All','Tools','Project','Check')]
    [string]$Mode = 'All',
    [string]$ProjectPath
)

$ErrorActionPreference = 'Stop'
$Repository = 'https://github.com/eu-ne/Cooking_Recipe.git'
$NodeMajor = 26
$NodeInstallVersion = '26.15.1'

if ($env:OS -ne 'Windows_NT') {
    throw 'This setup is for Windows 11 / Windows PowerShell.'
}
if (-not $ProjectPath) {
    if (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'frontend\package.json')) {
        $ProjectPath = $PSScriptRoot
    } elseif (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $PSScriptRoot) 'frontend\package.json')) {
        $ProjectPath = Split-Path -Parent $PSScriptRoot
    } else {
        $ProjectPath = Join-Path $HOME 'Cooking_Recipe'
    }
}
$ProjectPath = [System.IO.Path]::GetFullPath($ProjectPath)

function Write-Step([string]$Message) {
    Write-Host "`n=== $Message ===" -ForegroundColor Cyan
}
function Test-Tool([string]$Name) {
    return $null -ne (Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue)
}
function Refresh-Path {
    $machinePath = [Environment]::GetEnvironmentVariable('Path','Machine')
    $userPath = [Environment]::GetEnvironmentVariable('Path','User')
    $env:Path = ((@($machinePath,$userPath,$env:Path) -join ';') -split ';' |
        Where-Object { $_ } | Select-Object -Unique) -join ';'
}
function Get-NativeResult {
    param([string]$Exe, [string[]]$Arguments = @())
    if (-not (Test-Tool $Exe)) {
        return [pscustomobject]@{ ExitCode = -1; Output = "$Exe not found" }
    }
    # Java and WSL may write ordinary status messages to stderr.
    $ErrorActionPreference = 'Continue'
    $output = & $Exe @Arguments 2>&1 | Out-String
    $code = $LASTEXITCODE
    return [pscustomobject]@{ ExitCode = $code; Output = $output.Trim() }
}
function Invoke-Checked {
    param([string]$Exe, [string[]]$Arguments = @())
    if (-not (Test-Tool $Exe) -and -not (Test-Path -LiteralPath $Exe)) {
        throw "Command not found: $Exe"
    }
    $ErrorActionPreference = 'Continue'
    & $Exe @Arguments
    $code = $LASTEXITCODE
    if ($code -ne 0) {
        throw "$Exe failed with exit code $code. Fix this step, then re-run setup."
    }
}
function Install-WingetPackage {
    param([string]$Id, [string]$Version)
    if (-not (Test-Tool 'winget.exe')) {
        throw 'winget is not available. Install/update Microsoft App Installer and re-run.'
    }
    $installArgs = @('install','--id',$Id,'-e','--source','winget',
        '--accept-package-agreements','--accept-source-agreements')
    if ($Version) { $installArgs += @('--version',$Version) }
    Invoke-Checked 'winget.exe' $installArgs
    Refresh-Path
}
function Ensure-Command {
    param([string]$Name, [string]$PackageId, [bool]$Install)
    if (-not (Test-Tool $Name)) {
        if (-not $Install) { throw "$Name is missing. Run setup with -Mode Tools first." }
        Install-WingetPackage $PackageId
    }
    if (-not (Test-Tool $Name)) {
        throw "$Name is not on PATH yet. Open a new PowerShell window and re-run."
    }
    Write-Host "[OK] $Name"
}
function Ensure-Node([bool]$Install) {
    $result = Get-NativeResult 'node.exe' @('--version')
    $major = -1
    if ($result.ExitCode -eq 0 -and $result.Output -match '^v(\d+)\.') {
        $major = [int]$Matches[1]
    }
    if ($major -ne $NodeMajor) {
        if (-not $Install) {
            throw "Expected Node.js major $NodeMajor; found $($result.Output). Run -Mode Tools."
        }
        if ($major -gt $NodeMajor -or (Test-Tool 'nvm.exe') -or $null -ne (Get-Command nvm -ErrorAction SilentlyContinue)) {
            throw "Existing newer/managed Node.js detected. Select Node.js $NodeMajor with your version manager, then re-run."
        }
        # The tested version can replace the older MSI-managed Node.js 20.
        # Do not uninstall old versions automatically.
        Install-WingetPackage 'OpenJS.NodeJS.LTS' $NodeInstallVersion
    }
    $result = Get-NativeResult 'node.exe' @('--version')
    if ($result.ExitCode -ne 0 -or $result.Output -notmatch "^v$NodeMajor\.") {
        throw "Expected Node.js $NodeMajor, found $($result.Output). Open a new PowerShell window and re-run."
    }
    Write-Host "[OK] Node.js $($result.Output)"
    Invoke-Checked 'npm.cmd' @('--version')
}
function Find-Java21 {
    $candidates = @()
    if ($env:JAVA_HOME) { $candidates += $env:JAVA_HOME }
    $javac = Get-Command javac.exe -CommandType Application -ErrorAction SilentlyContinue
    if ($javac) {
        $candidates += (Split-Path -Parent (Split-Path -Parent $javac.Source))
    }
    $adoptium = Join-Path $env:ProgramFiles 'Eclipse Adoptium'
    if (Test-Path -LiteralPath $adoptium) {
        $candidates += @(Get-ChildItem -LiteralPath $adoptium -Directory -Filter 'jdk-21*' |
            Sort-Object LastWriteTime -Descending | Select-Object -ExpandProperty FullName)
    }
    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        $java = Join-Path $candidate 'bin\java.exe'
        $compiler = Join-Path $candidate 'bin\javac.exe'
        if ((Test-Path -LiteralPath $java) -and (Test-Path -LiteralPath $compiler)) {
            $j = Get-NativeResult $java @('-version')
            $c = Get-NativeResult $compiler @('-version')
            if ($j.ExitCode -eq 0 -and $j.Output -match 'version "21(?:[."]|$)' -and
                $c.ExitCode -eq 0 -and $c.Output -match '^javac 21(?:\.|\s|$)') {
                return $candidate
            }
        }
    }
    return $null
}
function Sync-JavaEnvironment {
    param([string]$Jdk, [bool]$Persist)

    $userHome = [Environment]::GetEnvironmentVariable('JAVA_HOME','User')
    $machineHome = [Environment]::GetEnvironmentVariable('JAVA_HOME','Machine')
    $storedHome = if ($userHome) { $userHome } else { $machineHome }
    $homeForPath = $Jdk
    $storedCompiler = $null
    if ($storedHome) {
        $storedHome = [Environment]::ExpandEnvironmentVariables($storedHome).Trim().Trim('"')
        $storedCompiler = Join-Path $storedHome 'bin\javac.exe' -ErrorAction SilentlyContinue
    }

    if ($storedCompiler -and (Test-Path -LiteralPath $storedCompiler -PathType Leaf -ErrorAction SilentlyContinue)) {
        $storedVersion = Get-NativeResult $storedCompiler @('-version')
        if ($storedVersion.ExitCode -eq 0 -and $storedVersion.Output -match '^javac 21(?:\.|\s|$)') {
            Write-Host '[OK] Persistent JAVA_HOME already points to JDK 21.'
            $homeForPath = $storedHome
        } else {
            Write-Warning 'Existing JAVA_HOME points to another JDK. It was preserved; select Java 21 in each development terminal.'
            Write-Host "For this terminal: set JAVA_HOME to $Jdk and add its bin directory to PATH."
            return
        }
    } elseif ($Persist) {
        [Environment]::SetEnvironmentVariable('JAVA_HOME',$Jdk,'User')
        Write-Host '[OK] Saved JAVA_HOME in user environment variables.'
    } else {
        Write-Warning 'JAVA_HOME is not saved correctly for future terminals. Run -Mode Tools or -Mode Project to repair it.'
    }

    # Preserve the existing PATH and only append the JDK bin directory if
    # neither the machine nor user PATH already contains a working Java.
    $bin = Join-Path $homeForPath 'bin'
    $machinePath = [Environment]::GetEnvironmentVariable('Path','Machine')
    $userPath = [Environment]::GetEnvironmentVariable('Path','User')
    foreach ($entry in ((@($machinePath,$userPath) -join ';') -split ';')) {
        if ([string]::IsNullOrWhiteSpace($entry)) { continue }
        $dir = [Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"'))
        $java = Join-Path $dir 'java.exe' -ErrorAction SilentlyContinue
        if ($java -and (Test-Path -LiteralPath $java -PathType Leaf -ErrorAction SilentlyContinue)) {
            $version = Get-NativeResult $java @('-version')
            if ($version.ExitCode -eq 0 -and $version.Output -match 'version "21(?:[."]|$)') {
                Write-Host '[OK] Persistent PATH already contains Java 21.'
            } else {
                Write-Warning 'Persistent PATH already contains another Java. It was preserved; Gradle will use JAVA_HOME if it points to Java 21.'
            }
            return
        }
    }

    if ($Persist) {
        $newPath = (@($userPath,$bin) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ';'
        [Environment]::SetEnvironmentVariable('Path',$newPath,'User')
        Write-Host '[OK] Added JDK bin to user PATH for future terminals.'
        Write-Host 'Restart PowerShell and fully restart VS Code after setup to load the saved environment.'
    } else {
        Write-Warning 'No Java executable on the saved PATH. Run -Mode Tools or -Mode Project to repair it.'
    }
}
function Ensure-Java([bool]$Install) {
    $jdk = Find-Java21
    if (-not $jdk) {
        if (-not $Install) { throw 'Java JDK 21 is missing. Run -Mode Tools.' }
        Install-WingetPackage 'EclipseAdoptium.Temurin.21.JDK'
        $jdk = Find-Java21
    }
    if (-not $jdk) { throw 'JDK 21 was not detected. Open a new PowerShell window and re-run.' }
    # Use Java 21 for this setup process; persist only missing or invalid
    # user environment settings outside Check mode.
    $env:JAVA_HOME = $jdk
    $env:Path = (Join-Path $jdk 'bin') + ';' + $env:Path
    $j = Get-NativeResult 'java.exe' @('-version')
    $c = Get-NativeResult 'javac.exe' @('-version')
    if ($j.ExitCode -ne 0 -or $c.ExitCode -ne 0 -or $c.Output -notmatch '^javac 21(?:\.|\s|$)') {
        throw 'Java 21 verification failed.'
    }
    Write-Host $j.Output
    Write-Host $c.Output
    Write-Host "[OK] JAVA_HOME=$env:JAVA_HOME"
    Sync-JavaEnvironment $jdk ($Mode -ne 'Check')
}
function Ensure-Wsl([bool]$Install) {
    $version = Get-NativeResult 'wsl.exe' @('--version')
    $status = Get-NativeResult 'wsl.exe' @('--status')
    if ($version.ExitCode -ne 0 -or $status.ExitCode -ne 0) {
        if (-not $Install) { throw 'WSL is not ready. Run -Mode Tools.' }
        $wslExe = Join-Path $env:SystemRoot 'System32\wsl.exe'
        if (-not (Test-Path -LiteralPath $wslExe)) {
            throw 'Windows WSL command is missing. Update Windows/App Installer first.'
        }
        Write-Host 'WSL setup needs administrator approval. A reboot may be required.'
        $process = Start-Process -FilePath $wslExe -ArgumentList @('--install','--no-distribution') -Verb RunAs -Wait -PassThru
        if ($process.ExitCode -notin @(0,3010,1641)) {
            throw "WSL setup failed with exit code $($process.ExitCode)."
        }
        throw 'WSL setup requested. Restart Windows if needed, then run this file again.'
    }
    # Capturing localized WSL output on Windows PowerShell 5.1 can corrupt
    # Korean text. Validate exit codes above; display an ASCII summary instead.
    if ($version.Output -match '\b\d+\.\d+\.\d+(?:\.\d+)?\b') {
        Write-Host "WSL version: $($Matches[0])"
    }
    if ($Install) {
        $defaultVersion = Get-NativeResult 'wsl.exe' @('--set-default-version','2')
        if ($defaultVersion.ExitCode -ne 0) {
            throw "Could not set WSL default version to 2 (exit code $($defaultVersion.ExitCode))."
        }
        Write-Host '[OK] WSL default version set to 2'
    }
    Write-Host '[OK] WSL available (version/status checks passed)'
}
function Ensure-Docker([bool]$Install, [bool]$StartEngine) {
    Ensure-Command 'docker.exe' 'Docker.DockerDesktop' $Install
    Invoke-Checked 'docker.exe' @('--version')
    Invoke-Checked 'docker.exe' @('compose','version')
    $engine = Get-NativeResult 'docker.exe' @('info','--format','{{.ServerVersion}}')
    if ($engine.ExitCode -ne 0 -and $StartEngine) {
        $desktop = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
        if (Test-Path -LiteralPath $desktop) {
            Write-Host 'Opening Docker Desktop. Complete any first-run prompts.'
            Start-Process -FilePath $desktop
        } else {
            Write-Host 'Open Docker Desktop manually.'
        }
        for ($i = 0; $i -lt 24; $i++) {
            Start-Sleep -Seconds 5
            $engine = Get-NativeResult 'docker.exe' @('info','--format','{{.ServerVersion}}')
            if ($engine.ExitCode -eq 0) { break }
        }
    }
    if ($engine.ExitCode -ne 0) {
        throw 'Docker engine is not ready. Finish Docker Desktop setup (or reboot), then re-run.'
    }
    Write-Host "[OK] Docker engine $($engine.Output)"
}
function Check-Space {
    $driveName = $env:SystemDrive.TrimEnd(':')
    $drive = Get-PSDrive -Name $driveName
    $free = [Math]::Round($drive.Free / 1GB,2)
    Write-Host "System drive free space: $free GB"
    if ($free -lt 40) {
        Write-Warning '40+ GB free is recommended for Docker, Gradle and npm caches.'
    }
    if ($free -lt 10 -and $Mode -ne 'Check') {
        throw 'Less than 10 GB is free on the system drive. Free space before continuing.'
    }
}
function Prepare-Project {
    if (-not (Test-Path -LiteralPath $ProjectPath)) {
        Write-Step 'Clone project'
        $parent = Split-Path -Parent $ProjectPath
        if (-not (Test-Path -LiteralPath $parent)) {
            New-Item -ItemType Directory -Path $parent -Force | Out-Null
        }
        Invoke-Checked 'git.exe' @('clone',$Repository,$ProjectPath)
    }
    foreach ($file in @('frontend\package.json','frontend\package-lock.json',
        'backend\gradlew.bat','backend\build.gradle','.env.example','compose.yaml')) {
        if (-not (Test-Path -LiteralPath (Join-Path $ProjectPath $file))) {
            throw "Existing folder is missing required project file: $file. No files were overwritten."
        }
    }
    Push-Location -LiteralPath $ProjectPath
    try {
        Write-Step 'Project status (no pull or source changes)'
        Invoke-Checked 'git.exe' @('status','-sb')

        Write-Step 'Frontend dependencies and build'
        Push-Location -LiteralPath (Join-Path $ProjectPath 'frontend')
        try {
            Invoke-Checked 'npm.cmd' @('ci')
            Invoke-Checked 'npm.cmd' @('run','build')
        } finally { Pop-Location }

        Write-Step 'Backend Gradle wrapper and compile'
        Push-Location -LiteralPath (Join-Path $ProjectPath 'backend')
        try {
            Invoke-Checked '.\gradlew.bat' @('--version')
            Invoke-Checked '.\gradlew.bat' @('classes')
        } finally { Pop-Location }

        Write-Step 'Database environment file'
        # Check ignore rules before creating a secret-bearing file.
        Invoke-Checked 'git.exe' @('check-ignore','.env')
        if (-not (Test-Path -LiteralPath '.env')) {
            $example = Get-Content -LiteralPath '.env.example'
            if (-not ($example -match '^DB_PASSWORD=')) {
                throw '.env.example does not contain DB_PASSWORD. Review the template.'
            }
            $password = [guid]::NewGuid().ToString('N')
            ($example -replace '^DB_PASSWORD=.*$', "DB_PASSWORD=$password") |
                Set-Content -LiteralPath '.env' -Encoding ASCII
            Write-Host '[OK] Created .env with a random password (not printed).'
        } else {
            Write-Host '[OK] Existing .env preserved.'
        }
        # Do not print the contents or password.
        $envLines = Get-Content -LiteralPath '.env'
        foreach ($key in @('DB_NAME','DB_USERNAME','DB_PASSWORD')) {
            if (-not ($envLines -match "^$key=\s*\S+")) {
                throw ".env is missing a nonempty $key. Edit it locally and re-run."
            }
        }

        Write-Step 'PostgreSQL container'
        Invoke-Checked 'docker.exe' @('compose','up','-d','--wait')
        Invoke-Checked 'docker.exe' @('compose','ps')
        # Use configured container environment; never print a DB password.
        $dbUser = Get-NativeResult 'docker.exe' @('compose','exec','-T','postgres','printenv','POSTGRES_USER')
        $dbName = Get-NativeResult 'docker.exe' @('compose','exec','-T','postgres','printenv','POSTGRES_DB')
        if ($dbUser.ExitCode -ne 0 -or $dbName.ExitCode -ne 0 -or -not $dbUser.Output -or -not $dbName.Output) {
            throw 'Could not read database user/name from the container.'
        }
        Invoke-Checked 'docker.exe' @('compose','exec','-T','postgres','psql','-U',$dbUser.Output,'-d',$dbName.Output,'-c','SELECT 1;')
        Write-Host '[OK] PostgreSQL query passed. Existing volumes were preserved.'
    } finally { Pop-Location }
}

$logPath = Join-Path $env:TEMP ("Cooking_Recipe_setup_{0}.log" -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
$transcriptStarted = $false
$exit = 0
try {
    Start-Transcript -Path $logPath | Out-Null
    $transcriptStarted = $true
    Refresh-Path
    Write-Step "Cooking_Recipe setup - $Mode"
    Check-Space
    $installTools = $Mode -in @('All','Tools')
    $startDocker = $Mode -ne 'Check'

    Write-Step 'Git'
    Ensure-Command 'git.exe' 'Git.Git' $installTools
    Invoke-Checked 'git.exe' @('--version')

    Write-Step 'Node.js 26 and npm'
    Ensure-Node $installTools

    Write-Step 'Java JDK 21'
    Ensure-Java $installTools

    Write-Step 'WSL 2'
    Ensure-Wsl $installTools

    Write-Step 'Docker Desktop and Compose'
    Ensure-Docker $installTools $startDocker

    Write-Step 'Visual Studio Code'
    if ($installTools) {
        Ensure-Command 'code.cmd' 'Microsoft.VisualStudioCode' $true
    } elseif (Test-Tool 'code.cmd') {
        Write-Host '[OK] VS Code CLI'
    } else {
        Write-Warning 'VS Code CLI not found; it is optional for project execution.'
    }

    if ($Mode -in @('All','Project')) {
        Prepare-Project
        Write-Step 'Installation complete'
        Write-Host "Project: $ProjectPath"
        Write-Host 'PostgreSQL remains running. Start the two app servers manually:'
        Write-Host "  cd `"$ProjectPath\backend`"; .\gradlew.bat bootRun"
        Write-Host "  cd `"$ProjectPath\frontend`"; npm.cmd run dev"
        Write-Host 'Health: http://localhost:8080/actuator/health'
        Write-Host 'Frontend: http://localhost:5173'
    } else {
        Write-Step 'Tool verification complete'
    }
} catch {
    Write-Host "`n[ERROR] $($_.Exception.Message)" -ForegroundColor Red
    Write-Host 'Fix the failed step and re-run. No automatic reboot or volume deletion is performed.'
    $exit = 1
} finally {
    if ($transcriptStarted) { Stop-Transcript | Out-Null }
    Write-Host "Setup log: $logPath"
}
exit $exit
