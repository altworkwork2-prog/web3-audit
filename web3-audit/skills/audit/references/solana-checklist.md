# Solana checklist (Anchor & native)

## Accounts
- Owner check: every deserialized account owned by the expected program? (`Account<T>` does
  this in Anchor; `AccountInfo`/`UncheckedAccount` does not — is there a `/// CHECK` with a
  real check?)
- Signer check on authorities (`Signer<'info>` / `is_signer`).
- `has_one` / constraint linking accounts (vault ↔ pool ↔ authority) — can a different user's
  account or an attacker-created account of the same type be substituted?
- Type cosplay: discriminator checked (native programs)? Two account types with same layout?
- Duplicate mutable accounts: same account passed as `from` and `to`?
- PDA: seeds include all distinguishing keys (user, mint, pool)? Canonical bump stored and
  used? `find_program_address` vs user-provided bump? Seed collisions across PDA types?
- `init_if_needed` reinitialization; manual init without "already initialized" flag.
- Closing accounts: lamports drained AND data zeroed / discriminator set to closed? Revival
  in the same tx? Anchor `close =` target correct?
- `remaining_accounts`: validated with the same rigor as named accounts?

## CPI
- Program id of the CPI target checked (token program, token-2022, system program, oracle)?
- Signer seeds for PDA-signed CPIs scoped correctly; can a user make the PDA sign for them?
- After a CPI, are deserialized accounts reloaded (`reload()`) before reading balances?
- Arbitrary CPI with user-supplied program.

## Tokens
- Mint and owner of token accounts checked (`token::mint`, `token::authority`)?
- Token-2022 extensions: transfer fees, transfer hooks, permanent delegate, confidential
  transfers, non-transferable — handled or explicitly rejected?
- Associated token account assumptions (user can pass a non-ATA account).
- Decimals differences between mints.

## Math
- `checked_add/sub/mul/div` or `overflow-checks = true` in release profile?
- `as` casts truncating (u128 → u64), signed/unsigned mixing.
- Rounding direction on share/asset conversions; precision loss for small deposits;
  first-depositor inflation.

## Oracles & economics
- Pyth: `get_price_no_older_than`, confidence interval, exponent handling; Switchboard staleness.
- Price from AMM pool state → manipulable in the same tx/slot?
- Flash-loan-like sequences within a single tx (instruction introspection via sysvar
  `instructions` used correctly?).

## Program-level
- Upgrade authority: who holds it? Multisig?
- Admin instructions: proper authority checks, can admin rug (document as centralization risk)?
- Compute budget DoS: unbounded loops over accounts/vectors.
- Realloc safety (zero-init), account size assumptions.
- Clock/slot-based logic and timestamp manipulation tolerance.
