# Severity

Severity = Impact × Likelihood. When auditing for a bounty, use the program's own
classification instead (e.g. Immunefi Vulnerability Severity Classification v2.3) and
mention it in the report.

## Impact
- **High impact**: direct theft or permanent freezing of user/protocol funds; minting
  unbacked assets; protocol insolvency; takeover of privileged roles or upgrade rights.
- **Medium impact**: temporary freezing of funds; theft of yield/fees; griefing that costs
  users money; significant value leak through rounding/MEV; broken core functionality.
- **Low impact**: no funds at risk; incorrect events/views; minor accounting drift;
  functionality degraded under unusual conditions.

## Likelihood
- **High**: any user can trigger it, no special conditions, profitable now.
- **Medium**: needs specific but realistic state, moderate capital, or timing.
- **Low**: needs a malicious/compromised trusted role, unrealistic state, or is unprofitable.

## Matrix

| Impact \ Likelihood | High | Medium | Low |
|---|---|---|---|
| High | Critical | High | Medium |
| Medium | High | Medium | Low |
| Low | Medium | Low | Low |

**Informational**: best-practice deviations, code quality, missing events, documentation.
**Gas**: only if the client asked for it.

## Adjustments
- Requires a trusted admin to act maliciously → usually Low/Info ("centralization risk"),
  unless the scope says admins are untrusted.
- No working PoC for a High/Critical → mark status "Unverified" and explain what is missing.
