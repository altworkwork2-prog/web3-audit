# Vulnerability classes — lending, money markets, CDPs

## 1. Oracle risk (the #1 cause of lending losses)
Check for:
- Spot/AMM price as the collateral oracle → flash-loan manipulation (see `amm-and-dex.md §1`).
- Chainlink without staleness (`updatedAt`), `answer > 0`, round completeness, or min/max
  circuit-breaker bounds; wrong decimals; wrong feed (e.g. ETH feed for an LST).
- L2 without a sequencer-uptime feed → stale price accepted after an outage.
- LST/LP-token pricing that assumes peg (stETH=ETH) and breaks on depeg.

## 2. Liquidation logic
Check for:
- Liquidations that can be **blocked** (DoS): push-transfer to a reverting receiver, a paused
  dependency, or an unbounded loop.
- Unprofitable/under-incentivized liquidations → bad debt accrues; is there a backstop?
- Self-liquidation or liquidating one's own position for profit.
- Bad-debt socialization: who eats it, and can it be forced onto others?
- Liquidation while paused but interest still accrues; or health check using stale index.

## 3. Interest accrual & index math
Check for:
- Accrual rounding direction (should never create unbacked balance); borrow index vs. supply index.
- `utilization` / rate model division-before-multiplication, precision loss at small amounts.
- Is interest accrued *before* every state-changing action (borrow, repay, liquidate, transfer)?

## 4. cToken / aToken / share inflation
Check for:
- Exchange-rate `= cash + borrows - reserves / totalSupply` with an empty market → first-minter
  donation inflation (classic Compound-fork empty-market exploit).
- Markets listed with zero supply and immediately borrowable.

## 5. Collateral / health-factor bypass
Check for:
- Reentrancy: borrow or withdraw before the health check updates state (cross-function).
- A token transfer of the collateral share (cToken) that doesn't re-check the sender's health.
- Collateral factor applied to a manipulable price; isolated-mode caps not enforced on all paths.
- Donating to a market or using a flash loan to pass a one-block health check.

## 6. Flash-loan-assisted attacks
Check for:
- Can a single tx borrow, manipulate an input (price, index, reward), act, and repay?
- Fee-free flash loans combined with a governance or oracle check that samples current state.

## Invariants to assert in a PoC
- Protocol stays solvent: `Σ collateral·price·CF ≥ Σ debt` cannot be violated by any single-tx
  sequence an untrusted user controls.
- A position below the liquidation threshold can always be liquidated (not blockable).
- No empty-market / first-depositor path inflates the exchange rate to dilute suppliers.
- Prices are staleness- and deviation-checked before they gate borrowing or liquidation.
