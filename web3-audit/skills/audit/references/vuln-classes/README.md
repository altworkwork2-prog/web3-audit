# Vulnerability classes by protocol category

A study library of how real DeFi protocols have been exploited, organized by the kind of
protocol being audited. It is the complement to the line-by-line checklists:

- `evm-checklist.md` / `solana-checklist.md` / … = "what to check in each function".
- `vuln-classes/*.md` = "how protocols of **this category** actually broke, so you recognize
  the pattern in front of you".

## How the agent uses this

1. In recon (Phase 2) the lead auditor classifies the target: bridge, AMM/DEX, lending,
   staking/LST, perps, vault/yield, etc. A protocol is often several at once.
2. The matching `vuln-classes/*.md` files are added to each specialist's brief alongside the
   generic checklist. The specialist walks both.
3. Each class lists: the root cause, what to grep/read for, and the historical incidents that
   exhibited it (by name, for study — not as a recipe against any live target).

## Sourcing and ethics

Every pattern here is distilled from **public** post-mortems, disclosed audit findings, and
incident write-ups (Rekt, SEAL, Immunefi disclosures, audit-firm blogs, the SWC registry).
This is defensive knowledge: it exists to review code and recommend fixes.

The hard rules in `rules-of-engagement.md` still bind every engagement that uses this library:
- Study and review public code freely; **exploitation only on local forks you control**.
- Active testing against a third party's live systems needs a signed engagement or a bug
  bounty whose scope covers it.
- A live, unfixed critical issue goes through responsible disclosure (the project's program or
  SEAL 911), never exploitation and never public detail before a fix.

## Files
- `bridges.md` — cross-chain bridges and messaging.
- `amm-and-dex.md` — swaps, AMMs, concentrated-liquidity DEXes, routers.
- `lending.md` — money markets, CDPs, isolated/cross lending.
- `staking-and-lst.md` — staking, liquid staking tokens, reward distributors.
- `perps-and-derivatives.md` — perps, futures, options, and their LP/counterparty pools.
- `vaults-and-yield.md` — ERC-4626 vaults, yield aggregators, strategies.
- `restaking.md` — restaking / shared security (EigenLayer-style) and LRTs.

Add categories as the firm's engagements grow (intents/solvers, RWA, governance, account
abstraction/paymasters). Keep each file to recognition patterns + code checks + named incidents.
