# Active Directory Health Assessment

MDA / INFRA · Infrastructure Toolkit · Project 001 · v0.1

A read-only PowerShell diagnostic utility that collects observations about domain controllers and produces HTML and CSV reports. It is not a replacement for dcdiag, repadmin, monitoring, or a full AD audit.

## Requirements
- Windows PowerShell 5.1 (not PowerShell 7, because the optional remote service query uses the Windows PowerShell `Get-Service -ComputerName` parameter).
- RSAT Active Directory PowerShell module and DNS client cmdlets.
- Authorized domain access, working DNS and connectivity. Optional remote checks require appropriate RPC/service and time-query access. Use least privilege; inaccessible checks are reported as Unknown rather than assuming a failure.

## Usage
From an authorized Windows management workstation, review the script and run:

```powershell
.\Get-ADHealthReport.ps1 -Verbose
.\Get-ADHealthReport.ps1 -Domain example.test -IncludeRemoteChecks -ReplicationAgeHours 24 -OutputDirectory C:\Temp\ADHealthReports
```

`example.test` is a placeholder. The default domain is the current user's domain. Reports are written locally; no directory or server settings are changed. No credentials are collected. Do not bypass organizational execution policies.

## Observations
- Domain controller discovery, inventory, FSMO role ownership (domain and forest).
- DNS address resolution and domain-wide LDAP DC locator SRV lookup from the executing workstation.
- Inbound replication partner metadata, last success, error result, consecutive failures. Default age threshold 24 hours; tune for your topology and replication schedules.
- SYSVOL/NETLOGON share accessibility from the workstation; this is not a DFSR consistency test.
- Optional remote NTDS, Netlogon, KDC, W32Time service status and raw time service status. The latter is informational, not an offset or synchronization accuracy test.

## Result interpretation
Pass = observed criterion met; Warning = investigate; Fail = replication errors reported; Unknown = unable to establish result; Skipped = optional check not enabled; Info = informational observation. A pass does not prove overall infrastructure health. A failed access query may reflect permissions or networking rather than a server failure.

## Validation checklist (before public release)
- Parse with Windows PowerShell 5.1 and run in an authorized lab.
- Verify single-DC and multi-DC environments, including read-only controllers if available.
- Confirm results against `repadmin /replsummary`, `repadmin /showrepl`, `dcdiag /test:dns` and independent share/service checks.
- Test unreachable DCs, missing privileges, blocked SMB/RPC, and custom replication age threshold.
- Confirm HTML/CSV outputs and review all warnings/unknowns. Never intentionally disrupt production to test the script.

## Privacy
Reports include internal names, addresses and topology information. Never commit real reports, credentials or employer-specific scripts/configuration. Use fictional data for examples. This initial implementation has not yet been executed against a Windows AD environment.

Portfolio: https://vm-soup.github.io/
