# Repo-managed PowerShell snippet for ai-dev-setup.
# PowerShell profiles source this file from the repo via a single include block.

# Windows PowerShell 5.1 gains nothing here: mise activation needs PowerShell 7 for directory
# hooks, mise shims already supply the tools, and endpoint protection blocks its Terminal-Icons copy.
if ($PSVersionTable.PSVersion.Major -lt 7) { return }

if (Get-Command mise -ErrorAction SilentlyContinue) {
    (& mise activate pwsh) | Out-String | Invoke-Expression
}

if (Get-Module -ListAvailable -Name Terminal-Icons) {
    Import-Module Terminal-Icons
}
