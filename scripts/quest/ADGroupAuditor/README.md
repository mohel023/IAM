# AD Group Migration Auditor — Prototype v0.1

Offline Windows PowerShell 5.1 GUI for comparing Global and DomainLocal security group counts and direct membership, plus group nesting depth.

## Run
1. On source DC / domain-joined admin workstation with RSAT: `powershell.exe -File .\Export-ADSnapshot.ps1 -OutputPath C:\Temp\source.json`
2. Repeat on target AD, producing `target.json`.
3. Copy both files to an isolated Windows workstation and run `powershell.exe -STA -File .\Start-ADGroupAuditor.ps1`.
4. Browse for files, Compare, then Export CSV.

## IMPORTANT limitations
- **Prototype, not validated in a real AD**. Test in lab before production.
- Matching currently uses sAMAccountName; it is **not reliable if names changed, collision occurred or users were renamed**. Provide an explicit source→target mapping (Quest matching report / stable custom ID) before using this for migration sign-off.
- Source and target domains may contain out-of-scope groups. Exports include all Global/DomainLocal security groups, so filter scope consistently before sign-off.
- Depth is group-to-group edge depth, 0 for no nested groups, -1 if a cycle is detected. It is not effective token membership depth.
- The GUI compares **direct** membership only, and reports nesting depth. It does **not yet** compare full transitive membership by path. This is required for an authoritative depth-by-depth integrity assessment.
- Unresolved / foreign security principals need manual reconciliation.
- Snapshot files contain sensitive identity data. Protect them, do not publish to public GitHub.
- Export-ADSnapshot.ps1 uses an LDAP bitmask filter that can vary with directory implementation; GroupCategory and GroupScope are validated again client-side.

## Recovered version, 2026-12-07

Recovered from ADGroupAuditor-v0.1.zip. Export LDAP filter corrected to include BOTH Global and DomainLocal security groups; original filter selected Global only. Export stops on unhandled errors. No AD writes or automatic membership repair.

The OK status concerns direct membership and scope only; compare SourceDepth and TargetDepth separately. Depth is limited to groups included in each snapshot: Universal and Distribution intermediary groups are not traversed. A matching depth alone does not establish migration integrity.

Do not treat the number 5 as a verified Quest product limit based on this tool. No Windows GUI or live AD execution was possible in the publishing environment.
