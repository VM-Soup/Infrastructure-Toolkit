#Requires -Version 5.1
#Requires -Modules ActiveDirectory
<#
.SYNOPSIS
Collects read-only Active Directory health observations and exports HTML/CSV.
.DESCRIPTION
Discovers domain controllers, queries replication metadata, checks DNS and
SYSVOL/NETLOGON access, and inspects remote services and time configuration.
Run from an authorized Windows management workstation with RSAT AD tools.
No directory, service, DNS, or time configuration is modified.
#>
[CmdletBinding()]
param(
    [string]$Domain,
    [string]$OutputDirectory = (Join-Path (Get-Location) 'ADHealthReports'),
    [ValidateRange(1,168)][int]$ReplicationAgeHours = 24,
    [switch]$IncludeRemoteChecks
)
$ErrorActionPreference = 'Stop'
$results = New-Object 'System.Collections.Generic.List[object]'
function Add-Result {
    param([string]$Target,[string]$Check,[string]$Status,[string]$Detail)
    $results.Add([pscustomobject]@{Target=$Target;Check=$Check;Status=$Status;Detail=$Detail})
}
function Invoke-Observation {
    param([string]$Target,[string]$Check,[scriptblock]$Action)
    try { & $Action } catch { Add-Result $Target $Check 'Unknown' $_.Exception.Message }
}
if ($Domain) { $adDomain = Get-ADDomain -Identity $Domain -Server $Domain }
else { $adDomain = Get-ADDomain }
$domainName = $adDomain.DNSRoot
$dcs = @(Get-ADDomainController -Filter * -Server $domainName | Sort-Object HostName)
if (-not $dcs.Count) { throw "No domain controllers discovered for $domainName." }
Add-Result $domainName 'DC discovery' 'Info' ("Discovered {0} domain controller(s)." -f $dcs.Count)
Add-Result $domainName 'Domain FSMO roles' 'Info' ("PDC: {0}; RID: {1}; Infrastructure: {2}" -f $adDomain.PDCEmulator,$adDomain.RIDMaster,$adDomain.InfrastructureMaster)
Invoke-Observation $domainName 'Forest FSMO roles' {
    $forest = Get-ADForest -Server $domainName
    Add-Result $domainName 'Forest FSMO roles' 'Info' ("Schema: {0}; Naming: {1}" -f $forest.SchemaMaster,$forest.DomainNamingMaster)
}
foreach ($dc in $dcs) {
    $name = $dc.HostName
    Write-Verbose "Checking $name"
    Add-Result $name 'Inventory' 'Info' ("Site: {0}; Read-only: {1}; OS: {2}" -f $dc.Site,$dc.IsReadOnly,$dc.OperatingSystem)
    Invoke-Observation $name 'DNS address resolution' {
        $answers = @(Resolve-DnsName -Name $name -DnsOnly -ErrorAction Stop | Where-Object {$_.Type -in 'A','AAAA'})
        if ($answers.Count) { Add-Result $name 'DNS address resolution' 'Pass' (($answers.IPAddress) -join ', ') }
        else { Add-Result $name 'DNS address resolution' 'Warning' 'No A or AAAA records returned.' }
    }
    Invoke-Observation $name 'Inbound replication' {
        $partners = @(Get-ADReplicationPartnerMetadata -Target $name -Scope Server -PartnerType Inbound)
        if (-not $partners.Count) {
            Add-Result $name 'Inbound replication' 'Unknown' 'No inbound partner metadata returned; review topology (single-DC domains may be normal).'
        }
        foreach ($p in $partners) {
            $status = 'Pass'
            if ($p.LastReplicationResult -ne 0 -or $p.ConsecutiveReplicationFailures -gt 0) { $status = 'Fail' }
            elseif (-not $p.LastReplicationSuccess -or $p.LastReplicationSuccess -lt (Get-Date).AddHours(-$ReplicationAgeHours)) { $status = 'Warning' }
            Add-Result $name 'Inbound replication' $status ("Partner: {0}; Partition: {1}; Last success: {2}; Result: {3}; Consecutive failures: {4}" -f $p.Partner,$p.Partition,$p.LastReplicationSuccess,$p.LastReplicationResult,$p.ConsecutiveReplicationFailures)
        }
    }
    foreach ($share in 'SYSVOL','NETLOGON') {
        Invoke-Observation $name "Share $share" {
            $path = '\\{0}\{1}' -f $name,$share
            if (Test-Path -LiteralPath $path -PathType Container -ErrorAction Stop) { Add-Result $name "Share $share" 'Pass' 'Accessible from this management workstation.' }
            else { Add-Result $name "Share $share" 'Warning' 'Not accessible from this workstation; verify permissions, SMB connectivity and share health.' }
        }
    }
    if ($IncludeRemoteChecks) {
        Invoke-Observation $name 'Critical services' {
            $expected = @('NTDS','Netlogon','KDC','W32Time')
            foreach ($serviceName in $expected) {
                try {
                    $svc = Get-Service -ComputerName $name -Name $serviceName -ErrorAction Stop
                    $state = if ($svc.Status -eq 'Running') {'Pass'} else {'Warning'}
                    Add-Result $name "Service $serviceName" $state ([string]$svc.Status)
                } catch { Add-Result $name "Service $serviceName" 'Unknown' $_.Exception.Message }
            }
        }
        Invoke-Observation $name 'Time service query' {
            $output = & w32tm.exe /query "/computer:$name" /status 2>&1
            $exit = $LASTEXITCODE
            $state = if ($exit -eq 0) {'Info'} else {'Unknown'}
            Add-Result $name 'Time service query' $state (($output | Out-String).Trim())
        }
    } else { Add-Result $name 'Remote service and time checks' 'Skipped' 'Use -IncludeRemoteChecks to enable remote queries.' }
}
# Domain-wide DNS locator lookup from the executing workstation.
Invoke-Observation $domainName 'DC locator SRV' {
    $records = @(Resolve-DnsName -Name "_ldap._tcp.dc._msdcs.$domainName" -Type SRV -DnsOnly -ErrorAction Stop | Where-Object {$_.Type -eq 'SRV'})
    if ($records.Count) { Add-Result $domainName 'DC locator SRV' 'Pass' (($records.NameTarget | Sort-Object -Unique) -join ', ') }
    else { Add-Result $domainName 'DC locator SRV' 'Warning' 'No SRV records returned.' }
}
$null = New-Item -ItemType Directory -Path $OutputDirectory -Force
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
$csv = Join-Path $OutputDirectory "ADHealth-$stamp.csv"
$html = Join-Path $OutputDirectory "ADHealth-$stamp.html"
$results | Export-Csv -LiteralPath $csv -NoTypeInformation -Encoding UTF8
function Encode-Html([string]$Value) { [System.Net.WebUtility]::HtmlEncode($Value) }
$rows = foreach ($r in $results) {
    '<tr><td>{0}</td><td>{1}</td><td class="{2}">{2}</td><td>{3}</td></tr>' -f (Encode-Html $r.Target),(Encode-Html $r.Check),(Encode-Html $r.Status),(Encode-Html $r.Detail)
}
$counts = ($results | Group-Object Status | ForEach-Object { '{0}: {1}' -f $_.Name,$_.Count }) -join ' | '
$doc = @"
<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>AD Health Assessment</title><style>
body{font:15px system-ui,sans-serif;background:#0d1522;color:#edf4fb;margin:2rem}h1{color:#75d9e5}table{border-collapse:collapse;width:100%;background:#142031}th,td{padding:10px;text-align:left;border:1px solid #34465a;vertical-align:top;overflow-wrap:anywhere}td:last-child{white-space:pre-wrap}.Pass{color:#91e5b3}.Fail{color:#ff9696}.Warning{color:#ffcf82}.Unknown,.Skipped{color:#aab9c9}p{max-width:90ch}
</style></head><body><h1>Active Directory Health Assessment</h1><p>Domain: $(Encode-Html $domainName) | Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz')</p><p>$(Encode-Html $counts)</p><p>Observations from a single management workstation. A pass is not proof of full domain health. Unknown and skipped checks require review. This report contains internal infrastructure information; do not publish it.</p><table><thead><tr><th>Target</th><th>Check</th><th>Status</th><th>Detail</th></tr></thead><tbody>$($rows -join "`n")</tbody></table></body></html>
"@
Set-Content -LiteralPath $html -Value $doc -Encoding UTF8
Write-Host "HTML: $html"
Write-Host "CSV:  $csv"
$results | Group-Object Status | Select-Object Name,Count | Format-Table -AutoSize
