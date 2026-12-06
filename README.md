# web3-audit — агент для аудита криптопроектов (плагин Claude Code)

Агент для поиска уязвимостей в смарт-контрактах и dApp: **EVM/Solidity, Solana/Rust, Move (Sui/Aptos), веб-часть**.
Запускается командой `/web3-audit:audit` прямо в Claude Code.

## Пайплайн

```
(опц.) discovery — scripts/discover-defillama.sh: найти проекты по категории/TVL для изучения
        │          (только публичные данные DeFi Llama, без сканирования)
        ▼
/audit <цель>
  0. Правила работы  — подтверждение авторизации (контракт с клиентом / bug bounty / публичный код), scope
  1. Intake          — клон репо / загрузка верифицированного кода по адресу / разбор scope баунти
  2. Recon           — архитектура, роли, денежные потоки, инварианты; категория → классы уязвимостей → notes.md
  3. Инструменты     — forge, slither, aderyn, clippy, cargo-audit, sui/aptos test, npm audit, semgrep, gitleaks
  4. Специалисты     — параллельные субагенты (evm/solana/move/dapp) + чек-листы + база классов уязвимостей
  5. Проверка        — finding-verifier опровергает каждую находку; poc-engineer пишет PoC на локальном форке
  6. Отчёт           — audit/<цель>/REPORT.md: severity, файл:строка, PoC, исправление
```

**База знаний по уязвимостям** (`skills/audit/references/vuln-classes/`): как ломали реальные
протоколы по категориям — бриджи, AMM/DEX, лендинг, стейкинг/LST. Специалисты сверяют код с этими
паттернами. Пополняется по мере роста практики компании (перпы, волты, рестейкинг, RWA).

### Границы (важно для репутации и легальности)
- Агент читает **публичный** или переданный клиентом код и доказывает находки **только локально**
  (`anvil --fork-url`, локальный валидатор, Move-тесты). Он не шлёт транзакции в публичные сети и
  не атакует чужие продакшен-хосты.
- Активное тестирование чужой живой системы — только при наличии договора или bug-bounty-scope,
  который это покрывает. Чтение публичного кода ончейна в это не входит и разрешено.
- Найденная живая критичная уязвимость → ответственное раскрытие (программа проекта / SEAL 911),
  а не эксплуатация и не публикация деталей до фикса. Для аутрича к командам это же правило
  работает лучше формата «у вас дырка, платите»: сообщить, дать время, предложить фикс.

## Структура

```
.claude-plugin/marketplace.json      ← маркетплейс компании (для раздачи команде)
web3-audit/
  .claude-plugin/plugin.json
  skills/audit/SKILL.md              ← оркестратор (/audit)
  skills/audit/references/           ← правила работы, severity, шаблон отчёта, чек-листы EVM/Solana/Move/Web
  skills/audit/references/vuln-classes/ ← база классов уязвимостей по категориям протоколов
  agents/                            ← субагенты-специалисты, верификатор, PoC-инженер
  scripts/discover-defillama.sh      ← поиск проектов-кандидатов по DeFi Llama (публичные данные)
  scripts/check-tools.sh             ← какие инструменты установлены
  scripts/fetch-onchain-source.sh    ← код контракта по адресу (Etherscan v2 / Sourcify)
  scripts/run-static-tools.sh        ← прогон всех доступных анализаторов
```

## Установка

1. Положите эту папку в git-репозиторий компании (например, `github.com/<company>/claude-plugins`).
2. В Claude Code:
   ```
   /plugin marketplace add <company>/claude-plugins
   /plugin install web3-audit@secops-web3
   ```
   Для локальной проверки можно указать путь к папке: `/plugin marketplace add /path/to/this/folder`.
3. Установите инструменты (скрипт `web3-audit/scripts/check-tools.sh` покажет, чего не хватает):
   ```
   pipx install slither-analyzer solc-select
   curl -L https://raw.githubusercontent.com/Cyfrin/up/main/install | bash && cyfrinup
   brew install gitleaks cloc
   ```
   Для Solana нужны Rust, Solana CLI и Anchor, для Move — `sui` или `aptos`.
4. Переменные окружения:
   - `ETHERSCAN_API_KEY` — загрузка кода по адресу во всех EVM-сетях (без ключа используется Sourcify);
   - `RPC_URL` / `ETH_RPC_URL` — архивный RPC для форков в PoC.

## Примеры

```
/web3-audit:audit ./contracts
/web3-audit:audit https://github.com/client/protocol --lang en
/web3-audit:audit base:0x1234...abcd
/web3-audit:audit https://immunefi.com/bug-bounty/<program>/ --quick
```

## Что доработать дальше

- Добавить свои правила Semgrep и Slither-детекторы по прошлым находкам компании.
- Подключить базу прошлых отчётов (`references/past-findings/`), чтобы агент искал похожие баги.
- Добавить форматирование отчёта в фирменный PDF.
- Добавить Echidna/Medusa (фаззинг инвариантов) и Halmos (символьные тесты) для крупных проектов.
