# Vulnerability classes — restaking & shared security (EigenLayer-style, LRTs)

Restaking lets staked assets (or LSTs) be re-pledged to secure additional services (AVSs/
operators), with slashing as the enforcement. The accounting is layered — staker → operator →
AVS — and liquid restaking tokens (LRTs) wrap it. Bugs cluster around **share/accounting layers**,
**withdrawal queues**, and **slashing**.

## 1. Deposit / share accounting across layers
Check for:
- Shares at the strategy layer vs. delegated shares at the operator layer kept consistent on
  every deposit, delegate, undelegate, and withdrawal.
- First-depositor/donation inflation on each strategy's share math (see `vaults-and-yield.md §1`).
- Double-counting a deposit toward two operators/AVSs, or counting the same stake as both
  liquid and restaked.
- Rounding on deposit/withdraw of shares (direction must favor the protocol).

## 2. Withdrawal / undelegation queue
**Root cause:** the delay queue is where slashing and exit race.
Check for:
- A withdrawal that completes at a share price/rate that ignores a slashing event queued during
  the delay (exit at pre-slash value).
- Replay or double-completion of a queued withdrawal; withdrawal roots/nonces bound correctly.
- Griefing the queue (spam, reordering) to delay others; forced undelegation accounting.
- Can a staker withdraw after committing stake to an AVS that is mid-dispute?

## 3. Slashing
Check for:
- Slashing applied atomically to the right shares; can it under/overflow or be evaded by exiting
  first (see §2)?
- Over-slashing beyond the pledged amount, or slashing one AVS's stake for another's fault.
- Operator opting in/out of an AVS to dodge a pending slash.
- Who can trigger slashing and with what proof — is the proof forgeable or replayable?

## 4. Operator / AVS registration & delegation
Check for:
- Delegation signatures (EIP-712) bound to nonce, expiry, chainId, operator; replayable approvals.
- An operator registering for an AVS without the stakers' consent, or changing commission
  retroactively.
- Trust model: operators/AVSs are often semi-trusted — judge accordingly, but staker-funds loss
  caused by an *untrusted* operator or arbitrary caller is valid.

## 5. LRT (liquid restaking token) layer
Check for:
- LRT exchange rate priced off underlying restaked positions that are manipulable or slashed;
  depeg handling in downstream protocols that assume LRT = ETH.
- Reward/points accounting that an untrusted user can game by timing deposits.
- The LRT wrapping an async withdrawal while offering instant liquidity — mismatch is a run risk.

## Invariants to assert in a PoC
- `Σ staker withdrawable ≤ actual backing` after any sequence of delegate/undelegate/withdraw,
  including across a slashing event.
- A withdrawal cannot settle at a pre-slash rate once a slash applies to that stake.
- Slashing never exceeds the pledged amount and hits only the at-fault stake.
- No deposit is counted twice across strategies/operators; share math isn't inflatable.
