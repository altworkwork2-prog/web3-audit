# Audit findings — TrustBonding + ProgressiveCurve/OffsetProgressiveCurve

Scope reviewed:
- `src/protocol/emissions/TrustBonding.sol`
- `src/protocol/curves/ProgressiveCurve.sol`
- `src/protocol/curves/OffsetProgressiveCurve.sol`
- bases/libs read for behavior: `src/external/curve/VotingEscrow.sol`,
  `src/protocol/curves/BaseCurve.sol`, `src/libraries/ProgressiveCurveMathLib.sol`,
  `src/interfaces/{ITrustBonding,ICoreEmissionsController,IMultiVault,IBaseCurve}.sol`.

Method: full read of every in-scope line; prb-math `UD60x18` rounding behavior confirmed
directly from `lib/prb-math/src/{Common.sol,ud60x18/Math.sol}` (`mul`/`div`/`sqrt` floor,
`fullMulDivUp` ceil); exact-integer Python models of all four curve preview paths run against
hundreds of thousands of fuzzed states to check round-trip profit, rounding direction,
monotonicity, preview/execute consistency and pool solvency. Models saved under
`audit/intuition/poc/bonding/` (`curve_model.py`, `curve_truth.py`, `curve_more.py`,
`curve_solvency.py`).

Headline: **no High or Medium candidate with a concrete exploit path was found in this slice.**
The curves are conservative and round-trip safe; the TrustBonding reward accounting is
internally consistent and the obvious emission/utilization-gaming vectors are self-neutralizing.
Low / informational items and the invariants that were proven clean are listed below.

---

## Low / informational

### [LOW] `multiVault` is never set in `initialize`; mis-sequenced setup can permanently forfeit epoch-2 rewards
- Location: `TrustBonding.sol:116-142` (`initialize`), `:410-412` (`setMultiVault`, `onlyTimelock`),
  used at `:509-510` and `:559-560`.
- Category: initialization / operational (trusted role).
- Detail: `initialize` sets timelock, satellite controller and the two lower bounds but **not**
  `multiVault`, which stays `address(0)` until the timelock calls `setMultiVault`. Utilization is
  only consulted for epochs `>= 2` (`_getSystemUtilizationRatio`/`_getPersonalUtilizationRatio`
  short-circuit for epoch `< 2`). The first time anyone tries to `claimRewards` for an epoch `>= 2`
  (i.e. from epoch 3 onward), the external call `IMultiVault(address(0)).getUserUtilizationInEpoch(...)`
  returns empty data and the ABI decode reverts. Because of the intentional single-epoch claim
  window, if `multiVault` is still unset for the entire duration of that claim epoch, those rewards
  are forfeited for everyone, not merely delayed.
- Impact: griefing/loss only under timelock misconfiguration; recoverable if `multiVault` is set
  before the relevant claim window closes. No attacker control.
- Confidence: high on the behavior; low on severity (requires trusted-role negligence).
- Needs trusted role: yes (timelock must set it in time).
- Suggested fix: set/validate `multiVault` during `initialize`, or make the epoch-`>=2` utilization
  reads tolerate an unset `multiVault` (treat as lower bound) until configured.

### [INFO] System-utilization "target" and MultiVault utilization delta are compared across different units
- Location: `TrustBonding.sol:547-584` (`_getSystemUtilizationRatio`), `:494-545`
  (`_getPersonalUtilizationRatio`), `:594-606` (`_getNormalizedUtilizationRatio`).
- Detail: the delta is `getTotalUtilizationForEpoch(n) - getTotalUtilizationForEpoch(n-1)` (a
  MultiVault `int256` metric) while the `target` is `totalClaimedRewardsForEpoch[n-1]` (TRUST wei).
  If MultiVault's utilization is not denominated commensurately with claimed TRUST, the
  `delta >= target` branch makes the ratio effectively binary (floor vs 100%) rather than a smooth
  curve. This is a cross-contract (MultiVault, out of scope) economic-calibration dependency, not an
  in-scope code defect — flagged only so the MultiVault reviewer confirms the units line up.
- No division-by-zero exists: when `target == 0` and `delta > 0`, `delta >= target` returns 100%
  before the normalize division; the normalize path is reached only when `0 < delta < target`.

### [INFO] "Skip claiming to force system utilization to 100%" is neutralized by the personal floor
- Location: `TrustBonding.sol:526-534` and `:566-578`.
- Detail: if nobody claims for epoch `n-1`, `totalClaimedRewardsForEpoch[n-1] == 0`, so with any
  positive MultiVault delta `_getSystemUtilizationRatio(n)` returns 100% and `_emissionsForEpoch(n)`
  pays full `maxEmissions`. This looks like an emission-inflation lever, but a staker who skips
  claiming last epoch triggers the `userUtilizationTarget == 0` + "had eligibility, didn't claim"
  branch and is capped at `personalUtilizationLowerBound` (>= 25%) on their own claim, while also
  forfeiting the skipped epoch entirely. The design is self-protecting; not a profitable exploit.

