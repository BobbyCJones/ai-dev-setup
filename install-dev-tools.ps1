# install-dev-tools.ps1
# Configures a Windows developer machine for agent-assisted development.
# Installs mise, installs tools from the repo's manifest, configures git,
# installs repo-managed shell snippets, and optionally manages global agent template blocks.
# Safe to run multiple times -- skips or preserves user-owned config when possible.
#
# Usage:
#   .\install-dev-tools.ps1
#   .\install-dev-tools.ps1 -Yes
#   .\install-dev-tools.ps1 -Yes -InstallAgentTemplates
#
# Requirements:
#   - Windows 10/11 with winget (App Installer)
#   - PowerShell 5.1 or 7+
#   - Internet access

#Requires -Version 5.1

[CmdletBinding()]
param(
    [switch]$Yes,
    [switch]$InstallAgentTemplates
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Continue"
$script:HadWarnings = $false
$script:HadFailures = $false

function Write-Step($Message) {
    Write-Host "`n>> $Message" -ForegroundColor Cyan
}

function Write-Ok($Message) {
    Write-Host "   [ok] $Message" -ForegroundColor Green
}

function Write-Skip($Message) {
    Write-Host "   [--] $Message" -ForegroundColor DarkGray
}

function Write-Warn($Message) {
    $script:HadWarnings = $true
    Write-Host "   [??] $Message" -ForegroundColor Yellow
}

function Write-Fail($Message) {
    $script:HadFailures = $true
    Write-Host "   [!!] $Message" -ForegroundColor Red
}

function Test-CommandAvailable {
    param([Parameter(Mandatory = $true)][string]$Name)
    return $null -ne (Get-Command $Name -ErrorAction SilentlyContinue)
}

function Ensure-ParentDirectory {
    param([Parameter(Mandatory = $true)][string]$Path)
    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path -LiteralPath $directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }
}

function Ensure-FileExists {
    param([Parameter(Mandatory = $true)][string]$Path)
    Ensure-ParentDirectory -Path $Path
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType File -Force -Path $Path | Out-Null
    }
}

function Get-DefaultTextEncoding {
    param([Parameter(Mandatory = $true)][string]$Path)

    $extension = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
    if ($extension -eq ".ps1" -or $extension -eq ".md") {
        return [System.Text.UTF8Encoding]::new($true)
    }

    return [System.Text.UTF8Encoding]::new($false)
}

function Get-PreferredNewLine {
    param([Parameter(Mandatory = $true)][string]$Path)

    $leaf = Split-Path -Leaf $Path
    if ($leaf -eq ".bashrc" -or [System.IO.Path]::GetExtension($Path).ToLowerInvariant() -eq ".bash") {
        return "`n"
    }

    return [System.Environment]::NewLine
}

function Get-TextFileState {
    param([Parameter(Mandatory = $true)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{
            Content  = ""
            Encoding = Get-DefaultTextEncoding -Path $Path
            NewLine  = Get-PreferredNewLine -Path $Path
        }
    }

    $reader = $null
    try {
        $reader = [System.IO.StreamReader]::new($Path, $true)
        $content = $reader.ReadToEnd()
        $encoding = $reader.CurrentEncoding
    } catch {
        throw "Could not read text file '$Path': $($_.Exception.Message)"
    } finally {
        if ($null -ne $reader) {
            $reader.Dispose()
        }
    }

    # StreamReader reports a BOM-writing UTF-8 encoding even for files without a BOM. A BOM breaks
    # ~/.bashrc, so keep the file's original choice.
    if ($encoding -is [System.Text.UTF8Encoding]) {
        $bytes = [System.IO.File]::ReadAllBytes($Path)
        $hasBom = $bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF
        $encoding = [System.Text.UTF8Encoding]::new($hasBom)
    }

    $newlineMatch = [regex]::Match($content, "`r`n|`n|`r")
    $newLine = if ($newlineMatch.Success) { $newlineMatch.Value } else { Get-PreferredNewLine -Path $Path }

    return [pscustomobject]@{
        Content  = $content
        Encoding = $encoding
        NewLine  = $newLine
    }
}

function Write-TextFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Content,
        [Parameter(Mandatory = $true)][System.Text.Encoding]$Encoding
    )

    Ensure-ParentDirectory -Path $Path
    [System.IO.File]::WriteAllText($Path, $Content, $Encoding)
}

