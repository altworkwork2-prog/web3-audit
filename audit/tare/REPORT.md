# Tare — слепой аудит прошедшего конкурса Sherlock (бенчмарк агента)

| | |
|---|---|
| Цель | Tare: onchain loan exchange, Avalanche, USDC; ERC-721 займы, ledger, ERC-7540 vault, Safe-модули |
| Код | github.com/sherlock-audit/2026-07-tare (scope `tare-io__tare-contracts` @ `b215321`) |
| Объём | 2 542 nSLOC (данные Sherlock), 13 основных контрактов |
| Конкурс | 20–29 июля 2026, 50 000 USDC, 1 200 заявок; **итог: 0 High, 0 Medium** |
| Метод | Слепое ревью: 3 параллельных evm-auditor по подсистемам, без доступа к результатам и вебу; forge build/test (1163/1163 PASS); PoC для кандидата Medium; сверка цитат с кодом ведущим аудитором |
| Дата | 2026-12-06 |

## Главный вывод

**Агент не выдал ни одной ложной High/Medium-находки** на кодовой базе, где 1 200 заявок участников конкурса дали 0 валидных High/Medium. Один кандидат помечен самим агентом как «Medium?» с низкой уверенностью — по правилам Sherlock он, вероятно, Low/невалиден (см. ниже).

Это проверка **точности** (нет ли ложных тревог), а не **полноты**: в коде не оказалось подтверждённых серьёзных багов, поэтому сколько настоящих багов агент пропускает, этот тест не показывает.

## Находки агента

| ID | Уровень (агент) | Оценка ведущего | Находка | Где |
|---|---|---|---|---|
| C-1 | Medium? (уверенность в severity низкая) | Low, вероятно невалидна по Sherlock | Front-run `SafeProxyFactory.createProxyWithNonce` с тем же initializer/salt блокирует `deploySmartAccount` (revert), Safe остаётся незарегистрированным в `isDeployedSmartAccount`. Средства не теряются. PoC проходит | `SmartAccountFactory.sol#L67-L84` |
| B-1 | Low | Low | `requestRedeem` требует ERC-20 allowance на shares даже для владельца/оператора — отклонение от ERC-7540 | `PortfolioVault.sol#L728-L744` |
| B-2 | Low | Low | После `setExchange` vault не может отменить свои офферы на старой бирже (только guardian `forceCancelOffer`) | `PortfolioVault.sol#L503-L511`, `#L569-L571` |
| A-1 | Low | Low/Info | Недоверенные borrower/investor пишут произвольные timestamps в состояние займа (`pay`, `fund`, `investorWithdraw`); onchain их никто не читает | `Loans.sol` |
| A-2 | Low | Info (принято в спецификации) | Перевод любого loan NFT в vault увеличивает `ownershipNonce` и перезапускает пересчёт NAV | `LoansNFT.sol#L169-L170`, `PortfolioVault.sol#L1096` |
| C-L1..3, B-I1..2, A-I1..2 | Low/Info | Info | fallbackHandler = 0 у Safe, нет проверки нуля в `TrustedCalls.addDelegate`, пауза `VaultShareToken` не блокирует переводы, расхождение SECURITY.md #19 с кодом (`LoansNFT` без pause) и др. | см. `findings/*.md` |

## Почему C-1 скорее всего не Medium
- Нет потери средств: перехваченный Safe создаётся с правильными владельцами и настройками жертвы.
- Это DoS онбординга, который бэкенд может обойти (другие параметры/приватный RPC), а каждая атака стоит атакующему газа. Правила Sherlock для DoS требуют длительной (>1 недели) или критичной по времени блокировки.
- Ни один контракт в scope не читает `isDeployedSmartAccount`.
Агент сам указал эти ограничения — это правильная калибровка.

## Что проверено и признано чистым (по отчётам специалистов)
- Сегрегация денег займов: каждый вывод проверяется против `ACC_CASH` своего займа; `createLedgerEntries` не трогает cash.
- Счётчики ERC-7540 (pending/claimable), округление в пользу vault, отсутствие кражи эскроу-shares.
- Пересчёт NAV по батчам: все изменения входных данных требуют idle-состояния; изменение владений перезапускает расчёт.
- LoansExchange: залоченный займ нельзя опустошить до продажи, один живой оффер на займ.
- Safe-модули: делегаты привязаны к конкретному Safe, только `Call` (без delegatecall), value = 0, allowance-учёт корректен.

## Ограничения
- slither/aderyn не установлены.
- `finding-verifier` не запускался: ни один кандидат не достиг подтверждённого Medium; цитаты C-1 и B-1 сверены с кодом вручную.
- Сравнение — только с итоговыми числами конкурса (0 H/M); тексты невалидных заявок не изучались.
- Тест не измеряет полноту поиска (recall).

## Файлы
- `findings/A-loans.md`, `findings/B-vault.md`, `findings/C-accounts.md` — полные отчёты специалистов
- `poc/C/test/FrontRun.t.sol` — PoC для C-1 (`forge test` в `poc/C`: PASS)
- `tools/` — вывод forge build/test
