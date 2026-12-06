# Vulnerability classes — staking, liquid staking (LST), reward distributors

## 1. Reward accounting timing
**Root cause:** reward math lets a user capture rewards they didn't earn, or lose rewards they did.
Check for:
- Deposit-right-before / withdraw-right-after a reward is booked → steals a slice with no risk time.
- `rewardPerToken` not updated before a stake/unstake/claim changes `totalSupply`.
- Rewards accrued for periods when `totalSupply == 0` → stranded or mis-attributed.
- Claiming twice (missing "paid" bookkeeping), or `userRewardPerTokenPaid` not set on first stake.
- Precision loss: `rewardPerToken` scaled too small so small stakers get zero.
- **Epoch / snapshot boundary off-by-one.** When rewards snapshot a balance at `epochEnd(n)`:
  is `epochEnd(n)` the last second of epoch n or the *first second of n+1*? If the historical
  balance lookup is **inclusive** (`ts <= t`), a stake/lock/top-up/extend made at exactly that
  boundary timestamp is counted into epoch n's snapshot while `currentEpoch()` already reads
  n+1 — so a user can retroactively qualify for the previous epoch's rewards without being
  staked during it. Check both ends: can a checkpoint at `ts == epochEnd` (and at
  `ts == epochStart`) land in the wrong period? (This is the Intuition M-02 class: a popular,
  easy-to-miss boundary bug — test `==` on the boundary, not just before/after.)
- **Annualization / APY truncation.** Integer `periodsPerYear` or `secondsPerYear / epochLen`
  that truncates skews APR/APY math (e.g. `_epochsPerYear()` rounding down under-reports yield).
  Check every rate scaled to a year for integer-division loss.

## 2. LST exchange-rate / share manipulation
**Root cause:** the shares↔underlying rate is manipulable or wrong.
Check for:
- First-depositor/donation inflation on the share token (see `amm-and-dex.md §4`).
- Rate read from `balanceOf(this)` that a direct transfer (donation) or a self-stake can move.
- Rounding that lets `deposit` then `withdraw` in one tx net a profit (round-trip must not be
  profitable).

## 3. Withdrawal queue / unbonding
Check for:
- Griefing the exit queue (spam requests, reorder, or block others' withdrawals).
- Accounting of in-flight unbonding vs. live stake: can the same stake be counted twice?
- Validator exit / principal-return accounting; who bears the gas and timing risk.
- Partial-withdrawal rounding leaving dust that bricks the last withdrawal.

## 4. Slashing & loss socialization
Check for:
- Is slashing reflected in the exchange rate atomically, or can a user withdraw at the pre-slash
  rate after a slash is known but before it's booked?
- Can losses be shifted onto a specific cohort (new depositors, the queue)?

## 5. Oracle / peg assumptions for the LST
Check for:
- Downstream protocols pricing the LST 1:1 with the underlying; depeg handling.
- A rebasing LST (stETH-style) used where a non-rebasing balance is assumed (and vice versa).

## 6. Reentrancy & callbacks in claim/stake
Check for:
- Native-token send in `claim`/`withdraw` before state update (reentrancy).
- ERC777/ERC721 reward tokens with transfer hooks.
- Delegation/validator-selection callbacks into untrusted contracts.

## 7. Admin reward parameters (judge against the project's trust model)
- Reward-rate / duration setters: honest misuse vs. untrusted. Infinite-mint of shares or
  reward tokens is always in scope even if admin-gated when it breaks the backing invariant.

## Invariants to assert in a PoC
- A stake→unstake round trip in the same block/tx is never profitable.
- `Σ user claimable ≤ rewards actually funded`; no reward minted without backing.
- The LST exchange rate cannot be moved by a donation or a single-tx self-stake to harm others.
- A user cannot withdraw at a pre-loss rate once a slashing/loss event applies to the pool.
