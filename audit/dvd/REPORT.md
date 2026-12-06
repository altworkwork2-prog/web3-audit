# Damn Vulnerable DeFi v4 (Truster, Side Entrance, Naive Receiver) — отчёт об аудите (пробный прогон)

| | |
|---|---|
| Тип работы | Внутренний учебный аудит публичного учебного репозитория |
| Репозиторий | github.com/theredguild/damn-vulnerable-defi @ `64fddf9f96de2782f8868898d68673acb295119c` |
| Scope | 6 файлов, 337 строк: `src/truster/*`, `src/side-entrance/*`, `src/naive-receiver/*` |
| Язык | Solidity 0.8.25, Foundry |
| Дата | 2026-12-05 |
| Метод | Ручное ревью (субагент evm-auditor), forge build/test/lint, PoC на Foundry (локально) |

## Итог

Найдено 4 уязвимости. Каждая подтверждена проходящим PoC-тестом. В трёх случаях любой пользователь может полностью вывести средства пула.

| Severity | Кол-во |
|---|---|
| Critical | 3 |
| High | 1 |
| Medium / Low | 0 |
| Informational | 1 |

## Находки

### [C-01] TrusterLenderPool: произвольный вызов от имени пула позволяет вывести все DVT
**Severity:** Critical · **Статус:** подтверждено PoC · **Где:** `src/truster/TrusterLenderPool.sol#L20-L35`, строка 28

**Описание.** `flashLoan` выполняет `target.functionCall(data)` с адресом и данными, которые задаёт пользователь. Вызов идёт от имени пула. Проверка возврата сравнивает только баланс, разрешения (allowance) она не учитывает.

**Импакт.** Атакующий берёт заём на 0 токенов с `target = token` и `data = approve(attacker, max)`. Затем он вызывает `transferFrom` и забирает все 1 000 000 DVT. Для атаки достаточно одной транзакции, капитал не нужен.

**PoC.** `poc/scratch/test/Poc.t.sol::test_truster`: баланс пула становится 0, у атакующего 1 000 000 DVT.

**Исправление.** Убрать произвольный вызов. Использовать колбэк ERC-3156 на заёмщике (`borrower.onFlashLoan(...)`) и после него забирать токены через `transferFrom`. Если оставлять вызов, то `target` должен быть равен `borrower` и не должен быть равен `token`.

### [C-02] SideEntranceLenderPool: возврат флеш-займа через `deposit()` засчитывается как депозит
**Severity:** Critical · **Статус:** подтверждено PoC · **Где:** `src/side-entrance/SideEntranceLenderPool.sol#L35-L43`, в связке с `deposit` (L19-L24) и `withdraw` (L26-L33)

**Описание.** Флеш-заём считается возвращённым, если `address(this).balance` не уменьшился. Но ETH, возвращённый через `deposit()`, одновременно увеличивает `balances[attacker]`.

**Импакт.** Атакующий берёт заём на весь баланс, в `execute()` вызывает `deposit` и затем `withdraw()`. Так он выводит все 1000 ETH.

**PoC.** `test_sideEntrance`: баланс пула 0, у атакующего 1000 ETH.

**Исправление.** Блокировать `deposit` и `withdraw` во время флеш-займа (флаг или `nonReentrant` на всех трёх функциях). Альтернатива — учитывать возврат через отдельный счётчик `totalDeposits`, а не через баланс контракта.

### [C-03] NaiveReceiverPool: подмена отправителя через forwarder и `multicall` позволяет вывести чужие депозиты
**Severity:** Critical · **Статус:** подтверждено PoC · **Где:** `NaiveReceiverPool.sol#L86-L92` (`_msgSender`), `#L66-L73` (`withdraw`), `Multicall.sol#L9-L15`, `BasicForwarder.sol#L55-L75`

**Описание.** `_msgSender()` берёт последние 20 байт calldata, когда `msg.sender == trustedForwarder`. `multicall` делает `delegatecall` к самому себе. Внутри него `msg.sender` по-прежнему forwarder, а calldata — это элемент массива, полностью контролируемый атакующим.

**Импакт.** Атакующий подписывает своим ключом запрос к forwarder на вызов `multicall([withdraw(1000e18, attacker) ++ victim])`. Пул считает отправителем жертву, и атакующий забирает 1000 WETH депозита deployer.

**PoC.** `test_naive_spoofSenderViaForwarderMulticall`: у атакующего 1000 WETH, `deposits[deployer]` равен 0.

**Исправление.** В `multicall` при вызове через forwarder дописывать к каждому подвызову настоящего отправителя (так сделано в OpenZeppelin `Multicall` ≥ 5.0.1 с `_contextSuffixLength`). Другой вариант — запретить `multicall` при вызове через forwarder.

### [H-01] Кто угодно может разорить FlashLoanReceiver фиксированной комиссией
**Severity:** High · **Статус:** подтверждено PoC · **Где:** `NaiveReceiverPool.sol#L43-L64`, `FlashLoanReceiver.sol#L15-L40`

**Описание.** `flashLoan` можно вызвать от имени любого получателя. `onFlashLoan` проверяет только, что его вызвал пул, а инициатора (`initiator`) игнорирует. Каждый заём стоит получателю 1 WETH.

**Импакт.** Десять займов на 0 токенов, собранных в один `multicall`, списывают у получателя все 10 WETH в пользу `feeReceiver`. Пользователь теряет средства, а атакующему это ничего не стоит.

**PoC.** `test_naive_drainReceiverFees`: у получателя 0 WETH.

**Исправление.** В `FlashLoanReceiver.onFlashLoan` проверять `initiator == owner`. В пуле можно разрешить вызов `flashLoan` только самому получателю.

### [I-01] Непроверенные возвраты ERC20 `transfer` (forge lint)
DVT и solmate WETH при ошибке делают revert, поэтому сейчас риска нет. Для поддержки произвольных токенов стоит использовать `SafeTransferLib`.

## Чем это проверено
- Ручное ревью всех 6 файлов субагентом `evm-auditor`.
- 4 PoC в `poc/scratch/test/Poc.t.sol`, команда `forge test` в `poc/scratch`: 4 из 4 PASS.
- Шаг `finding-verifier` пропущен: все находки уже доказаны рабочими PoC.

## Ограничения
- slither и aderyn не установлены, поэтому статический анализ ограничен forge lint.
- Контракты вне scope (DamnValuableToken, библиотеки) не проверялись.

## Дисклеймер
Аудит ограничен по времени и не гарантирует отсутствия других уязвимостей.