function Add-NamedBlockIfMissing {
    param(
        [Parameter(Mandatory = $true)][string]$File,
        [Parameter(Mandatory = $true)][string]$Marker,
        [Parameter(Mandatory = $true)][string]$Content
    )

    try {
        $state = Get-TextFileState -Path $File
    } catch {
        Write-Warn $_.Exception.Message
        return "skipped"
    }

    if ($state.Content -match [regex]::Escape($Marker)) {
        return "unchanged"
    }

    $normalizedContent = ($Content -replace "`r`n", "`n") -replace "`r", "`n"
    if ($state.NewLine -ne "`n") {
        $normalizedContent = $normalizedContent -replace "`n", $state.NewLine
    }

    $prefix = if ([string]::IsNullOrEmpty($state.Content)) { "" } else { $state.NewLine }
    try {
        Write-TextFile -Path $File -Content ($state.Content + $prefix + $normalizedContent) -Encoding $state.Encoding
    } catch {
        Write-Warn "Could not update text file '$File': $($_.Exception.Message)"
        return "skipped"
    }

    return "inserted"
}

function Set-NamedBlock {
    param(
        [Parameter(Mandatory = $true)][string]$File,
        [Parameter(Mandatory = $true)][string]$StartMarker,
        [Parameter(Mandatory = $true)][string]$EndMarker,
        [Parameter(Mandatory = $true)][string]$Content
    )

    try {
        $state = Get-TextFileState -Path $File
    } catch {
        Write-Warn $_.Exception.Message
        return "skipped"
    }

    $normalizedContent = ($Content -replace "`r`n", "`n") -replace "`r", "`n"
    if ($state.NewLine -ne "`n") {
        $normalizedContent = $normalizedContent -replace "`n", $state.NewLine
    }

    $blockPattern = "(?ms)^[^\S\r\n]*" + [regex]::Escape($StartMarker) + ".*?" + [regex]::Escape($EndMarker) + "[^\r\n]*(\r?\n)?"
    $existingBlock = [regex]::Match($state.Content, $blockPattern)

    if ($existingBlock.Success) {
        if ($existingBlock.Value.Trim() -eq $normalizedContent.Trim()) {
            return "unchanged"
        }

        # Keep the line break the pattern consumed so a block in the middle of a file stays on its own lines.
        $replacement = $normalizedContent + $existingBlock.Groups[1].Value
        $updated = $state.Content.Substring(0, $existingBlock.Index) + $replacement + $state.Content.Substring($existingBlock.Index + $existingBlock.Length)
        try {
            Write-TextFile -Path $File -Content $updated -Encoding $state.Encoding
        } catch {
            Write-Warn "Could not update text file '$File': $($_.Exception.Message)"
            return "skipped"
        }
        return "updated"
    }

    $prefix = if ([string]::IsNullOrEmpty($state.Content)) { "" } else { $state.NewLine }
    try {
        Write-TextFile -Path $File -Content ($state.Content + $prefix + $normalizedContent) -Encoding $state.Encoding
    } catch {
        Write-Warn "Could not update text file '$File': $($_.Exception.Message)"
        return "skipped"
    }

    return "inserted"
}

function Install-ManagedFile {
    param(
        [Parameter(Mandatory = $true)][string]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )

    if (-not (Test-Path -LiteralPath $Source)) {
        Write-Fail "Managed source file not found: $Source"
        return
    }

    Ensure-ParentDirectory -Path $Destination

    if (Test-Path -LiteralPath $Destination) {
        $sourceHash = (Get-FileHash -LiteralPath $Source -Algorithm SHA256).Hash
        $destHash   = (Get-FileHash -LiteralPath $Destination -Algorithm SHA256).Hash
        if ($sourceHash -eq $destHash) {
            Write-Skip "managed file already current: $Destination"
            return
        }
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
        Write-Ok "managed file updated -> $Destination"
    } else {
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
        Write-Ok "managed file installed -> $Destination"
    }
}

