#requires -Version 5.1
<# Read-only Exchange Online reporting. Requires working Connect-ExchangeOnline session.
 .\Export-ExchangeInventory.ps1 -Report All -OutputFolder C:\Report
 .\Export-ExchangeInventory.ps1 -Report FullAccess -PreviewOnly
#>
[CmdletBinding()]
param(
 [Parameter(Mandatory=$true)][ValidateScript({$_ -ne [guid]::Empty})][guid]$ExpectedTenantId,
 [ValidateSet('Mailboxes','FullAccess','SendAs','SendOnBehalf','Forwarding','All')][string]$Report='All',
 [string]$OutputFolder='C:\Report',
 [switch]$PreviewOnly
)
$ErrorActionPreference='Stop'
if (-not (Get-Command Get-EXOMailbox -ErrorAction SilentlyContinue)) { throw 'Connect first using Connect-ExchangeOnline in a supported ExchangeOnlineManagement session.' }
function Assert-ExpectedTenant {
    $sessions = @(Get-ConnectionInformation -ErrorAction Stop | Where-Object { $_.State -eq 'Connected' })
    if ($sessions.Count -ne 1 -or [string]$sessions[0].TenantID -ne $ExpectedTenantId.ToString()) { throw 'Require exactly one connected EXO session matching ExpectedTenantId.' }
}
Assert-ExpectedTenant
function Export-VerifiedCsv([string]$Path,[object[]]$Rows) {
    $fullPath = [IO.Path]::GetFullPath($Path)
    $parent = [IO.Path]::GetDirectoryName($fullPath)
    [IO.Directory]::CreateDirectory($parent) | Out-Null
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

function Save-Result([string]$Name,[object[]]$Rows) {
 if ($PreviewOnly) { Write-Host "PREVIEW: $Name ($($Rows.Count) rows)" -ForegroundColor Yellow; $Rows | Select-Object -First 5 | Format-Table -AutoSize; return }
 if (-not (Test-Path -LiteralPath $OutputFolder)) { New-Item $OutputFolder -ItemType Directory -Force | Out-Null }
 $path=Join-Path $OutputFolder ($Name+'.csv'); Assert-ExpectedTenant; Export-VerifiedCsv -Path $path -Rows $Rows
 Write-Host "Exported $($Rows.Count): $path" -ForegroundColor Green
}
$limit = if ($PreviewOnly) { 5 } else { 'Unlimited' }
$all=@(Get-EXOMailbox -ResultSize $limit -Properties GrantSendOnBehalfTo,ForwardingAddress,ForwardingSmtpAddress,DeliverToMailboxAndForward -ErrorAction Stop)
if ($PreviewOnly) { $all=@($all | Select-Object -First 5) }
$want=@($Report);if($Report -eq 'All'){$want=@('Mailboxes','FullAccess','SendAs','SendOnBehalf','Forwarding')}
if($want -contains 'Mailboxes') {
 Save-Result 'Exchange_Mailboxes' @(foreach($m in $all){[pscustomobject]@{DisplayName=$m.DisplayName;PrimarySmtpAddress=[string]$m.PrimarySmtpAddress;RecipientTypeDetails=$m.RecipientTypeDetails;ExternalDirectoryObjectId=$m.ExternalDirectoryObjectId}})
}
if($want -contains 'FullAccess') {
 $rows=@(foreach($m in $all){
  Write-Host "FullAccess: $($m.PrimarySmtpAddress)"
  Assert-ExpectedTenant
  foreach($p in @(Get-EXOMailboxPermission -Identity $m.PrimarySmtpAddress -ErrorAction Stop | Where-Object { -not $_.IsInherited -and -not $_.Deny -and $_.User -notmatch 'NT AUTHORITY\\SELF' -and $_.AccessRights -contains 'FullAccess' })) {
   [pscustomobject]@{Mailbox=[string]$m.PrimarySmtpAddress;Trustee=[string]$p.User;Rights=($p.AccessRights -join '; ')}
  }
 })
 Save-Result 'Exchange_FullAccess' $rows
}
if($want -contains 'SendAs') {
 $rows=@(foreach($m in $all){
  Write-Host "SendAs: $($m.PrimarySmtpAddress)"
  foreach($p in @(Get-EXORecipientPermission -Identity $m.PrimarySmtpAddress -ErrorAction Stop | Where-Object { -not $_.IsInherited -and -not $_.Deny -and $_.AccessRights -contains 'SendAs' -and $_.Trustee -notmatch 'NT AUTHORITY\\SELF' })) {
   [pscustomobject]@{Mailbox=[string]$m.PrimarySmtpAddress;Trustee=[string]$p.Trustee;Rights=($p.AccessRights -join '; ')}
  }
 })
 Save-Result 'Exchange_SendAs' $rows
}
if($want -contains 'SendOnBehalf') {
 $rows=@(foreach($m in $all){foreach($delegate in @($m.GrantSendOnBehalfTo)){[pscustomobject]@{Mailbox=[string]$m.PrimarySmtpAddress;Delegate=[string]$delegate}}})
 Save-Result 'Exchange_SendOnBehalf' $rows
}
if($want -contains 'Forwarding') {
 $rows=@(foreach($m in $all){if($m.ForwardingSmtpAddress -or $m.ForwardingAddress){[pscustomobject]@{Mailbox=[string]$m.PrimarySmtpAddress;ForwardingSmtpAddress=[string]$m.ForwardingSmtpAddress;ForwardingAddress=[string]$m.ForwardingAddress;DeliverToMailboxAndForward=$m.DeliverToMailboxAndForward}}})
 Save-Result 'Exchange_Forwarding' $rows
}
