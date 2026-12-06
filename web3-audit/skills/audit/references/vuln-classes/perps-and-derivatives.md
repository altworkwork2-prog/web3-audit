# Vulnerability classes — perpetuals, futures, options, derivatives

Leveraged venues combine an oracle, a margin system, a funding/settlement mechanism and a
liquidation engine. A flaw in any one usually drains the counterparty pool (LPs or the
insurance fund). Audit the price path and the margin accounting first.

## 1. Mark / index price manipulation
**Root cause:** the price that decides PnL, margin and liquidations is manipulable or stale.
Check for:
- Mark price derived from a single spot source or a shallow pool → push it to trigger your own
  profit or others' liquidation (classic Mango-style oracle ramp).
- Missing staleness/deviation/confidence checks (Pyth confidence interval, Chainlink `updatedAt`).
- Different prices used for opening vs. liquidation vs. settlement that can be arbitraged.
- TWAP windows short enough to move within the attacker's capital/time budget.

## 2. Funding-rate and PnL accounting
Check for:
- Funding that can be gamed by opening/closing around the funding timestamp (snapshot vs. TWAP
  of open interest).
- Rounding/precision in PnL so a round-trip (open then close in the same block) nets a profit.
- Realized vs. unrealized PnL double-counting; socialized-loss math that can underflow.
- Fees applied to notional vs. margin inconsistently.

## 3. Margin & leverage checks
Check for:
- Health/margin re-checked **after** every state change (open, increase, withdraw collateral,
  realize PnL)? Cross-function reentrancy that withdraws before the check.
- Negative/overflow in collateral math; mixing collateral tokens with different decimals.
- Max-leverage enforced on every path, including position merges and partial closes.
- Can a position be opened that is already liquidatable, dumping instant bad debt on the pool?

## 4. Liquidation engine
Check for:
- Liquidations blockable (reverting receiver, paused dependency, unbounded loop over positions).
- Liquidation reward too high (over-liquidation) or too low (positions never cleared → bad debt).
- Self-liquidation or partial-liquidation ordering that extracts value.
- ADL (auto-deleveraging) / insurance-fund drain ordering; who is deleveraged first and can it
  be gamed.

## 5. LP / counterparty pool (GLP/GM-style)
Check for:
- LP token priced from positions whose mark price is manipulable → mint/redeem LP at a wrong
  price (atomic deposit-manipulate-redeem).
- Fee-free mint/redeem in the same block as a price move.
- Trader-vs-LP zero-sum assumptions broken by rounding or fee routing.

## Invariants to assert in a PoC
- No single-tx sequence (optionally flash-loaned) opens/closes/liquidates for a net profit at
  the pool's expense.
- Total collateral ≥ total obligations (solvency) holds after any user-driven action.
- A liquidatable position is always liquidatable; a healthy one is never liquidatable.
- LP mint/redeem price cannot be moved and captured within one transaction.