function Merge-ClaudeSettingsPermissions {
    param(
        [Parameter(Mandatory = $true)][string]$SettingsPath,
        [Parameter(Mandatory = $true)][string]$FragmentPath
    )

    if (-not (Test-Path -LiteralPath $FragmentPath)) {
        Write-Fail "Managed settings fragment not found: $FragmentPath"
        return
    }

    $fragmentRoot = Get-Content -LiteralPath $FragmentPath -Raw | ConvertFrom-Json
    $fragment = $fragmentRoot.permissions
    $fragmentEnv = if ($fragmentRoot.PSObject.Properties.Name -contains "env") { $fragmentRoot.env } else { $null }

    Ensure-FileExists -Path $SettingsPath
    $raw = (Get-TextFileState -Path $SettingsPath).Content

    if ([string]::IsNullOrWhiteSpace($raw)) {
        $settings = [pscustomobject]@{}
    } else {
        try {
            $settings = $raw | ConvertFrom-Json
        } catch {
            Write-Fail "Could not parse '$SettingsPath' as JSON: $($_.Exception.Message)"
            return
        }
    }

    if ($settings.PSObject.Properties.Name -notcontains "permissions") {
        $settings | Add-Member -MemberType NoteProperty -Name "permissions" -Value ([pscustomobject]@{})
    }

    $changes = @()
    foreach ($kind in @("allow", "deny")) {
        $rules = @($fragment.$kind)
        if ($settings.permissions.PSObject.Properties.Name -notcontains $kind) {
            $settings.permissions | Add-Member -MemberType NoteProperty -Name $kind -Value @()
        }
        $existing = @($settings.permissions.$kind)

        foreach ($rule in $rules) {
            if ($existing -notcontains $rule) {
                $existing += $rule
                $changes += "added ${kind}: $rule"
            }
        }
        $settings.permissions.$kind = $existing
    }

    # Env keys are added when absent. A different existing value is the user's choice and stays.
    if ($null -ne $fragmentEnv) {
        if ($settings.PSObject.Properties.Name -notcontains "env" -or $null -eq $settings.env) {
            $settings | Add-Member -MemberType NoteProperty -Name "env" -Value ([pscustomobject]@{}) -Force
        }
        foreach ($property in $fragmentEnv.PSObject.Properties) {
            if ($settings.env.PSObject.Properties.Name -notcontains $property.Name) {
                $settings.env | Add-Member -MemberType NoteProperty -Name $property.Name -Value $property.Value
                $changes += "added env: $($property.Name)=$($property.Value)"
            } elseif ($settings.env.($property.Name) -ne $property.Value) {
                Write-Warn "settings.json env $($property.Name) is '$($settings.env.($property.Name))'; leaving it unchanged (wanted '$($property.Value)')"
            }
        }
    }

    if ($changes.Count -eq 0) {
        Write-Skip "Claude settings.json permission rules already current"
        return
    }

    $json = $settings | ConvertTo-Json -Depth 20
    try {
        $backupPath = "$SettingsPath.bak-ai-dev-setup"
        if ((Get-Item -LiteralPath $SettingsPath).Length -gt 0 -and -not (Test-Path -LiteralPath $backupPath)) {
            Copy-Item -LiteralPath $SettingsPath -Destination $backupPath
            Write-Ok "settings.json backed up -> $backupPath"
        }
        Write-TextFile -Path $SettingsPath -Content $json -Encoding ([System.Text.UTF8Encoding]::new($false))
    } catch {
        Write-Fail "Could not update '$SettingsPath': $($_.Exception.Message)"
        return
    }
    Write-Ok "Claude settings.json updated: $($changes -join '; ')"
}

function Get-GitConfigValue {
    param([Parameter(Mandatory = $true)][string]$Key)
    $value = git config --global $Key 2>$null
    if ($LASTEXITCODE -ne 0 -or $null -eq $value) {
        return ""
    }
    return $value.Trim()
}

function Set-GitConfigIfUnset {
    param(
        [Parameter(Mandatory = $true)][string]$Key,
        [Parameter(Mandatory = $true)][string]$Value
    )

    $currentValue = Get-GitConfigValue -Key $Key
    if ($currentValue -eq $Value) {
        Write-Skip "git $Key already set"
        return
    }

    if (-not [string]::IsNullOrWhiteSpace($currentValue)) {
        Write-Warn "git $Key already has a different value; leaving it unchanged"
        Write-Host "       Current: $currentValue" -ForegroundColor DarkGray
        Write-Host "       Wanted : $Value" -ForegroundColor DarkGray
        return
    }

    git config --global $Key "$Value"
    if ($LASTEXITCODE -eq 0) {
        Write-Ok "git $Key = $Value"
    } else {
        Write-Fail "git $Key update failed"
    }
}

