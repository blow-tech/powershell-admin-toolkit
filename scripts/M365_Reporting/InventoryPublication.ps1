function Export-VerifiedCsv([string]$Path,[object[]]$Rows) {
    $fullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    $parent = [IO.Path]::GetDirectoryName($fullPath)
    if (-not [IO.Directory]::Exists($parent)) { throw 'Provide an existing protected output directory.' }
    if ([IO.File]::Exists($fullPath)) { throw "Report already exists: $fullPath" }
    $temp = [IO.Path]::Combine($parent, ([guid]::NewGuid().ToString() + '.tmp'))
    try {
        if ($Rows.Count -eq 0) {
            # Explicit empty-report marker, not a fabricated inventory record.
            [IO.File]::WriteAllText($temp, "ReportStatus,RowCount`r`nEmpty,0`r`n")
        } else {
            $Rows | Export-Csv -LiteralPath $temp -NoTypeInformation -Encoding UTF8 -ErrorAction Stop
            if (@(Import-Csv -LiteralPath $temp -ErrorAction Stop).Count -ne $Rows.Count) { throw 'CSV row count mismatch.' }
        }
        [IO.File]::Move($temp, $fullPath)
    } finally {
        if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) }
    }
}


function Save-Result([string]$Name, [object[]]$Rows) {
    if ($PreviewOnly) {
        Write-Host "Preview of $Name ($($Rows.Count) rows)"
        $Rows | Select-Object -First 5 | Format-Table -AutoSize
        return
    }
    Assert-ExpectedTenant
    Export-VerifiedCsv -Path (Join-Path $destination ($Name + '.csv')) -Rows $Rows
    $files.Add([pscustomobject]@{File = $Name + '.csv'; Rows = $Rows.Count})
}

function Invoke-InventoryExport([string]$Source, [scriptblock]$Collect) {
    $files = New-Object 'System.Collections.Generic.List[object]'
    $destination = $OutputFolder
    $stage = $null
    try {
        if ($Report -eq 'All' -and -not $PreviewOnly) {
            $parent = (Get-Item -LiteralPath $OutputFolder -ErrorAction Stop).FullName
            $run = $Source + '-' + [guid]::NewGuid().ToString('N')
            $final = Join-Path $parent $run
            $destination = Join-Path $parent ('.' + $run + '.partial')
            $stage = (New-Item -ItemType Directory -Path $destination -ErrorAction Stop).FullName
        }
        & $Collect
        if ($stage) {
            Assert-ExpectedTenant
            $manifest = [ordered]@{
                TenantId = $ExpectedTenantId.ToString()
                Source = $Source
                CompletedUtc = [DateTime]::UtcNow.ToString('o')
                Files = $files.ToArray()
            }
            [IO.File]::WriteAllText((Join-Path $stage 'complete.json'), ($manifest | ConvertTo-Json -Depth 4))
            [IO.Directory]::Move($stage, $final)
            $stage = $null
            Write-Host "Completed inventory: $final"
        } elseif (-not $PreviewOnly) {
            Write-Host "Published $($files[0].File) in $destination"
        }
    } finally {
        if ($stage -and [IO.Directory]::Exists($stage)) {
            [IO.Directory]::Delete($stage, $true)
        }
    }
}
