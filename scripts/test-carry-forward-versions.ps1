[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'combined-pack-support.ps1')
$tokens = $null; $errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot 'build-texture-packs.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Builder syntax errors.' }
foreach ($statement in $ast.EndBlock.Statements) {
    if ($statement -is [Management.Automation.Language.FunctionDefinitionAst]) { Invoke-Expression $statement.Extent.Text }
}

$fixture = Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('carry-forward-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path (Join-Path $fixture 'assets/moda/models/block'), (Join-Path $fixture 'assets/modb'), (Join-Path $fixture 'assets/plain'), (Join-Path $fixture 'variants') -Force | Out-Null
try {
    foreach ($file in @('assets/moda/models/block/old.json', 'assets/moda/models/block/kept.json', 'assets/moda/models/block/new.json',
            'assets/modb/a.json', 'assets/plain/p.json', 'variants/kept-26.1.json')) {
        Set-Content -LiteralPath (Join-Path $fixture $file) -Value '{}'
    }
    $config = @{
        PackBuildConfigFile = 'pack.build.psd1'; CanonicalAssetsFolder = 'assets'; AutoSortFolder = 'drop'; AutoSortMappings = @()
        Versions = @(@{ Id = '1.17' }, @{ Id = '26.1' }, @{ Id = '26.2' }, @{ Id = '26.3' }, @{ Id = '26.4' })
    }
    $rules = @{
        FileRules = @(
            @{ Path = 'assets/moda/models/block/old.json'; Versions = @('1.17') }                  # block the mod dropped
            @{ Path = 'assets/moda/models/block/kept.json'; Versions = @('1.17', '26.1') }
            @{ Path = 'assets/moda/models/block/new.json'; Versions = @('26.1') }
            @{ Path = 'assets/modb/'; Versions = @('26.3'); MaxVersion = '26.3' }                  # explicit cap stops carrying
            @{ Path = 'assets/plain/p.json'; MinVersion = '1.17' }                                # no version list: unchanged
        )
        FileVariants = @(@{ Path = 'assets/moda/models/block/kept.json'; SourcePath = 'variants/kept-26.1.json'; Versions = @('26.1') })
    }
    $rules | ConvertTo-Json -Depth 10 | Set-Content (Join-Path $fixture 'variants/rules.json')
    $directory = Get-Item $fixture

    function Get-Selection([string]$VersionId, [bool]$Carry) {
        $flag = if ($Carry) { '$true' } else { '$false' }
        Set-Content (Join-Path $fixture 'pack.build.psd1') "@{ FileOptionsPath = 'variants/rules.json'; CarryForwardVersions = $flag }"
        $versionConfig = @($config.Versions | Where-Object { $_.Id -eq $VersionId })[0]
        $files = @(Get-PackInputFiles -PackDirectory $directory -Config $config -VersionConfig $versionConfig)
        $table = @{}
        foreach ($file in $files) { $table[[string]$file.VirtualPath] = [IO.Path]::GetFileName([string]$file.SourcePath) }
        return $table
    }
    function Assert-Selection($Actual, [string[]]$Expected, [string]$Message) {
        $actualText = (@($Actual.Keys | Sort-Object) -join ',')
        $expectedText = (@($Expected | Sort-Object) -join ',')
        if ($actualText -ne $expectedText) { throw "$Message`nExpected: $expectedText`nActual:   $actualText" }
    }

    # Without the option, behaviour is exactly the explicit lists.
    Assert-Selection (Get-Selection '26.2' $false) @('assets/plain/p.json') 'Disabled carry-forward must keep explicit lists.'
    Assert-Selection (Get-Selection '26.1' $false) @('assets/moda/models/block/kept.json', 'assets/moda/models/block/new.json', 'assets/plain/p.json') 'Listed versions changed.'

    # Listed versions are unchanged by the option.
    Assert-Selection (Get-Selection '1.17' $true) @('assets/moda/models/block/old.json', 'assets/moda/models/block/kept.json', 'assets/plain/p.json') 'Carry-forward changed an exactly listed version.'
    $listed = Get-Selection '26.1' $true
    Assert-Selection $listed @('assets/moda/models/block/kept.json', 'assets/moda/models/block/new.json', 'assets/plain/p.json') 'Carry-forward changed an exactly listed version.'
    if ($listed['assets/moda/models/block/kept.json'] -ne 'kept-26.1.json') { throw 'Listed variant was not applied.' }

    # Newer versions keep the mod's newest assets and its newest variants; dropped blocks stay dropped.
    foreach ($newer in @('26.2')) {
        $selection = Get-Selection $newer $true
        Assert-Selection $selection @('assets/moda/models/block/kept.json', 'assets/moda/models/block/new.json', 'assets/plain/p.json') "Mod assets did not carry into $newer."
        if ($selection['assets/moda/models/block/kept.json'] -ne 'kept-26.1.json') { throw "Newest variant did not carry into $newer." }
    }
    # A mod first listed for 26.3 appears from 26.3, is not backported, and an explicit MaxVersion cap still applies.
    Assert-Selection (Get-Selection '26.3' $true) @('assets/moda/models/block/kept.json', 'assets/moda/models/block/new.json', 'assets/modb/a.json', 'assets/plain/p.json') 'Newly listed mod missing from its own version.'
    Assert-Selection (Get-Selection '26.4' $true) @('assets/moda/models/block/kept.json', 'assets/moda/models/block/new.json', 'assets/plain/p.json') 'MaxVersion cap did not stop carry-forward.'
    Write-Output 'Passed carry-forward of mod assets, variants, dropped blocks, caps and disabled behaviour.'
}
finally {
    if (Test-Path -LiteralPath $fixture) { Remove-Item -LiteralPath $fixture -Recurse -Force }
}
