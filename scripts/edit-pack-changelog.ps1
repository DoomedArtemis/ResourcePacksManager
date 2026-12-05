[CmdletBinding()]
param(
    [string]$Pack,
    [string]$ReleaseVersion,
    [string]$ChangelogFile,
    [ValidateSet('add', 'append', 'replace')][string]$Mode,
    [switch]$Remove,
    [switch]$Yes,
    [string]$ConfigPath = 'config/texture-pack.build.psd1'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'combined-pack-support.ps1')
. (Join-Path $PSScriptRoot 'pack-changelog.ps1')

$tokens = $null
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'build-texture-packs.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Build script has syntax errors.' }
foreach ($node in $ast.EndBlock.Statements) {
    if ($node -is [Management.Automation.Language.FunctionDefinitionAst]) { Invoke-Expression $node.Extent.Text }
}

$repoRoot = Split-Path $PSScriptRoot -Parent
$config = Import-PowerShellDataFile -Path (Resolve-FullPath -BasePath $repoRoot -Path $ConfigPath)
if (-not $Pack) {
    Get-PackDirectories -RepoRoot $repoRoot -Config $config | ForEach-Object { Write-Host "  $($_.Name)" }
    $Pack = (Read-Host 'Pack folder name').Trim()
    if (-not $Pack) { return }
}
$directory = Get-PackDirectories -RepoRoot $repoRoot -Config $config -RequestedPackNames @($Pack)
$path = Get-PackChangelogPath $directory.FullName
$exists = Test-Path -LiteralPath $path -PathType Leaf
$original = if ($exists) { [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) } else { '' }
$sections = @(Get-PackChangelogSections $original $path)
if (-not $ReleaseVersion) {
    $known = @($sections | Where-Object Release -INE 'Unreleased' | Select-Object -ExpandProperty Release)
    if ($known.Count) { Write-Host "Changelog releases for ${Pack}: $($known -join ', ')" }
    $ReleaseVersion = (Read-Host 'Pack release version (for example, 1.0.0)').Trim()
    if (-not $ReleaseVersion) { return }
}
if ($ReleaseVersion -cnotmatch '^[0-9][a-zA-Z0-9.+_-]*$') { throw 'Enter a specific pack release version.' }
$section = $sections | Where-Object Release -CEQ $ReleaseVersion
$previous = if ($section) { $original.Substring($section.BodyStart, $section.End - $section.BodyStart).Trim([char[]]"`r`n") } else { '' }

if ($Remove) {
    if (-not $section) { throw "No ## $ReleaseVersion section in $path." }
    if ($previous) { Write-Host $previous }
    if (-not $Yes -and (Read-Host "Remove the $Pack $ReleaseVersion section? [y/N]") -ine 'y') { return }
    $null = Remove-PackReleaseChangelog -Directory $directory.FullName -Release $ReleaseVersion -ExpectedText $original
    Write-Host "Removed $Pack $ReleaseVersion from $path."
    return
}

if (-not $Mode) {
    $Mode = 'add'
    if ($previous) {
        Write-Host $previous
        $Mode = (Read-Host 'Existing notes found. Enter append or replace, or press Enter to cancel').Trim()
        if (-not $Mode) { return }
        if ($Mode -notin @('append', 'replace')) { throw 'Choose append or replace.' }
    }
}
if ($ChangelogFile) {
    $notes = Get-Content -LiteralPath $ChangelogFile -Raw -Encoding UTF8
} else {
    . (Join-Path $PSScriptRoot 'changelog-editor.ps1')
    $notes = Show-ChangelogNotesEditor $Pack $ReleaseVersion
    if ($null -eq $notes) { return }
}
if ((Test-Path -LiteralPath $path -PathType Leaf) -ne $exists -or
    ($exists -and [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8) -cne $original)) {
    throw 'The changelog changed while editing. Run Add Changelog again.'
}
$null = Set-PackReleaseChangelog -Directory $directory.FullName -Release $ReleaseVersion -Notes $notes -Mode $Mode -DisplayName (Convert-ToPackDisplayName $Pack)
Write-Host "Saved $Pack $ReleaseVersion changelog to $path."