function Test-ModuleInstallPrerequisites {
    try {
        Import-Module PowerShellGet -ErrorAction Stop | Out-Null
    } catch {
        Write-Warn "PowerShellGet could not be loaded in this PowerShell session"
        Write-Host "       $($_.Exception.Message)" -ForegroundColor DarkGray
        return $false
    }

    if (-not (Get-Command Install-Module -ErrorAction SilentlyContinue)) {
        Write-Warn "Install-Module is not available in this PowerShell session"
        return $false
    }

    if (-not (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue)) {
        $errors = @()
        Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force -ErrorAction SilentlyContinue -ErrorVariable +errors | Out-Null
        if (-not (Get-PackageProvider -ListAvailable -Name NuGet -ErrorAction SilentlyContinue)) {
            Write-Fail "NuGet package provider is required before installing PowerShell modules"
            foreach ($errorRecord in $errors) {
                Write-Host "       $($errorRecord.Exception.Message)" -ForegroundColor DarkGray
            }
            Write-Host "       Install-PackageProvider -Name NuGet -MinimumVersion 2.8.5.201 -Scope CurrentUser -Force" -ForegroundColor DarkGray
            return $false
        }
        Write-Ok "NuGet package provider"
    } else {
        Write-Skip "NuGet package provider already installed"
    }

    $gallery = Get-PSRepository -Name PSGallery -ErrorAction SilentlyContinue
    if ($null -eq $gallery) {
        Write-Fail "PSGallery repository is not registered"
        Write-Host "       Register-PSRepository -Default" -ForegroundColor DarkGray
        return $false
    }

    return $true
}

function Get-CurrentUserExecutionPolicy {
    try {
        Import-Module Microsoft.PowerShell.Security -ErrorAction Stop | Out-Null
    } catch {
        Write-Warn "Execution policy could not be inspected in this PowerShell session"
        Write-Host "       $($_.Exception.Message)" -ForegroundColor DarkGray
        return $null
    }

    try {
        return Get-ExecutionPolicy -Scope CurrentUser -ErrorAction Stop
    } catch {
        Write-Warn "Execution policy lookup failed in this PowerShell session"
        Write-Host "       $($_.Exception.Message)" -ForegroundColor DarkGray
        return $null
    }
}

function Install-RequiredModule {
    param([Parameter(Mandatory = $true)][string]$Name)

    if (Get-Module -ListAvailable -Name $Name) {
        Write-Skip "$Name already installed"
        return
    }

    $errors = @()
    Install-Module $Name -Scope CurrentUser -Force -ErrorAction SilentlyContinue -ErrorVariable +errors

    if (Get-Module -ListAvailable -Name $Name) {
        Write-Ok $Name
        return
    }

    Write-Fail "$Name install failed"
    foreach ($errorRecord in $errors) {
        Write-Host "       $($errorRecord.Exception.Message)" -ForegroundColor DarkGray
    }
}

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$managedRoot = Join-Path $env:USERPROFILE ".ai-dev-setup"
$repoManagedConfigDir = Join-Path $scriptDir "managed-config"
$miseManagedFragmentName = "ai-dev-setup-tools.toml"
$miseDataDir = Join-Path (Split-Path -Parent $scriptDir) ".mise"

$managedPowerShellSource = Join-Path $repoManagedConfigDir "powershell\dev-tools-profile.ps1"
$managedBashSource = Join-Path $repoManagedConfigDir "bash\dev-tools.bash"
$managedMiseFragmentSource = Join-Path $scriptDir "mise.toml"
$managedPowerShellTarget = Join-Path $managedRoot "powershell\dev-tools-profile.ps1"
$managedBashTarget = Join-Path $managedRoot "bash\dev-tools.bash"
$agentTemplateSource = Join-Path $scriptDir "agent-tools.md"
$agentClaudeTemplateSource = Join-Path $scriptDir "agent-tools-claude.md"
$codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE ".codex" }
$claudeSettingsPermissionsSource = Join-Path $repoManagedConfigDir "claude\settings-permissions.json"

function Get-MiseConfigDir {
    return Join-Path $env:USERPROFILE ".config\mise"
}

