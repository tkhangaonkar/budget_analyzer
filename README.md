<p align="center"><img src="docs/icon.png" width="96"/></p>

# Budget Analyzer

An Android app that turns your **bank and UPI app statement PDFs** into a spending dashboard.
Add a short note when you pay by UPI (`groc`, `food`, `fuel`, `rent`…). At the end of the month,
import the statement PDF and the app works out where the money went. Cash spends can be added by voice
or by hand.

All data stays on your phone. The app has no account and no server, and it can't access the internet.

| Dashboard | Payments | Insights | Add by voice | Edit |
|---|---|---|---|---|
| ![](docs/screenshots/dashboard.png) | ![](docs/screenshots/payments.png) | ![](docs/screenshots/insights.png) | ![](docs/screenshots/voice.png) | ![](docs/screenshots/edit.png) |

## Install

1. Open the [latest release](../../releases/latest) on your phone.
2. Download `budget_analyzer.apk` and open it.
3. If Android asks, allow **Install unknown apps** for your browser or Files app.

A new APK is built automatically by GitHub Actions on every push to `main`.

## Features

- **Reads any statement table**: it finds the header row (Date, Details/Narration, Debit/Withdrawal,
  Credit/Deposit, Amount, Type, Status, Remarks, Payee, VPA, Balance…) and works out each column from
  the white space between them. Multi-line cells, dates wrapped over two lines, rows that continue onto the
  next page and newest-first statements are all handled. Statements without a table are read line by line.
  Password-protected PDFs are supported, and bank rows are checked against the running balance.
- **UPI app statements** (POP UPI, PhonePe and similar): failed or pending payments are skipped and the full
  Remarks text becomes the note.
- **Bank + UPI app = no double counting**: when the same payment appears in both statements, it's merged
  into one. The bank supplies the amount and balance; the app supplies the full note ("coffee" instead of
  SBI's "coff") and the full payee name. Import them in either order.
- **Add and edit transactions**: fix the amount, date, payee or note of any payment, or add cash spends by hand.
- **Add by voice**: say "spent 250 on groceries at DMart yesterday" or "tea 20 and auto 60", check the
  cards, and save. Typing in the same box works too.
- **Troubleshooting**: if a PDF can't be read, **Show what was read** lists the text the app found, so a
  new format can be supported quickly.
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

## Supported statements

Tested against these sample layouts (see `test/fixtures`):

- **SBI**: the YONO layout (`Value Date | Post Date | Details | Ref No | Debit | Credit | Balance`) and the
  older layout (`Txn Date | Value Date | Description | … | Balance`, with a cover page and "3 Oct 2026" dates).
- **POP UPI**: `Date | Payer VPA | Payee VPA | Payee Name | Amount | Type | Status | Remarks`.
- **PhonePe-style lists**: `Date | Transaction Details | Type | Amount`.

Other banks and apps (HDFC, ICICI, Axis, Google Pay, Paytm…) are read through the same header detection.
Scanned or photographed statements can't be read; the PDF needs to contain real text.

## Development

```bash
flutter pub get
flutter test        # parser, categorizer, analytics and UI smoke tests
flutter run
```

Code layout:

```
lib/parser/     PDF → positioned words → rows (statement_parser.dart), UPI narration parsing
lib/logic/      categorizer (tags, merchants, rules), analytics (summaries, insights, recurring),
                voice_parser (sentence -> transactions)
lib/data/       app state + JSON persistence, import / dedupe, CSV, backup
lib/ui/         screens
test/fixtures/  synthetic statements: SBI (YONO + classic), POP UPI, PhonePe-like; locked one uses 12345
```
