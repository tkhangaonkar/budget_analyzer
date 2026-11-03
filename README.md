<p align="center"><img src="docs/icon.png" width="96"/></p>

# Budget Analyzer

An Android app that turns your monthly **bank statement PDF** into a spending dashboard.
Add a short note when you pay by UPI (`groc`, `food`, `fuel`, `rent`…). At the end of the month,
import the statement PDF and the app works out where the money went.

All data stays on your phone. The app has no account and no server, and it can't access the internet.

| Dashboard | Payments | Insights | Edit a payment |
|---|---|---|---|
| ![](docs/screenshots/dashboard.png) | ![](docs/screenshots/payments.png) | ![](docs/screenshots/insights.png) | ![](docs/screenshots/sheet.png) |

## Install

1. Open the [latest release](../../releases/latest) on your phone.
2. Download `budget_analyzer.apk` and open it.
3. If Android asks, allow **Install unknown apps** for your browser or Files app.

A new APK is built automatically by GitHub Actions on every push to `main`.

## Features

- **Reads the statement PDF**: works on the table layout itself, so long multi-line "Details" cells
  and rows that continue onto the next page come out right. Password-protected PDFs are supported.
  Each row is checked against the running balance.
- **Reads UPI notes**: SBI keeps only the **first 4 letters** of your note
  (`grocery` → `groc`, `juice` → `juic`), so tags are matched on 4 letters.
- **Auto-categorization**, in priority order:
  1. Your note (`lunc`, `coff`, `juic` → Food; `groc` → Groceries …)
  2. Payees you taught it ("Remember for Shukriya")
  3. Bank keywords (ATM, charges, interest, salary, EMI)
  4. Merchant names and UPI IDs (Swiggy, BigBasket, Netflix, HPCL …)
- **Dashboard**: spent / received / saved, category donut with change vs last month,
  daily spending, 6-month trend, top payees.
- **Budgets**: an overall limit and per-category limits with progress bars. Suggested limits come
  from your recent average.
- **Insights**: over budget, on track to overshoot, categories up or down vs last month,
  small payments adding up, weekend vs weekday, savings rate, largest payment, new repeating payments.
- **Repeating payments**: subscriptions, rent and EMIs are detected after two months of data.
- **Refunds and own transfers**: refunds reduce a category's spending; transfers between your
  own accounts are left out.
- **Duplicate-safe imports**: re-importing a statement, or one with an overlapping period, skips rows
  already imported.
- **Multiple banks and accounts** in one dashboard, with a per-account filter.
- **CSV export** for Excel, **backup / restore** (JSON), and an optional **fingerprint lock**.

## Note tags cheat-sheet

Use short tags whose first 4 letters are unique:

| Category | Tags |
|---|---|
| Food & Drinks | `food` `lunc` `dinn` `brea` `snac` `coff` `tea` `juic` |
| Groceries | `groc` `vege` `frui` `milk` |
| Transport | `auto` `cab` `bus` `trai` `metr` |
| Fuel | `fuel` `petr` |
| Shopping | `shop` `clot` `shoe` |
| Bills & Recharge | `bill` `rech` `wifi` `elec` `gas` |
| Rent & Home | `rent` `maid` `hous` |
| Health | `medi` `doct` `phar` `gym` |
| Entertainment | `movi` `netf` `trip` `part` |
| Family & Friends | `mom` `dad` `frie` `gift` `lend` |

You can add your own tags in the app under **More → Note tags**. Notes the app doesn't recognize
are listed there so you can map them with one tap.

## Supported banks

- **SBI**: built and tested against the current SBI statement layout
  (`Value Date | Post Date | Details | Ref No | Debit | Credit | Balance`).
- **Other banks** (HDFC, ICICI, Axis …): the reader finds the table by its header
  (Date / Narration / Withdrawal / Deposit / Balance), so many layouts work, but they haven't been tested.

## Development

```bash
flutter pub get
flutter test        # parser, categorizer, analytics and UI smoke tests
flutter run
```

Code layout:

```
lib/parser/     PDF → positioned words → rows (statement_parser.dart), UPI narration parsing
lib/logic/      categorizer (tags, merchants, rules) and analytics (summaries, insights, recurring)
lib/data/       app state + JSON persistence, import / dedupe, CSV, backup
lib/ui/         screens
test/fixtures/  synthetic SBI-style statements (plain and password-protected, password 12345)
```
