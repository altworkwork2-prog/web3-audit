# Report template

Write `audit/<slug>/REPORT.md` with this structure. Translate headings into the report language.

```markdown
# <Project> — Security Audit Report

| | |
|---|---|
| Client / Program | … |
| Repository | <url> @ <commit> (or chain + addresses + block) |
| Scope | n files, n LOC — list in Appendix A |
| Languages | Solidity 0.8.x / Rust (Anchor 0.30) / Move (Sui) / TS |
| Audit dates | YYYY-MM-DD → YYYY-MM-DD |
| Method | Manual review by specialist agents + static analysis (<tools>) + PoC on local fork |

## Summary
2–4 sentences: what the protocol does, overall security posture, the most important issues.

| Severity | Count | Fixed | Acknowledged |
|---|---|---|---|
| Critical | | | |
| High | | | |
| Medium | | | |
| Low | | | |
| Informational | | | |

## System overview
Architecture, roles and privileges, external dependencies, trust assumptions.

## Findings

### [C-01] <Title naming the bug and its impact>
**Severity:** Critical · **Status:** Open | Verified (PoC) | Unverified · **Location:** `src/Vault.sol#L120-L145`

**Description** — what is wrong, with the relevant code excerpt.

**Impact** — who loses what, how much, under what conditions.

**Proof of concept** — `audit/<slug>/poc/C-01.t.sol`, command, trimmed output.

**Recommendation** — concrete fix as a diff.

(repeat; IDs: C-, H-, M-, L-, I- with two-digit numbers, ordered by severity)

## Centralization & trust assumptions

## Appendix A — Files in scope (with LOC)
## Appendix B — Automated tool results (summary, false positives dismissed)
## Appendix C — Not covered / limitations
## Disclaimer
This audit is a time-boxed review and does not guarantee the absence of vulnerabilities.
```

## Candidate finding format (subagents → lead)

```
### [SEVERITY-GUESS] Title
- Location / Category / Preconditions / Attack path / Impact / Confidence / Suggested fix / PoC idea
```