Write-Host "`n---------------------------------------------" -ForegroundColor DarkGray
Write-Host " AI Developer Environment Setup" -ForegroundColor Cyan
Write-Host "---------------------------------------------`n" -ForegroundColor DarkGray
Write-Host " This script will make the following changes to your machine:`n" -ForegroundColor White
Write-Host " INSTALL (via winget, if not already present)" -ForegroundColor Yellow
Write-Host "   * mise  -- tool version manager that installs everything below" -ForegroundColor White
Write-Host ""
Write-Host " INSTALL TOOLS (from this repo's mise.toml)" -ForegroundColor Yellow
Write-Host "   * ripgrep, fd       -- fast file and content search" -ForegroundColor White
Write-Host "   * jq, yq, mlr       -- JSON, YAML, and CSV processors" -ForegroundColor White
Write-Host "   * gh                -- GitHub CLI" -ForegroundColor White
Write-Host "   * sqlcmd            -- SQL Server / Azure SQL query runner" -ForegroundColor White
Write-Host "   * ast-grep          -- structural code search and replace" -ForegroundColor White
Write-Host "   * shellcheck        -- shell script linting" -ForegroundColor White
Write-Host "   * delta             -- syntax-highlighted diff viewer" -ForegroundColor White
Write-Host "   * fzf               -- fuzzy finder" -ForegroundColor White
Write-Host ""
Write-Host " CONFIGURE" -ForegroundColor Yellow
Write-Host "   * Global mise      -> install repo-owned fragment in ~\.config\mise\conf.d" -ForegroundColor White
Write-Host "   * MISE_DATA_DIR     -> $miseDataDir (endpoint protection allows binaries there)" -ForegroundColor White
Write-Host "   * User PATH         -- add mise shims so tools work in all apps" -ForegroundColor White
Write-Host "   * Git global config -- set delta defaults only when unset" -ForegroundColor White
Write-Host "   * Managed snippets  -> %USERPROFILE%\\.ai-dev-setup" -ForegroundColor White
Write-Host "   * PowerShell / bash -- add one include block that sources those snippets" -ForegroundColor White
Write-Host "   * Claude skills     -> ~/.claude/skills/ (fork-pr, ado-ticket)" -ForegroundColor White
if ($InstallAgentTemplates) {
    Write-Host "   * Agent templates   -- manage ~/.claude/CLAUDE.md and ~/.codex/AGENTS.md" -ForegroundColor White
    Write-Host "   * Claude settings   -- merge allow/deny rules into ~/.claude/settings.json (denies grep/find and secret-file reads; adds read-only allows)" -ForegroundColor White
} else {
    Write-Host "   * Agent templates   -- no global agent files will be modified" -ForegroundColor White
}
Write-Host ""
Write-Host " INSTALL PowerShell modules (CurrentUser scope)" -ForegroundColor Yellow
Write-Host "   * PSReadLine        -- improved PowerShell editing experience" -ForegroundColor White
Write-Host "   * Terminal-Icons    -- file type icons in terminal listings" -ForegroundColor White
Write-Host ""
Write-Host " This script does not overwrite ~\.config\mise\config.toml; it manages a separate fragment file.`n" -ForegroundColor DarkGray
Write-Host "---------------------------------------------`n" -ForegroundColor DarkGray

if (-not $Yes) {
    $confirmation = Read-Host " Proceed? [Y/n]"
    if ($confirmation -ne "" -and $confirmation -notmatch "^[Yy]") {
        Write-Host "`n Aborted.`n" -ForegroundColor Yellow
        exit 0
    }
}

if (Test-CommandAvailable -Name "mise") {
    mise trust (Join-Path $scriptDir "mise.toml") 2>&1 | Out-Null
}

Write-Step "Installing mise"

if (-not (Test-CommandAvailable -Name "winget")) {
    Write-Fail "winget not found. Install App Installer from Microsoft and re-run this script."
} elseif (Test-CommandAvailable -Name "mise") {
    Write-Skip "mise already installed"
} else {
    $output = winget install jdx.mise --scope user --accept-source-agreements --accept-package-agreements --disable-interactivity 2>&1
    $env:PATH = [System.Environment]::GetEnvironmentVariable("PATH", "Machine") + ";" + [System.Environment]::GetEnvironmentVariable("PATH", "User")
    if ($LASTEXITCODE -eq 0 -or (Test-CommandAvailable -Name "mise")) {
        Write-Ok "mise installed"
    } else {
        Write-Fail "mise install failed (exit code $LASTEXITCODE)"
        $output | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object {
            Write-Host "       $_" -ForegroundColor DarkGray
        }
    }
}

Write-Step "Installing tools from this repo's mise.toml"

