[CmdletBinding()]
param(
    [string[]]$Pack,
    [switch]$All,
    [string[]]$Version,
    [string]$ReleaseVersion,
    [switch]$Publish,
    [switch]$Yes
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($All -and $Pack) { throw 'Use either -All or -Pack, not both.' }
if (-not $All -and -not $Pack) {
    $repoRoot = Split-Path -Path $PSScriptRoot -Parent
    $config = Import-PowerShellDataFile -Path (Join-Path $repoRoot 'config/texture-pack.build.psd1')
    $availablePacks = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot $config.PackRoot) -Directory | Select-Object -ExpandProperty Name)
    $combinedRoot = Join-Path $repoRoot 'artemis_enhanced_visuals'
    if (Test-Path -LiteralPath $combinedRoot -PathType Container) {
        $availablePacks += @(Get-ChildItem -LiteralPath $combinedRoot -File -Filter '*.psd1' | Select-Object -ExpandProperty BaseName)
    }
    Write-Host "Available resource packs: $(($availablePacks | Sort-Object) -join ', ')"
    $Pack = @(Read-Host 'Resource pack names (comma-separated)')
}
if (-not $All) {
    $Pack = @(($Pack -join ',').Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ } | Select-Object -Unique)
    if (-not $Pack) { throw 'No resource pack names entered.' }
}
if (-not $Version) {
    $Version = @(Read-Host 'Minecraft versions (e.g. 26.3, 1.21.4..26.3, or all)')
    if ([string]::IsNullOrWhiteSpace($Version[0])) { throw 'No Minecraft versions entered.' }
}
if (-not $ReleaseVersion) {
    if ($All) { $ReleaseVersion = Read-Host 'Release version for every pack (press Enter to publish each pack''s newest changelog release)' }
    else { $ReleaseVersion = Read-Host 'Release version (e.g. 1.3.0)' }
}
if ([string]::IsNullOrWhiteSpace($ReleaseVersion) -and -not $All) { throw 'No release version entered.' }

$platforms = [ordered]@{
    Modrinth = @{ Script = Join-Path $PSScriptRoot 'publish-modrinth.ps1'; Plan = @{} }
    CurseForge = @{ Script = Join-Path $PSScriptRoot 'publish-curseforge.ps1'; Plan = @{} }
}
$sharedZips = @{}
$selection = @{
    Version = $Version
    SharedZips = $sharedZips
}
# Omitting -Pack makes each publisher select every pack, including Artemis Enhanced Visuals.
if (-not $All) { $selection.Pack = $Pack }
# Without an override each pack publishes the newest release in its own changelog.
if (-not [string]::IsNullOrWhiteSpace($ReleaseVersion)) { $selection.ReleaseVersion = $ReleaseVersion.Trim() }
elseif ($All) { $selection.LatestChangelogRelease = $true }

foreach ($platform in $platforms.Keys) {
    $publisher = $platforms[$platform]
    Write-Host "Preparing $platform upload plan..."
    & $publisher.Script @selection -PublishPlan $publisher.Plan -PrepareOnly -Build:$Publish -Publish:$Publish -PromptForToken:$Publish
}

foreach ($platform in $platforms.Keys) {
    $publisher = $platforms[$platform]
    & $publisher.Script -PublishPlan $publisher.Plan -SharedZips $sharedZips
}

if (-not $Publish) {
    Write-Host 'Dry run complete. No files were uploaded.'
    return
}
if (-not ($platforms.Modrinth.Plan.Items.Count + $platforms.CurseForge.Plan.Items.Count)) { return }
if (-not $Yes -and (Read-Host 'Type PUBLISH to upload the planned files to both platforms') -cne 'PUBLISH') {
    throw 'Publishing cancelled.'
}

$failedPlatforms = @()
foreach ($platform in $platforms.Keys) {
    $publisher = $platforms[$platform]
    try {
        & $publisher.Script -PublishPlan $publisher.Plan -SharedZips $sharedZips -Publish -Yes
    }
    catch {
        Write-Warning "$($platform): $($_.Exception.Message)"
        $failedPlatforms += $platform
    }
}
if ($failedPlatforms) {
    throw "Publishing reported failures on: $($failedPlatforms -join ', ')."
}
