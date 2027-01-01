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
    Docker (default): use Docker Desktop and PostgreSQL in a container.
    Local: use PostgreSQL 17 installed on Windows; no WSL or Docker required.
    Local setup uses the default installer location, service name and port 5432.
    Supports a new Windows user or a clean Windows 11 PC with internet access.
    Re-run after a reboot or a failed step. Existing source files, .env and
    Docker volumes are not overwritten or deleted. npm ci reinstalls node_modules.
    Missing WinGet is registered/repaired when an installation is required.
    -RepairDockerDesktop explicitly allows an installer run if Desktop files
    exist without Windows registry registration. No uninstall is performed.
    The script does not start Spring Boot or Vite, push Git commits, or reboot.
.EXAMPLE
    .\setup.ps1
.EXAMPLE
    .\setup.ps1 -Mode Check
.EXAMPLE
    .\setup.ps1 -DatabaseMode Local
.EXAMPLE
    .\setup.ps1 -Mode Project -ProjectPath "C:\dev\Cooking_Recipe"
#>
[CmdletBinding()]
param(
    [ValidateSet('All','Tools','Project','Check')]
    [string]$Mode = 'All',
    [ValidateSet('Docker','Local')]
    [string]$DatabaseMode = 'Docker',
    [string]$ProjectPath,
    [switch]$RepairDockerDesktop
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
# Recover executable discovery after changing Windows accounts or after
# installers that have not refreshed the current terminal's PATH.
function Get-KnownToolPaths([string]$Name) {
    $pf = $env:ProgramFiles
    $local = $env:LOCALAPPDATA
    switch ($Name) {
        'winget.exe' { Join-Path $local 'Microsoft\WindowsApps\winget.exe' }
        'git.exe' {
            Join-Path $pf 'Git\cmd\git.exe'
            Join-Path $local 'Programs\Git\cmd\git.exe'
        }
        'node.exe' {
            Join-Path $pf 'nodejs\node.exe'
            Join-Path $local 'Programs\nodejs\node.exe'
        }
        'npm.cmd' {
            Join-Path $pf 'nodejs\npm.cmd'
            Join-Path $local 'Programs\nodejs\npm.cmd'
        }
        'docker.exe' {
            Join-Path $pf 'Docker\Docker\resources\bin\docker.exe'
            Join-Path $local 'Programs\DockerDesktop\resources\bin\docker.exe'
        }
        'code.cmd' {
            Join-Path $local 'Programs\Microsoft VS Code\bin\code.cmd'
            Join-Path $pf 'Microsoft VS Code\bin\code.cmd'
        }
    }
}
function Repair-ToolPath([string]$Name) {
    if (Test-Tool $Name) { return }
    foreach ($candidate in @(Get-KnownToolPaths $Name)) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf -ErrorAction SilentlyContinue)) { continue }
        $dir = Split-Path -Parent $candidate
        $env:Path = "$dir;$env:Path"
        if (-not (Test-Tool $Name)) { continue }
        if ($Mode -ne 'Check') {
            $userPath = [Environment]::GetEnvironmentVariable('Path','User')
            $machinePath = [Environment]::GetEnvironmentVariable('Path','Machine')
            $entries = ((@($machinePath,$userPath) -join ';') -split ';') |
                ForEach-Object { [Environment]::ExpandEnvironmentVariables($_).Trim().Trim('"').TrimEnd('\') }
            if ($entries -notcontains $dir.TrimEnd('\')) {
                $newPath = (@($userPath,$dir) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ';'
                [Environment]::SetEnvironmentVariable('Path',$newPath,'User')
            }
        }
        Write-Host "[OK] Found $Name at $candidate"
        return
    }
}
function Get-NativeResult {
    param([string]$Exe, [string[]]$Arguments = @())
    if (-not (Test-Tool $Exe)) {
        return [pscustomobject]@{ ExitCode = -1; Output = "$Exe not found" }
    }
    # Java and WSL may write ordinary status messages to stderr.
    $ErrorActionPreference = 'Continue'
    $output = & $Exe @Arguments 2>&1 | ForEach-Object {
        # Windows PowerShell wraps stderr in ErrorRecords, including ordinary
        # version output from Java. Keep the message and actual process code.
        if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message }
        else { [string]$_ }
    } | Out-String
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
# WinGet may not yet be registered for a newly created Windows account.
# If App Installer is absent, use Microsoft's documented repair module.
function Ensure-Winget {
    Repair-ToolPath 'winget.exe'
    if ((Get-NativeResult 'winget.exe' @('--version')).ExitCode -eq 0) { return }
    Write-Step 'Register WinGet for current user'
    try {
        Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop
    } catch {
        Write-Warning 'App Installer registration was not available; trying WinGet repair.'
    }
    Refresh-Path
    Repair-ToolPath 'winget.exe'
    if ((Get-NativeResult 'winget.exe' @('--version')).ExitCode -eq 0) { return }

    Write-Step 'Bootstrap WinGet'
    $oldProtocol = [Net.ServicePointManager]::SecurityProtocol
    try {
        [Net.ServicePointManager]::SecurityProtocol = $oldProtocol -bor [Net.SecurityProtocolType]::Tls12
        Install-PackageProvider -Name NuGet -Scope CurrentUser -Force | Out-Null
        Install-Module -Name Microsoft.WinGet.Client -Scope CurrentUser -Repository PSGallery -Force -ErrorAction Stop
        Import-Module Microsoft.WinGet.Client -ErrorAction Stop
        Repair-WinGetPackageManager -Force -Latest -ErrorAction Stop | Out-Null
    } catch {
        throw 'WinGet repair failed. Install or update Microsoft App Installer from Microsoft Store, open a new PowerShell, and re-run setup.'
    } finally {
        [Net.ServicePointManager]::SecurityProtocol = $oldProtocol
    }
    Refresh-Path
    Repair-ToolPath 'winget.exe'
    if ((Get-NativeResult 'winget.exe' @('--version')).ExitCode -ne 0) {
        throw 'WinGet is not ready. Reopen PowerShell after App Installer registration and re-run setup.'
    }
}
function Install-WingetPackage {
    param([string]$Id, [string]$Version)
    Ensure-Winget
    $installArgs = @('install','--id',$Id,'-e','--source','winget',
        '--accept-package-agreements','--accept-source-agreements')
    if ($Version) { $installArgs += @('--version',$Version) }
    Invoke-Checked 'winget.exe' $installArgs
    Refresh-Path
}
function Ensure-Command {
    param([string]$Name, [string]$PackageId, [bool]$Install)
    Repair-ToolPath $Name
    if (-not (Test-Tool $Name)) {
        if (-not $Install) { throw "$Name is missing. Run setup with -Mode Tools first." }
        Install-WingetPackage $PackageId
        Repair-ToolPath $Name
    }
    if (-not (Test-Tool $Name)) {
        throw "$Name is not on PATH yet. Open a new PowerShell window and re-run."
    }
    Write-Host "[OK] $Name"
}
function Ensure-Node([bool]$Install) {
    Repair-ToolPath 'node.exe'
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
        Repair-ToolPath 'node.exe'
    }
    Repair-ToolPath 'npm.cmd'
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
    # WSL 2.1.5+ is required by Docker Desktop's WSL 2 backend.
    # Do not require a separate Ubuntu or other Linux distribution.
    if ($version.Output -match '\b\d+\.\d+\.\d+(?:\.\d+)?\b') {
        $wslVersion = [version]$Matches[0]
        Write-Host "WSL version: $wslVersion"
        if ($wslVersion -lt [version]'2.1.5') {
            if (-not $Install) { throw 'WSL is too old for Docker Desktop. Run setup with -Mode Tools.' }
            Write-Host 'Updating WSL; administrator approval or a reboot may be required.'
            $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\wsl.exe') -ArgumentList @('--update') -Verb RunAs -Wait -PassThru
            if ($process.ExitCode -notin @(0,3010,1641)) {
                throw "WSL update failed with exit code $($process.ExitCode)."
            }
            throw 'WSL update requested. Restart Windows if needed, then re-run setup.'
        }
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
function Ensure-DockerCompose {
    $compose = Get-NativeResult 'docker.exe' @('compose','version')
    if ($compose.ExitCode -eq 0) {
        Write-Host $compose.Output
        return
    }
    if ($Mode -eq 'Check') {
        throw 'Docker Compose is not available. Run setup with -Mode Tools or -Mode Project to repair plugin discovery.'
    }

    # Docker Desktop may be installed for all users while its plugin directory
    # was registered only for the old Windows user. Locate the bundled plugin.
    $roots = @(
        (Join-Path $env:ProgramFiles 'Docker\Docker')
        (Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop')
    )
    $pluginDirs = @(
        (Join-Path $env:ProgramFiles 'Docker\cli-plugins')
        foreach ($root in $roots) {
            Join-Path $root 'resources\cli-plugins'
            Join-Path $root 'resources\bin'
            Join-Path $root 'cli-plugins'
        }
    )
    $pluginDir = $null
    foreach ($dir in ($pluginDirs | Select-Object -Unique)) {
        $plugin = Join-Path $dir 'docker-compose.exe'
        if (-not (Test-Path -LiteralPath $plugin -PathType Leaf -ErrorAction SilentlyContinue)) { continue }
        $metadata = Get-NativeResult $plugin @('docker-cli-plugin-metadata')
        if ($metadata.ExitCode -ne 0) { continue }
        try {
            if (($metadata.Output | ConvertFrom-Json).SchemaVersion -eq '0.1.0') {
                $pluginDir = $dir
                break
            }
        } catch { continue }
    }
    if (-not $pluginDir) {
        throw 'Docker Compose plugin was not found in Docker Desktop. Check or repair the existing Docker Desktop installation; do not delete database volumes.'
    }

    # The CLI's supported extra plugin directories setting lets Compose keep
    # using the Desktop-managed binary rather than copying a stale executable.
    $configDir = if ($env:DOCKER_CONFIG) {
        [System.IO.Path]::GetFullPath($env:DOCKER_CONFIG)
    } else {
        Join-Path $HOME '.docker'
    }
    $configFile = Join-Path $configDir 'config.json'
    $original = $null
    if (Test-Path -LiteralPath $configFile -PathType Leaf) {
        $original = [System.IO.File]::ReadAllText($configFile)
        try { $config = $original | ConvertFrom-Json -ErrorAction Stop }
        catch { throw 'Docker CLI config.json is not valid JSON. Review it locally before retrying; it was not modified.' }
        if ($config -isnot [pscustomobject]) { throw 'Docker CLI config.json is not a JSON object. It was not modified.' }
    } else {
        $config = [pscustomobject]@{}
    }
    $dirs = @($config.cliPluginsExtraDirs | Where-Object { $_ })
    if ($dirs -contains $pluginDir) {
        throw 'The Docker Compose plugin directory is already registered but Compose failed. Check Docker Desktop or conflicting user plugins.'
    }
    $config | Add-Member -NotePropertyName cliPluginsExtraDirs -NotePropertyValue @($dirs + $pluginDir) -Force
    if (-not (Test-Path -LiteralPath $configDir -PathType Container)) {
        New-Item -ItemType Directory -Path $configDir -Force | Out-Null
    }
    $temp = Join-Path $configDir ("config.setup.{0}.tmp" -f [guid]::NewGuid().ToString('N'))
    try {
        $json = $config | ConvertTo-Json -Depth 100
        [System.IO.File]::WriteAllText($temp, $json, (New-Object System.Text.UTF8Encoding($false)))
        # Avoid overwriting changes another Docker process made concurrently.
        if ($null -ne $original) {
            if (-not (Test-Path -LiteralPath $configFile -PathType Leaf) -or
                [System.IO.File]::ReadAllText($configFile) -cne $original) {
                throw 'Docker CLI config changed during setup. Re-run setup after Docker Desktop is ready.'
            }
            [System.IO.File]::Replace($temp,$configFile,$null)
        } else {
            [System.IO.File]::Move($temp,$configFile)
        }
    } finally {
        if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Force }
    }
    Write-Host "[OK] Registered bundled Docker Compose directory: $pluginDir"
    Invoke-Checked 'docker.exe' @('compose','version')
}
function Test-DockerDesktopRegistration([string]$Scope = 'Any') {
    $hives = switch ($Scope) {
        'Machine' { 'HKLM:' }
        'User' { 'HKCU:' }
        default { 'HKLM:'; 'HKCU:' }
    }
    foreach ($hive in $hives) {
        foreach ($key in @(
            "$hive\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Docker Desktop",
            "$hive\SOFTWARE\Docker Inc.\Docker Desktop"
        )) {
            if (Test-Path -LiteralPath $key -ErrorAction SilentlyContinue) { return $true }
        }
    }
    return $false
}
function Get-DockerDesktopPath {
    $machine = Join-Path $env:ProgramFiles 'Docker\Docker\Docker Desktop.exe'
    $user = Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\Docker Desktop.exe'
    $candidates = if (Test-DockerDesktopRegistration 'User') { @($user,$machine) } else { @($machine,$user) }
    $candidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
}
function Ensure-Docker([bool]$Install, [bool]$StartEngine) {
    Ensure-Command 'docker.exe' 'Docker.DockerDesktop' $Install
    Invoke-Checked 'docker.exe' @('--version')
    # First-run Docker Desktop may not register its CLI plugins until it starts.
    $engine = Get-NativeResult 'docker.exe' @('info','--format','{{.ServerVersion}}')
    $desktop = Get-DockerDesktopPath
    if ($engine.ExitCode -ne 0 -and $desktop -and -not (Test-DockerDesktopRegistration)) {
        # A previous installation can leave binaries without registry keys.
        # Running Desktop directly then fails before WSL/Compose initialize.
        if (-not ($Install -and $RepairDockerDesktop)) {
            throw 'Docker Desktop files exist but Windows installation registration is missing. Back up important Docker data, then re-run setup with -RepairDockerDesktop in All or Tools mode. No uninstall or volume deletion is performed.'
        }
        Write-Step 'Restore Docker Desktop installation registration'
        Install-WingetPackage 'Docker.DockerDesktop'
        Repair-ToolPath 'docker.exe'
        if (-not (Test-DockerDesktopRegistration)) {
            throw 'Docker Desktop installation registration is still missing. Review the installer result; no uninstall was attempted.'
        }
        $desktop = Get-DockerDesktopPath
        $engine = Get-NativeResult 'docker.exe' @('info','--format','{{.ServerVersion}}')
    }
    if ($engine.ExitCode -ne 0 -and $StartEngine) {
        if ($desktop) {
            Write-Host 'Opening Docker Desktop. Complete any first-run prompts.'
            Start-Process -FilePath $desktop
        } else {
            Write-Host 'Open Docker Desktop manually.'
        }
        for ($i = 0; $i -lt 60; $i++) {
            Start-Sleep -Seconds 5
            $engine = Get-NativeResult 'docker.exe' @('info','--format','{{.ServerVersion}}')
            if ($engine.ExitCode -eq 0) { break }
            if (($i + 1) % 6 -eq 0) {
                Write-Host "Waiting for Docker Engine... $((($i + 1) * 5)) seconds (complete any Desktop prompts)"
            }
        }
    }
    if ($engine.ExitCode -ne 0) {
        throw 'Docker engine is not ready. Finish first-run prompts in Docker Desktop, select WSL 2 and Linux containers, or reboot if requested; then re-run setup.'
    }
    Write-Host "[OK] Docker engine $($engine.Output)"
    Ensure-DockerCompose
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
# Local PostgreSQL support: the application still uses localhost:5432.
function Ensure-LocalPostgreSQL {
    param([bool]$Install, [bool]$StartService)

    $script:Psql17 = Join-Path $env:ProgramFiles 'PostgreSQL\17\bin\psql.exe'
    $serviceName = 'postgresql-x64-17'
    $service = Get-Service -Name $serviceName -ErrorAction SilentlyContinue
    $psqlExists = Test-Path -LiteralPath $script:Psql17

    if (-not $service -or -not $psqlExists) {
        if ($service -or $psqlExists) {
            throw 'Incomplete PostgreSQL installation detected.'
        }
        if (-not $Install) {
            throw 'PostgreSQL 17 is missing. Run setup with -Mode All.'
        }

        Ensure-Winget
        Write-Host 'Install PostgreSQL 17 using the default directory and port 5432.'
        Invoke-Checked 'winget.exe' @(
            'install',
            '--id', 'PostgreSQL.PostgreSQL.17',
            '-e',
            '--source', 'winget',
            '--interactive',
            '--accept-package-agreements',
            '--accept-source-agreements'
        )
        $service = Get-Service -Name $serviceName -ErrorAction SilentlyContinue
    }

    if (-not $service -or -not (Test-Path -LiteralPath $script:Psql17)) {
        throw 'PostgreSQL 17 installation verification failed.'
    }

    if ($service.Status -ne 'Running') {
        if (-not $StartService) {
            throw 'PostgreSQL service is not running.'
        }
        try {
            Start-Service -Name $serviceName -ErrorAction Stop
        } catch {
            throw 'Cannot start PostgreSQL. Check Windows service permissions.'
        }
    }

    $version = Get-NativeResult $script:Psql17 @('--version')
    if ($version.ExitCode -ne 0 -or $version.Output -notmatch '17\.') {
        throw 'Expected PostgreSQL 17.'
    }
    Write-Host "[OK] $($version.Output)"
    Write-Host '[OK] PostgreSQL service is running.'

    $pgIsReady = Join-Path (Split-Path -Parent $script:Psql17) 'pg_isready.exe'
    Invoke-Checked $pgIsReady @('-h','localhost','-p','5432')
}

function Invoke-LocalPsql {
    param(
        [string]$Database,
        [string]$User,
        [string]$Password,
        [string]$Sql
    )
    $oldPassword = $env:PGPASSWORD
    $oldEncoding = $env:PGCLIENTENCODING

    try {
        # Temporary credentials only. Never print SQL or passwords.
        $env:PGPASSWORD = $Password
        $env:PGCLIENTENCODING = 'UTF8'
        $OutputEncoding = New-Object System.Text.UTF8Encoding($false)
        $ErrorActionPreference = 'Continue'
        $arguments = @(
            '-X', '-q', '-A', '-t', '-w',
            '-h', 'localhost',
            '-p', '5432',
            '-U', $User,
            '-d', $Database,
            '-v', 'ON_ERROR_STOP=1'
        )

        # SQL is sent through stdin rather than command-line arguments.
        $output = $Sql | & $script:Psql17 @arguments 2>&1 | ForEach-Object {
            if ($_ -is [System.Management.Automation.ErrorRecord]) { $_.Exception.Message }
            else { [string]$_ }
        } | Out-String
        $code = $LASTEXITCODE
        return [pscustomobject]@{ ExitCode = $code; Output = $output.Trim() }
    } finally {
        $env:PGPASSWORD = $oldPassword
        $env:PGCLIENTENCODING = $oldEncoding
    }
}

function Get-LocalDatabaseSettings {
    if (-not (Test-Path -LiteralPath '.env')) {
        return $null
    }

    $settings = @{}
    foreach ($line in [System.IO.File]::ReadAllLines(
        (Join-Path (Get-Location).Path '.env')
    )) {
        if ($line -match '^(DB_NAME|DB_USERNAME|DB_PASSWORD)=(.*)$') {
            if ($settings.ContainsKey($Matches[1])) {
                throw 'Duplicate database setting in .env.'
            }
            $settings[$Matches[1]] = $Matches[2]
        }
    }

    if (
        $settings['DB_NAME'] -ne 'cooking_recipe' -or
        $settings['DB_USERNAME'] -ne 'recipe_user' -or
        [string]::IsNullOrWhiteSpace($settings['DB_PASSWORD'])
    ) {
        throw 'Invalid database settings in .env.'
    }
    return [pscustomobject]$settings
}

function Test-LocalDatabase {
    param([string]$Password)
    $result = Invoke-LocalPsql -Database 'cooking_recipe' -User 'recipe_user' -Password $Password -Sql "SELECT current_database() || '|' || current_user;"
    return (
        $result.ExitCode -eq 0 -and
        $result.Output -eq 'cooking_recipe|recipe_user'
    )
}

function Prepare-LocalDatabase {
    Write-Step 'Local PostgreSQL database setup'
    $settings = Get-LocalDatabaseSettings

    # Reuse an existing working database.
    if ($settings -and (Test-LocalDatabase $settings.DB_PASSWORD)) {
        Write-Host '[OK] Existing database and .env preserved.'
        Write-Host '[OK] PostgreSQL connection verified.'
        return
    }

    $hadEnv = $null -ne $settings
    $securePassword = Read-Host 'Enter PostgreSQL postgres administrator password' -AsSecureString
    $pointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)

    try {
        $adminPassword = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($pointer)
        $stateSql = @'
SELECT
    CASE WHEN EXISTS (
        SELECT 1 FROM pg_roles WHERE rolname = 'recipe_user'
    ) THEN '1' ELSE '0' END
    || '|' ||
    CASE WHEN EXISTS (
        SELECT 1 FROM pg_database WHERE datname = 'cooking_recipe'
    ) THEN '1' ELSE '0' END;
'@

        $state = Invoke-LocalPsql -Database 'postgres' -User 'postgres' -Password $adminPassword -Sql $stateSql
        if (
            $state.ExitCode -ne 0 -or
            $state.Output -notmatch '^[01]\|[01]$'
        ) {
            throw 'Cannot authenticate as postgres or inspect database state.'
        }

        $parts = $state.Output -split '\|'
        $roleExists = $parts[0] -eq '1'
        $dbExists = $parts[1] -eq '1'

        # Never replace an unknown existing database or password.
        if (-not $hadEnv -and ($roleExists -or $dbExists)) {
            throw 'Existing database or role found. Restore the original .env.'
        }
        if ($dbExists) {
            throw 'Database already exists but connection failed. Check .env.'
        }

        if (-not $hadEnv) {
            $dbPassword = [guid]::NewGuid().ToString('N')
            $content = @"
DB_NAME=cooking_recipe
DB_USERNAME=recipe_user
DB_PASSWORD=$dbPassword
"@
            New-Item -ItemType File -Path '.env' -Value $content | Out-Null
            Write-Host '[OK] Created .env with generated password.'
            $settings = Get-LocalDatabaseSettings
        }

        $dbPassword = $settings.DB_PASSWORD
        if (-not $roleExists) {
            # Escape single quotes before constructing the SQL literal.
            $escapedPassword = $dbPassword.Replace("'", "''")
            $createRoleSql = @"
SET standard_conforming_strings = on;
CREATE ROLE recipe_user WITH LOGIN PASSWORD '$escapedPassword';
"@

            $result = Invoke-LocalPsql -Database 'postgres' -User 'postgres' -Password $adminPassword -Sql $createRoleSql
            if ($result.ExitCode -ne 0) {
                throw 'Failed to create recipe_user.'
            }
            Write-Host '[OK] Created recipe_user.'
        } else {
            # Resume a partial setup only if the existing password is valid.
            $login = Invoke-LocalPsql -Database 'postgres' -User 'recipe_user' -Password $dbPassword -Sql 'SELECT current_user;'
            if ($login.ExitCode -ne 0 -or $login.Output -ne 'recipe_user') {
                throw 'Existing recipe_user password does not match .env.'
            }
        }

        $result = Invoke-LocalPsql -Database 'postgres' -User 'postgres' -Password $adminPassword -Sql 'CREATE DATABASE cooking_recipe OWNER recipe_user;'
        if ($result.ExitCode -ne 0) {
            throw 'Failed to create cooking_recipe database.'
        }
        Write-Host '[OK] Created cooking_recipe database.'

        if (-not (Test-LocalDatabase $dbPassword)) {
            throw 'Local database connection verification failed.'
        }
        Write-Host '[OK] Local PostgreSQL connection verified.'
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($pointer)
        $adminPassword = $null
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
        if ($DatabaseMode -eq 'Local') {
            Prepare-LocalDatabase
            return
        }
        if (-not (Test-Path -LiteralPath '.env')) {
            # Do not generate a new password over an existing database.
            # Use only the public template when resolving the Compose volume name.
            $config = Get-NativeResult 'docker.exe' @('compose','--env-file','.env.example','config','--format','json')
            if ($config.ExitCode -ne 0) { throw 'Could not resolve Compose database configuration.' }
            try {
                $volumeName = ($config.Output | ConvertFrom-Json).volumes.postgres_data.name
            } catch {
                throw 'Could not identify the database volume; no .env was created.'
            }
            if (-not $volumeName) { throw 'Could not identify the database volume; no .env was created.' }
            $volumes = Get-NativeResult 'docker.exe' @('volume','ls','--format','{{.Name}}')
            $containers = Get-NativeResult 'docker.exe' @('ps','-a','--format','{{.Names}}')
            if ($volumes.ExitCode -ne 0 -or $containers.ExitCode -ne 0) {
                throw 'Could not check existing database data; no .env was created.'
            }
            if (($volumes.Output -split '\r?\n') -contains $volumeName -or
                ($containers.Output -split '\r?\n') -contains 'cooking-recipe-db') {
                throw 'Existing database data detected but .env is missing. Restore the original .env before re-running; no database data was changed.'
            }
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
    Write-Step "Cooking_Recipe setup - $Mode / $DatabaseMode"
    Write-Host "Windows user: $env:USERNAME"
    Write-Host "Project: $ProjectPath"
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

    if ($DatabaseMode -eq 'Docker') {
        Write-Step 'WSL 2'
        Ensure-Wsl $installTools

        Write-Step 'Docker Desktop and Compose'
        Ensure-Docker $installTools $startDocker
    } else {
        Write-Step 'Local PostgreSQL 17'
        Ensure-LocalPostgreSQL $installTools ($Mode -ne 'Check')
    }

    Write-Step 'Visual Studio Code'
    if ($installTools) {
        Ensure-Command 'code.cmd' 'Microsoft.VisualStudioCode' $true
    } else {
        Repair-ToolPath 'code.cmd'
        if (Test-Tool 'code.cmd') {
            Write-Host '[OK] VS Code CLI'
        } else {
            Write-Warning 'VS Code CLI not found; it is optional for project execution.'
        }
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