if (-not (Test-CommandAvailable -Name "mise")) {
    Write-Skip "mise not found -- skipping tool installation"
} else {
    # Endpoint protection blocks binaries under %LOCALAPPDATA%\mise and allows them under C:\GitHub,
    # so mise keeps installs and shims next to this repo.
    if ([System.Environment]::GetEnvironmentVariable("MISE_DATA_DIR", "User") -eq $miseDataDir) {
        Write-Skip "MISE_DATA_DIR already set"
    } else {
        [System.Environment]::SetEnvironmentVariable("MISE_DATA_DIR", $miseDataDir, "User")
        Write-Ok "MISE_DATA_DIR = $miseDataDir"
    }
    $env:MISE_DATA_DIR = $miseDataDir

    $managedMiseFragmentTarget = Join-Path (Get-MiseConfigDir) "conf.d\$miseManagedFragmentName"
    Install-ManagedFile -Source $managedMiseFragmentSource -Destination $managedMiseFragmentTarget
    mise trust $managedMiseFragmentTarget 2>&1 | Out-Null

    Push-Location $scriptDir
    try {
        mise trust (Join-Path $scriptDir "mise.toml") 2>&1 | Out-Null
        $output = mise install 2>&1
    } finally {
        Pop-Location
    }
    if ($LASTEXITCODE -eq 0) {
        Write-Ok "mise tools installed from repo manifest"
    } else {
        Write-Fail "mise install failed"
        $output | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | ForEach-Object {
            Write-Host "       $_" -ForegroundColor DarkGray
        }
    }

    $shimsDir = Join-Path $miseDataDir "shims"
    $currentPath = [System.Environment]::GetEnvironmentVariable("PATH", "User")
    $pathParts = @($currentPath -split ";" | Where-Object { $_ -and $_.Trim() -ne "" })
    if ($pathParts -contains $shimsDir) {
        Write-Skip "mise shims already on User PATH"
    } else {
        [System.Environment]::SetEnvironmentVariable("PATH", "$shimsDir;$currentPath", "User")
        Write-Ok "mise shims added to User PATH ($shimsDir)"
    }

    # Also prepend shims to the current process PATH so subsequent steps can find tools
    # that were just installed by mise without requiring a new terminal session.
    if ($env:PATH -notlike "*$shimsDir*") {
        $env:PATH = "$shimsDir;$env:PATH"
    }
}

Write-Step "Verifying installed tools"

if (-not (Test-CommandAvailable -Name "mise")) {
    Write-Skip "mise not found -- skipping tool verification"
} else {
    # Run each binary once. This catches tools mise did not activate and binaries that
    # endpoint protection blocks ("Access is denied").
    $toolChecks = @(
        @{ Name = "rg";       Args = "--version" }, @{ Name = "fd";         Args = "--version" }
        @{ Name = "jq";       Args = "--version" }, @{ Name = "yq";         Args = "--version" }
        @{ Name = "mlr";      Args = "--version" }, @{ Name = "gh";         Args = "--version" }
        @{ Name = "ast-grep"; Args = "--version" }, @{ Name = "shellcheck"; Args = "--version" }
        @{ Name = "delta";    Args = "--version" }, @{ Name = "fzf";        Args = "--version" }
        @{ Name = "sqlcmd";   Args = "-?" }
    )
    $badTools = @()
    # Run from the home directory so the repo's own mise.toml cannot mask a global fragment that mise does not read.
    Push-Location $env:USERPROFILE
    try {
        foreach ($check in $toolChecks) {
            $whichOutput = @(mise which $check.Name 2>$null)
            $toolPath = if ($whichOutput.Count -gt 0) { "$($whichOutput[0])" } else { "" }
            if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($toolPath)) {
                $badTools += "$($check.Name) (not active in mise)"
                continue
            }
            try {
                & $toolPath $check.Args *> $null
                if ($LASTEXITCODE -ne 0) { $badTools += "$($check.Name) (exit code $LASTEXITCODE)" }
            } catch {
                $badTools += "$($check.Name) (blocked or not runnable: $($_.Exception.Message))"
            }
        }
    } finally {
        Pop-Location
    }

    if ($badTools.Count -eq 0) {
        Write-Skip "all $($toolChecks.Count) tools run"
    } else {
        foreach ($bad in $badTools) { Write-Warn "tool check failed: $bad" }
        Write-Host "       If a binary is blocked, ask your endpoint-protection admin to allow the mise install folder." -ForegroundColor DarkGray
    }
}

