[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'combined-pack-support.ps1')
$repoRoot = Split-Path $PSScriptRoot -Parent
$config = Import-PowerShellDataFile (Join-Path $repoRoot 'config/texture-pack.build.psd1')
$config.Versions = (Import-PowerShellDataFile (Join-Path $repoRoot $config.VersionMatrixPath)).Versions
$order = @{}
for ($i = 0; $i -lt $config.Versions.Count; $i++) { $order[[string]$config.Versions[$i].Id] = $i }
function Get-Version([string]$Id) { return @($config.Versions | Where-Object { $_.Id -eq $Id })[0] }

foreach ($scriptName in @('publish-modrinth.ps1', 'publish-curseforge.ps1')) {
    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $scriptName), [ref]$tokens, [ref]$errors)
    if ($errors.Count) { throw "Syntax errors in $scriptName" }
    foreach ($node in $ast.EndBlock.Statements) {
        if ($node -is [Management.Automation.Language.FunctionDefinitionAst]) { Invoke-Expression $node.Extent.Text }
    }
    $platform = if ($scriptName -eq 'publish-modrinth.ps1') { 'Modrinth' } else { 'CurseForge' }
    $resolver = "Get-$($platform)Dependencies"
    $ids = if ($platform -eq 'Modrinth') { @('Ab12Cd34', 'Zz12Cd34', 'Qq12Cd34') } else { @('111', '222', '333') }
    $extra = if ($platform -eq 'CurseForge') { @(@{ Slug = 'a' }, @{ Slug = 'b' }, @{ Slug = 'c' }) } else { @(@{}, @{}, @{}) }
    $dependencies = @(
        @{ ProjectId = $ids[0] } + $extra[0] + @{ Versions = @('1.20.1', '1.21.1') }
        @{ ProjectId = $ids[1] } + $extra[1] + @{ Versions = @('1.20.1', '1.21.1'); MaxVersion = '26.1' }
        @{ ProjectId = $ids[2] } + $extra[2] + @{ Versions = @('1.20.1'); ExcludeVersions = @('1.21.1') }
    )
    function Get-Relations([string]$VersionId, [bool]$Carry) {
        @(& $resolver -Dependencies $dependencies -PackName 'fixture' -VersionConfig (Get-Version $VersionId) -VersionOrder $order -CarryForward:$Carry)
    }
    function Get-Count([string]$VersionId, [bool]$Carry) { return @(Get-Relations $VersionId $Carry).Count }

    if ((Get-Count '26.4' $false) -ne 0) { throw "$platform listed versions changed without carry-forward." }
    if ((Get-Count '1.13' $true) -ne 0) { throw "$platform carried a dependency backwards." }
    if ((Get-Count '1.20.1' $true) -ne 3) { throw "$platform changed an exactly listed version." }
    if ((Get-Count '1.21.1' $true) -ne 2) { throw "$platform ExcludeVersions did not apply to the real version." }
    if ((Get-Count '1.20.2' $true) -ne 3) { throw "$platform did not carry into an unlisted version." }
    if ((Get-Count '26.1' $true) -ne 3) { throw "$platform did not carry up to the cap." }
    if ((Get-Count '26.2' $true) -ne 2) { throw "$platform MaxVersion did not stop carrying." }
    if ((Get-Count '26.4' $true) -ne 2) { throw "$platform did not carry forward to 26.4." }
    Write-Output "Passed $platform dependency carry-forward, caps, exclusions and backwards isolation."
}

$options = Get-PackBuildOptions -PackDirectory (Get-Item (Join-Path $repoRoot 'resource_packs/alternative_ores')) -Config $config
if (-not $options.CarryForwardVersions) { throw 'alternative_ores must enable CarryForwardVersions.' }
Write-Output 'Passed alternative_ores opt-in.'
