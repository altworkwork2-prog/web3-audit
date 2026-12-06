# Vulnerability classes — vaults, yield aggregators, ERC-4626

Vaults take deposits, issue shares, route funds into strategies, and price shares off strategy
holdings. The two evergreen bugs are **share-price manipulation** and **loss/accounting during
strategy moves**. ERC-4626 is the common surface; its rounding rules are a frequent source of bugs.

## 1. First-depositor / donation inflation (ERC-4626)
**Root cause:** `shares = assets * totalSupply / totalAssets`, with `totalAssets()` reading
`balanceOf(this)`, lets the first depositor mint 1 wei of shares then donate a large amount so
later depositors round to zero shares and lose funds.
Check for:
- No virtual shares/offset (OZ 4626 offset), no dead-shares mint at deploy, no minimum deposit.
- `totalAssets()` that a direct token transfer can move.
Fix: virtual offset, or seed/dead-shares, or a bootstrap deposit by the deployer.

## 2. Rounding direction
**Root cause:** rounding that favors the user drains the vault over many calls.
Check for:
- Deposit/mint must round shares **down**; withdraw/redeem must round assets **down** (user
  never gets the rounding). `previewX` must match the real `X` path.
- Repeated tiny deposits/withdrawals as a rounding pump.
- Mixing `convertTo*` (unrounded) with the rounded mint/redeem.

## 3. Share price from manipulable strategy holdings
Check for:
- `totalAssets()` summing strategy balances that are themselves AMM-LP / perp-LP / oracle-priced
  and manipulable in one tx → atomic deposit-manipulate-withdraw.
- Reading a strategy's *reported* value vs. its *realizable* value (slippage on exit ignored).
- Read-only reentrancy on an underlying pool while pricing shares.

## 4. Strategy migration / harvest / loss handling
Check for:
- Harvest booking profit without also booking fees/slippage; negative yield (loss) handling —
  does a loss socialize correctly or can one cohort exit at the pre-loss price?
- Migration moving funds between strategies: reentrancy, partial-move accounting, or a window
  where `totalAssets` is wrong and deposits/withdrawals are open.
- Fee-on-harvest minting shares to the treasury that dilutes at the wrong price.
- Trust model: keeper/strategist is usually trusted — judge findings against that, but an
  *untrusted* caller front-running a harvest to capture the yield spike is valid.

## 5. Withdrawal liquidity & queues
Check for:
- Withdraw path assuming idle liquidity that is actually deployed → revert/DoS, or forced
  loss realization that the withdrawer imposes on remainers.
- Async (ERC-7540) request/claim: pending vs. claimable counters moving together, price pinned
  at the wrong step, cancellation paths (see the ERC-7540 notes in `amm-and-dex.md`/lending).

## Invariants to assert in a PoC
- A deposit→withdraw round trip in one block is never profitable (covers inflation + rounding).
- `Σ user claims (at current share price) ≤ totalAssets`; no path mints unbacked shares.
- Share price cannot be moved by a donation or by manipulating a strategy within one tx and
  captured by the manipulator.
- A strategy loss is borne pro-rata; no cohort escapes at a stale price.