Write-Step "Configuring git to use delta for diffs"

$hasGit = Test-CommandAvailable -Name "git"
$hasDelta = Test-CommandAvailable -Name "delta"

if (-not $hasGit) {
    Write-Skip "git not found in PATH -- skipping git config"
} elseif (-not $hasDelta) {
    Write-Skip "delta not found in PATH -- skipping git config"
} else {
    $gitSettings = @(
        [pscustomobject]@{ Key = "core.pager";             Value = "delta" }
        [pscustomobject]@{ Key = "interactive.diffFilter"; Value = "delta --color-only" }
        [pscustomobject]@{ Key = "delta.navigate";         Value = "true" }
        [pscustomobject]@{ Key = "delta.side-by-side";     Value = "true" }
        [pscustomobject]@{ Key = "merge.conflictstyle";    Value = "diff3" }
        [pscustomobject]@{ Key = "diff.colorMoved";        Value = "default" }
    )

    foreach ($setting in $gitSettings) {
        Set-GitConfigIfUnset -Key $setting.Key -Value $setting.Value
    }
}

Write-Step "Installing PowerShell modules"

if (Test-ModuleInstallPrerequisites) {
    foreach ($moduleName in @("PSReadLine", "Terminal-Icons")) {
        Install-RequiredModule -Name $moduleName
    }
} else {
    Write-Warn "Skipping PowerShell module installation until prerequisites are available"
}

Write-Step "Installing managed shell snippets"
Install-ManagedFile -Source $managedPowerShellSource -Destination $managedPowerShellTarget
Install-ManagedFile -Source $managedBashSource -Destination $managedBashTarget

Write-Step "Configuring PowerShell profiles"

$policy = Get-CurrentUserExecutionPolicy
if ($null -eq $policy) {
    Write-Skip "ExecutionPolicy check skipped for this PowerShell session"
} elseif ($policy -eq "Restricted" -or $policy -eq "Undefined") {
    Write-Warn "CurrentUser execution policy is '$policy' -- profile scripts will not load automatically."
    Write-Host "       Run this once in a PowerShell terminal if you want profile scripts enabled:" -ForegroundColor DarkGray
    Write-Host "       Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope CurrentUser" -ForegroundColor DarkGray
} else {
    Write-Skip "ExecutionPolicy already allows profile scripts ($policy)"
}

$psIncludeBlock = @"
# >>> ai-dev-setup: include >>>
`$aiDevSetupProfile = Join-Path `$HOME ".ai-dev-setup\powershell\dev-tools-profile.ps1"
if (Test-Path -LiteralPath `$aiDevSetupProfile) {
    . `$aiDevSetupProfile
}
# <<< ai-dev-setup: include <<<
"@

$psHosts = @(
    [pscustomobject]@{ Name = "PowerShell 5"; Exe = "powershell.exe" }
    [pscustomobject]@{ Name = "PowerShell 7"; Exe = "pwsh.exe" }
)

foreach ($psHost in $psHosts) {
    if (-not (Test-CommandAvailable -Name $psHost.Exe)) {
        Write-Skip "$($psHost.Name) not found"
        continue
    }

    $profilePath = & $psHost.Exe -NoProfile -Command '$PROFILE'
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($profilePath)) {
        Write-Fail "$($psHost.Name) profile path lookup failed"
        continue
    }

    $profilePath = $profilePath.Trim()
    $profileResult = Add-NamedBlockIfMissing -File $profilePath -Marker ">>> ai-dev-setup: include >>>" -Content $psIncludeBlock
    switch ($profileResult) {
        "inserted"  { Write-Ok "$($psHost.Name) include block added" }
        "unchanged" { Write-Skip "$($psHost.Name) include block already configured" }
        default     { Write-Skip "$($psHost.Name) include block skipped" }
    }
}

Write-Step "Configuring bash (.bashrc)"

$bashrc = Join-Path $env:USERPROFILE ".bashrc"
$bashIncludeBlock = @"
# >>> ai-dev-setup: include >>>
if [ -f "`$HOME/.ai-dev-setup/bash/dev-tools.bash" ]; then
    . "`$HOME/.ai-dev-setup/bash/dev-tools.bash"
fi
# <<< ai-dev-setup: include <<<
"@

