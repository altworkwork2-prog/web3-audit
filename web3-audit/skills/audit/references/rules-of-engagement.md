# Rules of engagement

An audit starts only when one of these holds, and the lead auditor records which in `scope.md`:

1. **Client engagement** — the project owner engaged the company (contract/SOW). Record the
   client name, SOW reference, in-scope repos and commit hash, audit window.
2. **Public bug bounty** — the target is listed in scope of a public program (Immunefi,
   Cantina, HackerOne, Code4rena/Sherlock contest, project's own program). Record the program
   URL and copy its in-scope assets, out-of-scope list, and prohibited activities.
3. **Own code / training** — the company's own contracts, or public intentionally-vulnerable
   targets (Damn Vulnerable DeFi, Ethernaut, CTF repos).

Reviewing publicly verified source code read-only is fine for preparation, but findings in
projects without an engagement or bounty go through responsible disclosure (contact the
team or SEAL 911 for live, critical issues) — never exploitation.

## Always

- Exploit only on local forks/deployments: `anvil --fork-url`, `solana-test-validator --clone`,
  Move unit tests. Pin a block number.
- No transactions to public networks, including testnets, unless the client explicitly
  authorized a specific testnet deployment.
- No active testing against third-party production web hosts. Web testing runs against a
  local build, or hosts the client listed as in scope for active testing.
- No DoS, spam, social engineering, phishing, or access to user data.
- Secrets found in code are redacted in reports and never used.
- Bounty-specific rules override these defaults when they are stricter.

## Live critical issue found in deployed code

Stop exploitation work. Tell the user immediately with the minimal facts (contract, chain,
funds at risk). Recommend the program's emergency contact or SEAL 911, and do not publish
details until the issue is fixed.
