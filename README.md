# Infrastructure-Toolkit

Enterprise infrastructure automation, health assessments, diagnostic utilities and operational engineering tools.

## Tools

| Project | Tool | Description |
|---|---|---|
| 001 | [AD Health Assessment](./AD-Health-Assessment) | Read-only domain controller health checks (DC discovery, FSMO, DNS, replication, SYSVOL/NETLOGON, optional services and time) with HTML/CSV reporting. |

## Principles

- **Read-only by default.** Tools observe and report; they don't change configuration.
- **No environment-specific data.** No hardcoded domains, servers, IPs or credentials.
- **Windows PowerShell 5.1** unless a tool's README says otherwise.
- Reports may contain internal infrastructure details and should never be committed.

## Author

Manuchimso David Amadi · [Portfolio](https://vm-soup.github.io/)