### [INFO] `getUnclaimedRewardsForEpoch` subtraction cannot underflow in practice
- Location: `TrustBonding.sol:320-341`.
- Detail: it returns `getEmissionsAtEpoch(epoch) - totalClaimedRewardsForEpoch[epoch]`. This underflows
  only if claims exceed `maxEmissions`. Claims are bounded by `Σ userBondedBalance/totalBonded *
  emissions * personalUtil/1e4 <= emissions <= maxEmissions`. Crucially, because every lock end is
  week-aligned (`unlock_time = (t/WEEK)*WEEK` in VotingEscrow) and all slope changes occur on week
  boundaries, `Σ _balanceOf == _totalSupply` holds exactly, so `Σ userBondedBalance/totalBonded == 1`
  and no rounding excess accumulates. Verified reasoning only; no underflow path found.

---

## Areas reviewed and found clean

### Curves (ProgressiveCurve / OffsetProgressiveCurve) — mathematically sound
All checks fuzzed over slopes `{2, 4, 1e14, 2e15, 1e16, 1e18}`, offsets `{0, 0.5e18, 1e18}`,
`totalShares` up to `1e24`, deposits from `minDeposit=1e16` up to `1e22` (production floors honored):

- **Rounding direction is always against the user and matches the NatSpec.** `previewDeposit`/
  `convertToShares` floor (`sqrt`,`mul`,`div` all floor) → shares down; `previewRedeem`/
  `convertToAssets` floor → assets down; `previewMint` uses `squareUp`+`mulUp` → assets up;
  `previewWithdraw` uses `divUp` → shares up. (`ProgressiveCurve.sol:204-243`,
  `OffsetProgressiveCurve.sol:211-250`, and the `previewMint`/`previewWithdraw` bodies.)
- **`preview*` and `convert*` are identical for the deposit and redeem paths** (both delegate to the
  same `_convertToShares`/`_convertToAssets`), so preview == execute.
- **No profitable round trip**: deposit→redeem, mint→redeem, mint→withdraw and deposit→withdraw all
  net zero gain / zero free shares across 400k+ trials each. 2000x repeated min-deposit→redeem pumps
  only ever lose wei to the pool (cumulative user loss >= 0).
- **Solvency**: splitting an exit into `withdraw(redeemValue)` + redeem-of-leftover never extracts
  more assets than a single `redeem`; the leftover shares left by the `previewWithdraw` round-up are
  always worth 0 assets (`curve_solvency.py`, 0/600k violations).
- **Monotonic** `convertToShares` in assets (0 violations). `convertToAssets` overshoots the exact
  real-valued integral by at most < 1 wei in the subtract-of-two-floors (`square(s)-square(sNext)`),
  which the surrounding floor + the proven unprofitable round trip absorb — dust, not extractable.
- **No overflow / no share-inflation**: price is a pure function of `totalShares` (`SLOPE*s`),
  independent of `totalAssets`; `MAX_SHARES`/`MAX_ASSETS` are derived so the `sqrt` argument stays
  within `uMAX_UD60x18/uUNIT`; `_checkCurveDomains`/`_checkDeposit*`/`_checkMint*` run before the math
  and use subtraction to avoid additive overflow. `slope18 % 2 == 0` guarantees `HALF_SLOPE` is exact.
  No `totalShares == 0` division exists, so first-depositor/donation inflation is not reachable
  (and MultiVault enforces `minDeposit`/`minShare`).

### TrustBonding — reward accounting
- **No double-claim / claim-after-window**: `claimRewards` always targets `currentEpoch-1`; the
  `userClaimedRewardsForEpoch[user][epoch] > 0` marker blocks re-claims (`:381-387`), and only the
  previous epoch is reachable (single-epoch window).
- **Per-epoch emissions are frozen during their claim window**: claiming epoch `N` (during `N+1`)
  reads `_getSystemUtilizationRatio(N)` → `totalClaimedRewardsForEpoch[N-1]`, which is finalized once
  epoch `N`'s own claim window (epoch `N`... i.e. the window for `N-1`) has passed. No first-claimer
  ordering advantage; all epoch-`N` claimers see identical `emissionsForEpoch(N)`.
- **System conservation**: `Σ userRewards <= emissionsForEpoch <= maxEmissions`; the unclaimed/
  haircut remainder is reclaimed/burned via `getUnclaimedRewardsForEpoch` on epochs `<= current-2`.
- **Zero-bonded-supply epochs** yield 0 claimable (`_userEligibleRewardsForEpoch` guards
  `userBalance == 0 || totalBalance == 0`).
- **Reentrancy**: `claimRewards` is `nonReentrant` and writes all state before the external
  `transfer`.
- **Historical ve lookups are correct**: the added `_find_timestamp_epoch` /
  `_find_user_timestamp_epoch` binary searches return the greatest checkpoint `<= t`, and
  `_balanceOf`/`_supply_at` decay forward from it; user and total are read at the SAME epoch-end
  timestamp, so the pro-rata denominator is consistent.

## Not covered / assumptions
- MultiVault internals (utilization metric definition, pool-ratio scaling of `totalAssets`, how it
  selects `previewWithdraw` vs `previewRedeem` on exits) are out of scope and assumed correct.
- SatelliteEmissionsController funding/burn mechanics (it must hold `maxEmissions` per epoch for the
  `getUnclaimedRewardsForEpoch` burn model to balance) are out of scope.
- Storage-layout/upgrade-gap correctness across the `ITrustBonding, PausableUpgradeable, VotingEscrow`
  linearization was eyeballed (both `__gap[50]` present) but not diffed against a prior deployed
  version.
