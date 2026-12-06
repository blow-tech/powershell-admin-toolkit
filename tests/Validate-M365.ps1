$ErrorActionPreference = 'Stop'
$kit = Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/M365_Reporting'
$tenant = [guid]::NewGuid()
$global:FixtureTenant = $tenant
$global:FixtureScopes = @('Directory.Read.All')
$global:FixtureFailGroups = $false
$global:FixtureExoCount = 1
function Get-MgContext { @{TenantId=$global:FixtureTenant; Scopes=$global:FixtureScopes} }
function Import-Module { param($Name) if ($Name -ne 'Microsoft.Graph.Authentication') { throw 'Unexpected module' } }
function Invoke-MgGraphRequest {
    param($Method, $Uri)
    if ($global:FixtureFailGroups -and $Uri -match '/groups') { throw 'Fixture directory read failed' }
    if ($Uri -match '/users') { return @{value=@(@{id='fixture'; displayName='Fixture User'; assignedLicenses=@()})} }
    return @{value=@()}
}
function Get-ConnectionInformation {
    for ($i=0; $i -lt $global:FixtureExoCount; $i++) {
        [pscustomobject]@{State='Connected'; TenantID=$global:FixtureTenant; ModulePrefix=''; IsEopSession=$false}
    }
}
function Get-EXOMailbox { @() }
function Assert($ok, $message) { if (-not $ok) { throw $message } }
function ExpectFailure([scriptblock]$Action, [string]$Pattern) {
    try { & $Action } catch { if ($_.Exception.Message -match $Pattern) { return }; throw }
    throw "Expected failure matching $Pattern"
}
$parent = Join-Path ([IO.Path]::GetTempPath()) ('m365-fixture-' + [guid]::NewGuid())
$null = New-Item -Path $parent -ItemType Directory
$graph = Join-Path $kit 'Export-GraphInventory.ps1'
$exchange = Join-Path $kit 'Export-ExchangeInventory.ps1'
$entra = Join-Path $kit 'Export-EntraLastSignIn.ps1'
$csv = Join-Path $parent 'signin.csv'
try {
    ExpectFailure { & $graph -ExpectedTenantId ([guid]::NewGuid()) -OutputFolder $parent } 'ExpectedTenantId'
    ExpectFailure { & $entra -ExpectedTenantId $tenant -OutputPath $csv } 'AuditLog.Read.All'
    $global:FixtureExoCount = 2
    ExpectFailure { & $exchange -ExpectedTenantId $tenant -OutputFolder $parent } 'session'
    $global:FixtureExoCount = 1
    $global:FixtureFailGroups = $true
    ExpectFailure { & $graph -ExpectedTenantId $tenant -OutputFolder $parent } 'Fixture directory'
    $global:FixtureFailGroups = $false
    & $graph -ExpectedTenantId $tenant -OutputFolder $parent -PreviewOnly | Out-Null
    Assert (@(Get-ChildItem -LiteralPath $parent -Force).Count -eq 0) 'Failed and preview runs must leave the output empty'
    & $graph -ExpectedTenantId $tenant -OutputFolder $parent
    & $exchange -ExpectedTenantId $tenant -OutputFolder $parent
    foreach ($source in 'Graph','Exchange') {
        $dir = Get-ChildItem -LiteralPath $parent -Filter "$source-*"
        $manifest = Get-Content -LiteralPath (Join-Path $dir.FullName 'complete.json') -Raw | ConvertFrom-Json
        $expectedCount = if ($source -eq 'Graph') { 6 } else { 5 }
        Assert ($manifest.TenantId -eq $tenant -and $manifest.Files.Count -eq $expectedCount) 'Invalid completion manifest'
        foreach ($file in $manifest.Files) {
            $rows = @(Import-Csv -LiteralPath (Join-Path $dir.FullName $file.File))
            if ($file.Rows) { Assert ($rows.Count -eq $file.Rows) 'Invalid row count' }
            else { Assert ($rows[0].ReportStatus -eq 'Empty') 'Missing empty-report marker' }
        }
    }
    $global:FixtureScopes += 'AuditLog.Read.All'
    & $entra -ExpectedTenantId $tenant -OutputPath $csv
    $hash = (Get-FileHash -LiteralPath $csv).Hash
    ExpectFailure { & $entra -ExpectedTenantId $tenant -OutputPath $csv } 'already exists'
    Assert ((Get-FileHash -LiteralPath $csv).Hash -eq $hash) 'Existing report was modified'
    Write-Output 'PASS M365 entry points, tenant and scope checks, failure cleanup, manifests, preview and no-overwrite.'
} finally {
    Remove-Item -LiteralPath $parent -Recurse -Force
}
