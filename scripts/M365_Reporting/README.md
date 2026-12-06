# M365 Reporting Kit

Read-only PowerShell 5.1 scripts that export Microsoft 365 inventory data to CSV:
Entra ID users, licenses and groups via Microsoft Graph, mailbox permissions and
forwarding via Exchange Online, and the last successful sign-in per user.

## Scripts

| Script | Source | Purpose |
|---|---|---|
| `Export-GraphInventory.ps1` | Microsoft Graph | Users and licenses, license summary, groups, group members and owners, guests |
| `Export-ExchangeInventory.ps1` | Exchange Online | Mailboxes, Full Access, Send As, Send on Behalf, forwarding |
| `Export-EntraLastSignIn.ps1` | Microsoft Graph | Last successful sign-in per user |

## Parameters

| Script | `-Report` values | Other parameters |
|---|---|---|
| `Export-GraphInventory.ps1` | `UsersLicenses`, `LicenseSummary`, `Groups`, `GroupMembers`, `GroupOwners`, `Guests`, `All` (default) | `-OutputFolder` (default `C:\Report`), `-PreviewOnly` |
| `Export-ExchangeInventory.ps1` | `Mailboxes`, `FullAccess`, `SendAs`, `SendOnBehalf`, `Forwarding`, `All` (default) | `-OutputFolder` (default `C:\Report`), `-PreviewOnly` |
| `Export-EntraLastSignIn.ps1` | n/a | `-OutputPath` (default: timestamped CSV in Documents), `-PreviewOnly` |

All three scripts require `-ExpectedTenantId` for previews and exports. Supply the independently verified tenant GUID.

## Required permissions

| Scope | Used for |
|---|---|
| `User.Read.All` | Users and licenses |
| `Group.Read.All`, `GroupMember.Read.All` | Groups, members, owners |
| `Organization.Read.All` | Subscribed SKUs (license names) |
| `AuditLog.Read.All` | Last sign-in data |

Exchange Online requires a role that can read mailbox permissions (for example View-Only Recipients plus Mail Recipients, or Global Reader).

## Usage

1. Copy the `.ps1` files to a local folder including InventoryPublication.ps1 and prepare a protected output folder:

```powershell
$tenantId = [guid](Read-Host 'Enter the intended tenant GUID')
# Use an existing directory with ACLs restricted to the report operators.
Get-Acl -LiteralPath C:\Report
```

2. Connect to Microsoft Graph:

```powershell
Import-Module Microsoft.Graph.Authentication
Connect-MgGraph -TenantId $tenantId -Scopes 'User.Read.All','Group.Read.All','GroupMember.Read.All','Organization.Read.All','AuditLog.Read.All'
```

3. Preview first (samples a few rows, nothing is exported in full):

```powershell
.\Export-GraphInventory.ps1 -ExpectedTenantId $tenantId -Report UsersLicenses -PreviewOnly
.\Export-GraphInventory.ps1 -ExpectedTenantId $tenantId -Report GroupMembers -PreviewOnly
```

4. Run the full Graph reports:

```powershell
.\Export-GraphInventory.ps1 -ExpectedTenantId $tenantId -Report All -OutputFolder C:\Report
.\Export-EntraLastSignIn.ps1 -ExpectedTenantId $tenantId -OutputPath C:\Report\EntraLastSuccessfulSignIn.csv
```

5. Exchange Online needs its own connection and the ExchangeOnlineManagement module:

```powershell
Connect-ExchangeOnline -UserPrincipalName <your-admin-UPN>
.\Export-ExchangeInventory.ps1 -ExpectedTenantId $tenantId -Report All -OutputFolder C:\Report
```

## Notes and limitations

- `-PreviewOnly` on group reports samples up to five groups and five members per group.
- Graph group membership is direct, not transitive.
- Distribution groups and dynamic membership are not fully represented by the Graph members export. Use Exchange for distribution list membership.
- The users/licenses report shows subscribed SKU part numbers, not product names.
- Full Graph and Exchange runs publish a new run directory after all collectors succeed. Its complete.json records the tenant, completion time, filenames and row counts. A .partial directory after an interrupted process is incomplete.
- Single reports preserve existing files. Choose a new destination for each repeat export. An empty result has a ReportStatus/RowCount marker with Empty and 0.
- Exchange requires one connected, unprefixed direct Exchange Online REST session for the intended tenant. Disconnect unrelated sessions first.

## Security

All scripts only read remote data. The exported CSV files contain sensitive account and access information. Store them securely, never commit them to a repository, and delete them when no longer needed.
