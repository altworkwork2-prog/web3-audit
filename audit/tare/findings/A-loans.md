# Slice A — Loans / LoansLedger / LoansNFT / LoansAuth (+ ILoans, ILoansNFT, LedgerEntries)

## Result: no valid High/Medium found in this slice

I read every in-scope file in full and traced every entry point that an untrusted actor can reach
(Investor = NFT owner, Borrower, arbitrary caller), plus how they interact with LoansExchange and PortfolioVault.
I could not build a concrete loss, lock, or DoS path that fits the Sherlock High/Medium bar without
relying on a trusted role (Servicer/Admin/Guardian/Originator/PM) misbehaving, or that is not already
listed in SECURITY.md or the Pashov report.

## Low / informational notes

### [LOW] Untrusted caller-supplied timestamps are written to loan state (`pay`, `fund`, `investorWithdraw`)
- Location: contracts/Loans.sol `pay` (L298-L325, sets `lastPaymentDate = timestamp` and `updatedAt`), `fund` (L401-L434), `investorWithdraw`/`_processInvestorWithdrawal` (L852-L935, `data[loanId].updatedAt = timestamp`, entry timestamps)
- SECURITY.md #6 describes this as a design choice for the servicer. Here the borrower or investor, who are untrusted, can also write any `lastPaymentDate`/`updatedAt` and entry timestamp. No on-chain consumer reads them (grep: NavCalculator and PortfolioVault never read `updatedAt`/`lastPaymentDate`), so there is no on-chain impact. An off-chain delinquency engine that trusts `lastPaymentDate` could be misled. Low/Info.

### [LOW] Vault NAV/approval griefing by sending loan NFTs into the vault
- Location: contracts/LoansNFT.sol `_update` (L156-L182) bumps `ownershipNonce[to]`. PortfolioVault `_requireFreshNav` / `updateNav` restart when the nonce differs.
- Any loan-NFT holder can `transferFrom` a (possibly worthless, e.g. Closed/FullyPaid) loan into the vault. This bumps the vault nonce, so a NAV cycle in progress restarts and approvals revert until `updateNav` is run again. Each grief costs the attacker one loan NFT. Loan NFTs can only be minted by trusted originators, and recovery is just a re-run of `updateNav`. Low.

### [INFO] `servicerWithdraw` / `originatorWithdraw` with an empty array
- `currency.safeTransfer(address(0), 0)` runs and reverts on USDC. Harmless.

### [INFO] SECURITY.md #19 lists `LoansNFT` as having `pause()`, but LoansNFT has no pause
- NFT transfers and `lock` stay live while Loans is paused. No exploitable consequence found: money paths are on the paused Loans contract.

## Hypotheses examined and dismissed

1. **Cross-loan ACC_CASH drain:** dismissed. Every cash outflow goes `_createInternalEntry(loanId, ACC_CASH, …)`, and `_updateBalances` (LoansLedger L188-L191) requires that loan's own `ACC_CASH >= amount`. `createLedgerEntries` forbids touching ACC_CASH, and balance keys `(loanId<<8)|acc` are injective. Batch withdrawals add up per-loan amounts that were each checked against that loan's own cash. The `unchecked` sum in `investorWithdraw` cannot overflow because each term is ≤ the token balance.
2. **Batch-withdraw role confusion:** dismissed. `_requireBatchCaller` pins one servicer/originator for the whole batch. `investorWithdraw` pins the owner and the unlocker from the first loan, so mixed locked and unlocked loans revert. Duplicate IDs pay 0 the second time.
3. **Seller withdrawing cashflow from a listed (locked) loan to front-run the buyer:** dismissed. The unlocked path needs `unlocker == 0` for every loan in the batch. The locked path needs `msg.sender == unlocker` (the exchange). `lock` can't be re-pointed (`AlreadyLocked`). `approve` is blocked while locked. Transfers need `auth == unlocker`. `forceTransfer` refuses locked tokens.
4. **Getting unlocker rights without approval:** dismissed. `lock` needs `_isAuthorized` (OZ internal `_getApproved`, not the overridden `getApproved`). Operator abuse is known (SECURITY #1).
5. **Unlocker transfer bypass via the `_update` override:** dismissed. `auth` is replaced by 0 only when `auth == unlocker`. The lock clears on transfer (known #24). Mint and burn don't count as locked.
6. **Status-lifecycle bypass by untrusted actors:** dismissed. `fund` needs `Created`, exactly the commitment, and `alreadyFunded == 0`, and it pulls from the current owner (caller must be the owner or admin). `disburse` re-derives funding from the ledger. Every other status change belongs to the servicer or admin (trusted).
7. **Ledger cap logic (`_clearReceivableDebt`, `_processInterestPortion`, `refundBorrower`, `returnFunds`):** sign handling is consistent with Accounts.sol conventions. Only the trusted servicer or admin can reach these.
8. **Nonexistent / zero loanId:** dismissed. Role mappings are `address(0)`, status `DoesNotExist` fails the status modifiers, `ownerOf` reverts, and the batch paths check `loanId <= loanCount`.
9. **Address-book abuse by an arbitrary caller:** dismissed. Books only matter for originator, servicer, and exchange participants. `create` needs the caller to be the approved originator (or admin). Remaining servicer/admin abuse is known (#4, #5, #14, #21, Pashov #4).
10. **Vault `_fundLoans` pulling from a non-vault owner:** dismissed. `fund` requires the caller to be the owner or admin, so the vault can't fund a loan it doesn't own.
11. **Reentrancy:** dismissed. USDC has no hooks, mint uses `_mint`, the money paths are `nonReentrant`, and only guardian-gated `forceTransfer` calls `onERC721Received`.
12. **Rounding:** not applicable. There is no division in the slice.

## Not covered / limits
- No Foundry PoC was written because no candidate needed confirming. Conclusions come from manual tracing.
- PortfolioVault, LoansExchange, and the Safe modules were read only where they touch this slice.