$bashResult = Add-NamedBlockIfMissing -File $bashrc -Marker ">>> ai-dev-setup: include >>>" -Content $bashIncludeBlock
switch ($bashResult) {
    "inserted"  { Write-Ok "bash include block added" }
    "unchanged" { Write-Skip "bash include block already configured" }
    default     { Write-Skip "bash include block skipped" }
}

Write-Step "Handling agent templates"

if (-not $InstallAgentTemplates) {
    Write-Skip "agent templates not requested"
    Write-Host "       Use agent-tools-claude.md for ~/.claude/CLAUDE.md and agent-tools.md for ~/.codex/AGENTS.md" -ForegroundColor DarkGray
} elseif (-not (Test-Path -LiteralPath $agentTemplateSource)) {
    Write-Fail "agent-tools.md not found at $agentTemplateSource"
} elseif (-not (Test-Path -LiteralPath $agentClaudeTemplateSource)) {
    Write-Fail "agent-tools-claude.md not found at $agentClaudeTemplateSource"
} else {
    $agentTargets = @(
        [pscustomobject]@{ Path = (Join-Path $env:USERPROFILE ".claude\CLAUDE.md"); Label = "Claude template"; Source = $agentClaudeTemplateSource }
        [pscustomobject]@{ Path = (Join-Path $codexHome "AGENTS.md"); Label = "Codex template"; Source = $agentTemplateSource }
    )

    foreach ($target in $agentTargets) {
        $agentTemplateContent = (Get-TextFileState -Path $target.Source).Content
        $managedBlock = @"
<!-- >>> ai-dev-setup: agent-tools >>> -->
$agentTemplateContent
<!-- <<< ai-dev-setup: agent-tools <<< -->
"@

        $result = Set-NamedBlock -File $target.Path -StartMarker "<!-- >>> ai-dev-setup: agent-tools >>> -->" -EndMarker "<!-- <<< ai-dev-setup: agent-tools <<< -->" -Content $managedBlock
        switch ($result) {
            "inserted" { Write-Ok "$($target.Label) managed block added to $($target.Path)" }
            "updated"  { Write-Ok "$($target.Label) managed block updated in $($target.Path)" }
            "unchanged" { Write-Skip "$($target.Label) managed block already current" }
            default    { Write-Skip "$($target.Label) managed block skipped" }
        }
    }

    if (Test-Path -LiteralPath (Join-Path $codexHome "AGENTS.override.md")) {
        Write-Warn "Codex reads AGENTS.override.md before AGENTS.md; the managed block in $codexHome\AGENTS.md is ignored while that file exists"
    }

    Write-Skip "Cursor: copy the contents of agent-tools.md into Settings -> Rules for AI if desired"

    $claudeSettingsPath = Join-Path $env:USERPROFILE ".claude\settings.json"
    Merge-ClaudeSettingsPermissions -SettingsPath $claudeSettingsPath -FragmentPath $claudeSettingsPermissionsSource
}

Write-Step "Installing Claude skills"

$skillSourceDir = Join-Path $scriptDir "managed-config\claude\skills"
$skillDestDir = Join-Path $env:USERPROFILE ".claude\skills"

if (-not (Test-Path -LiteralPath $skillSourceDir)) {
    Write-Skip "no skills found at $skillSourceDir"
} else {
    $skillDirs = @(Get-ChildItem -LiteralPath $skillSourceDir -Directory)
    foreach ($skillDir in $skillDirs) {
        foreach ($file in Get-ChildItem -LiteralPath $skillDir.FullName -File -Recurse) {
            $relative = $file.FullName.Substring($skillSourceDir.Length).TrimStart("\")
            Install-ManagedFile -Source $file.FullName -Destination (Join-Path $skillDestDir $relative)
        }
    }
}

Write-Host "`n---------------------------------------------" -ForegroundColor DarkGray
if ($script:HadFailures) {
    Write-Host " Setup completed with failures." -ForegroundColor Red
} elseif ($script:HadWarnings) {
    Write-Host " Setup completed with warnings." -ForegroundColor Yellow
} else {
    Write-Host " Setup complete." -ForegroundColor Cyan
}
Write-Host " Open a new terminal window for all changes to take effect." -ForegroundColor Yellow
Write-Host " Run 'gh auth login' if you haven't authenticated with GitHub." -ForegroundColor Yellow
Write-Host " Managed shell files live under %USERPROFILE%\\.ai-dev-setup." -ForegroundColor Yellow
Write-Host "---------------------------------------------`n" -ForegroundColor DarkGray
