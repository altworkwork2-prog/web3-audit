# Move checklist (Sui & Aptos)

## Abilities & types
- Structs representing value (coins, receipts, positions) without `copy`/`drop` where it
  would allow duplication or silent discard?
- Hot-potato structs (flash loan receipts) truly have no abilities so they must be consumed?
- Generic type parameters constrained/checked? Can an attacker pass `Coin<FakeToken>` where
  `Coin<USDC>` is expected (check `type_name` or phantom type binding to pool)?

## Capabilities & access control
- Admin/treasury caps: created once in `init`, transferred to the right address, never
  returned from a public function or stored in a shared object?
- Functions that should be admin-only take the cap by reference (`&AdminCap`)?
- `public(package)`/`friend` boundaries: is a sensitive function accidentally `public`?
- Aptos: `signer` checks (`signer::address_of(account) == @admin`), resource account
  `SignerCapability` storage and who can retrieve it.

## Sui object model
- Shared objects: every mutating entry checks the caller's rights (shared = anyone can pass it).
- Owned objects passed by value vs reference; object wrapping/unwrapping losing assets.
- `transfer::public_transfer` of objects with `store` — can users move objects that should be bound?
- Dynamic fields: key collisions, unbounded growth, orphaned assets on deletion.
- Versioning of shared objects after package upgrades (old package versions still callable?).
- Clock usage (`&Clock`) vs `tx_context::epoch` for time logic.

## Aptos specifics
- `acquires` and global storage access: can users create resources at addresses that break
  assumptions? `exists<T>` checks.
- Object model (`aptos_framework::object`): ownership transfer, `ExtendRef`/`DeleteRef` leaks.
- Fungible asset vs legacy coin dual handling; primary store assumptions.

## Math & economics
- u64 overflow aborts used for DoS; intermediate products in u128.
- Rounding direction in share math; precision loss; first-depositor inflation.
- Oracle (Pyth/Switchboard/Supra) staleness and confidence checks; AMM spot-price reliance.

## Upgrades
- Upgrade policy (compatible / additive / dep-only / immutable) and who holds `UpgradeCap`.
- New versions keep invariants for existing objects; migrations protected.
