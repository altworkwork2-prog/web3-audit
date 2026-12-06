# Slice B — PortfolioVault / NavCalculator / VaultShareToken / LoansExchange

## Summary

No valid High or Medium found in this slice. I traced every untrusted entry point (depositor, shareholder,
loan-NFT holder, exchange seller/buyer, arbitrary caller) against the ERC-7540 counters, the NAV formula and the
exchange offer lifecycle. Every value-moving path I found is either neutral to NAV, bounded by the trusted roles,
or already listed in SECURITY.md, the specs (vault.md "Deferred" rows, the single-entity staleness model, the NFT
donation restart) or the Pashov report (its #1 mid-batch sale is now fixed by the ownership-nonce restart).

Below are Low or Informational notes only.

---

### [LOW] `requestRedeem` needs an ERC-20 share allowance even when `msg.sender == owner` or is an approved operator
- Location: contracts/PortfolioVault.sol:L728-L744 (`requestRedeem`): `IERC20(address(shareToken)).safeTransferFrom(owner, address(this), shares)`
- Category: EIP deviation / UX
- Detail: OZ `ERC20.transferFrom` always spends allowance, so the call reverts unless `owner` has first approved
  the vault for the shares. This applies even when `msg.sender == owner`, and also when the caller is an operator
  set through `setOperator`. ERC-7540 says operator approval alone should be enough (no ERC-20 allowance). Funds are
  never at risk. Integrators that follow the EIP will see reverts until the owner adds an allowance.
- Impact: functional/EIP deviation only. No loss.
- Fix: in the vault, move shares with a share-token hook (e.g. a `MINTER/BURNER`-gated `vaultTransfer`), or spend
  allowance only when `msg.sender != owner && !isOperator`.
- Confidence: high that it behaves this way; low that it would be judged Medium.

### [LOW] `setExchange` leaves the vault's open sale offers on the old exchange with no way to cancel them from the vault
- Location: contracts/PortfolioVault.sol:L503-L511 (`setExchange`), L569-L571 (`cancelSaleOffer`)
- Detail: `cancelSaleOffer` always calls the *current* `exchange`. If the guardian rotates the exchange while the
  vault has an active offer on the old one:
  - the vault's loan NFTs stay locked to the old exchange;
  - the named buyer can still settle at the old price;
  - `collectCashflows` on those loans reverts, because `investorWithdraw` on a locked loan requires `msg.sender == unlocker`.
- The fix path is `forceCancelOffer` on the old exchange (guardian). This needs a trusted-role action, so Low at most.
- Fix: in `setExchange`, require that no vault offers are open (track the vault's open offer ids), or let
  `cancelSaleOffer` take an exchange address.

### [INFO] Pausing `VaultShareToken` does not freeze share transfers
- Location: contracts/VaultShareToken.sol:L144-L150 (`_update` has no `whenNotPaused`)
- Detail: `pause()` (from GuardianAccessControl) only gates `rescue*`. SHAREHOLDER_ROLE gating still applies, so
  the impact is limited to incident response expectations (SECURITY #19 family).

### [INFO] NFT-donation restart griefing (already accepted in vault.md "Restart-on-ownership-change is intentional")
- Any loan-NFT holder can `transferFrom` an NFT into the vault. This bumps `ownershipNonce(vault)`, which restarts an
  in-progress `updateNav` and makes `_requireFreshNav` revert. Each grief costs the attacker a whole loan NFT. The
  design accepts this. Not reported.

---

## Reviewed and found clean

- **ERC-7540 counters**:
  - `pendingDepositAssets`/`totalPendingDepositAssets` and `claimableRedeemAssets`/`totalClaimableRedeemAssets`
    always change together (request, cancel, approve, claim).
  - `approveDeposit` (`lastNav += assets`, shares minted to the vault) and `approveRedemption`
    (`lastNav -= assets`, shares burned) keep `lastNav/totalSupply` consistent for later approvals at the same
    snapshot. Rounding is floor and favours the vault.
- **Claim math**:
  - `deposit`/`mint`/`redeem`/`withdraw` cannot over-claim. Asset and share counters each drop by exactly the
    amount the user receives.
  - Paired emptiness holds: if `a < A` then `S - floor(a*S/A) > 0`, so no counter is left with dust while its
    partner is zero.
  - Claiming the full remainder always gives the exact residual. No stranded dust.
- **Request side**:
  - `requestDeposit`/`requestRedeem` can only be called by the owner or its operator.
  - The controller/receiver of a request is either a gift or blocked by the SHAREHOLDER gate.
  - `controller`/`receiver != vault` is checked. No one can take claimable shares that sit in the vault.
- **NAV finalize**: `balance + adj(pendingNav) - pending - claimable` cannot underflow without rescue (known #2).
  These all keep the balance at or above the reserved amount:
  - `approveRedemption` caps assets at `idleLiquidity`;
  - `fundLoans` and `acceptSaleOffer` cap spending at `idleLiquidity`;
  - claims and cancels lower the balance and the reserve together;
  - `_fundLoans` uses up its approval exactly.
- **Changes between batches**:
  - Approvals, `collectCashflows`, `fundLoans`, `acceptSaleOffer`, `add/removeLoansFromNav` and `transferLoans`
    all require an idle NAV.
  - Changes to NFT holdings and calculator config trigger a restart.
  - User requests, cancels and claims are NAV-neutral.
  - USDC donations only lose the donor money. On an approved deposit at a stale NAV the donor gets back `A + f*D`
    after paying `A + D`.
  - Per-loan ledger changes are documented (D-9 and the staleness model).
- **Swap-and-pop self-heal in `updateNav`**: it does not skip or double-count entries. The cursor does not advance
  on a removal, and the swapped-in element comes from the unprocessed tail.
- **NavCalculator**:
  - Per-loan value = `factor*(F - p) + (p - w_p) + (I - w_i)`. I checked this against the ledger sign rules in
    `getLoanValues` and `_getNetPayable`.
  - `collectCashflows` moves value at par from the loan side to vault cash, so NAV is unchanged.
  - Negative values are clamped to zero, `DoesNotExist` loans are skipped, and the function never reverts.
- **LoansExchange**:
  - At most one live offer per loan.
  - While a loan is locked, the seller cannot transfer it or call `investorWithdraw` (the unlocker gate), so a
    seller cannot drain a listed loan's cash before acceptance.
  - Offer ids are never reused.
  - `acceptOffer` checks the registration of both parties and sends NFTs before cash.
  - Cancel and force-cancel unlock cleanly; transfer clears the lock.
  - Expired or paused offers can be recovered with `forceCancelOffer`.
- **Vault as buyer**: `acceptSaleOffer` checks that the NFTs were delivered and that the price fits in idle cash.
  Its residual approval is known #25.
- **VaultShareToken**: mint/burn are limited to the vault, the shareholder gate applies to both parties, and
  `setVault` revokes mint/burn from the old vault. Known #17 and #31 cover the role edge cases.

## Not covered or limited

- No Foundry PoCs were written. None was needed: no candidate reached Medium.
- Loans/Ledger internals were only read where they touch NAV or the exchange (`getLoanValues`, `fund`,
  `investorWithdraw`, `applyWaterfall`, LoansNFT lock and nonce).
