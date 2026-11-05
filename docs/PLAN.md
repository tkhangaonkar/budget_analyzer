# Budget Analyzer: plan for reliability, dark redesign and safer tooling

Status: proposal, based on `main` at `4013196`. `flutter analyze` and `flutter test` pass at that commit.
File:line references point at that commit. Items marked **(verified)** were reproduced with a throwaway
test. The other items were confirmed by reading the code.

---

## A. Reliability for daily use

### A1. Bugs and crash risks

| # | Sev | Where | What fails |
|---|-----|-------|------------|
| 1 | **high** | `lib/data/app_state.dart:102-121`, `:134-137`; `lib/ui/more_screen.dart:110` | Restoring any JSON map that is not a backup (for example, `{}` or another app's export) runs `fromJson`, which clears every list and then saves. All data is wiped and the user sees "Backup restored". A malformed backup fails partway through and leaves half-replaced state in memory, and the next save writes that state to disk. |
| 2 | **high** | `app_state.dart:81-87` and `:123-129`; `lib/models/models.dart:187` | `load()` swallows a decode error and continues with empty data. The next `save()` then overwrites the unreadable file. A single bad field (for example, an unknown `kind` name from a newer build, which makes `byName` throw) loses everything with no warning. |
| 3 | **high** | `lib/logic/categorizer.dart:206-209`; set from `lib/ui/txn_sheet.dart:67,161` | A payee rule's kind is applied whatever the direction of the payment. Suppose a friend pays you back and you mark it as a Refund with "Remember" on, which is the default when there is no note. Later debits to that friend then classify as `refund` and reduce spending **(verified)**. That debit then shows kind `refund`, which is not in the edit screen's dropdown items (`txn_edit_screen.dart:198-205`), so the edit screen hits an assert in debug builds. |
| 4 | medium | `app_state.dart:123-130` | Every `save()` writes the same `budget_data.json.tmp` and does not serialise the writes. Fast actions (double-tapping voice Save, toggling a kind) can interleave two writes, which corrupts the JSON. Item 2 then turns that into total data loss. |
| 5 | medium | `lib/main.dart:110,123` | LockGate: when the user cancels the biometric prompt, `setState(_unlocked=false)` triggers a rebuild. The rebuild schedules `_auth()` again in a post-frame callback, so the prompt reappears in a loop and the user can never rest on the lock screen. |
| 6 | medium | `lib/ui/import_flow.dart:108` with `lib/ui/add_menu.dart:41`, `main.dart:173` | "Categorize now" does nothing after an import started from the Add FAB. The FAB passes `HomeShell`'s own context, and `findAncestorStateOfType<HomeShellState>()` skips the element it is called on. It works only when the import starts from More. |
| 7 | medium | `categorizer.dart:211-212` | `CHARGE`/`FEE` match as substrings, so "AIRTEL RECHARGE" and "CAFE COFFEE DAY" (with no note) go to Bank Charges **(verified)**. |
| 8 | medium | `categorizer.dart:181-186` (keys `:68 tea`, `:112 'vi '`, `:147 lic`) | Merchant keywords match as substrings: "Ravi Kumar" goes to Bills and "Public Store" goes to Investments **(verified)**. "Steam" or "Team" goes to Food. |
| 9 | medium | `lib/parser/narration.dart:62` | A payee name that contains `/` (common `M/S SHARMA STORES`) shifts every field. The upiId becomes the bank code `YESB` **(verified)**, so `payeeKey` becomes `upi:yesb`, which every YESB payee shares. "Remember" then recategorises unrelated payees. The VPA also becomes the note. |
| 10 | medium | `lib/parser/statement_parser.dart:906-917` | With a single Amount column, no Type column, no sign and no Balance column (a typical UPI-app export), direction defaults to debit. Money received is counted as spending, and the "fixed by balance" step cannot run. |
| 11 | medium | `statement_parser.dart:1066-1069`, `:1074-1082` | Line strategy: a dated "Opening/Closing balance 12,345.00" line with one amount becomes a ₹12,345 **debit**. A line with no non-zero amount before the balance becomes a 0/0 row, which `importParsed` stores as a ₹0 income. The table strategy guards against this at `:919`, but the line strategy does not. |
| 12 | medium | `lib/logic/voice_parser.dart:283` | The parser takes the *first* number and not the amount ("bought 2 shirts for 1500" gives ₹2) **(verified)**. The comment above that line says "take the largest". |
| 13 | medium | `voice_parser.dart:107` | The words `got`/`get` mark a credit, so "got vegetables 200" is saved as +₹200 income **(verified)**. |
| 14 | medium | `voice_parser.dart:153-161` | "on 3 movie tickets" is read as the date "3rd" **(verified)**. "on 30th" said in early March builds `DateTime(y, 2, 30)`, which becomes 2 Mar **(verified)**. |
| 15 | low | `categorizer.dart:174-176` | The prefix fallback in `categoryForNote` sends "pet food" to Fuel and "sales" to Salary **(verified)**. |
| 16 | low | `statement_parser.dart:1055-1058` | Any line-strategy row whose text contains "pending", "failed" or "declined" (for example, the note "pending rent") is silently dropped and counted as failed. |
| 17 | low | `app_state.dart:176` | `_findMatch` gives +2 for any shared name token of 3 or more characters ("store", "pvt", "the"). Two different same-amount, same-day payments from bank and app can merge. |
| 18 | low | `lib/ui/voice_screen.dart:147-158` | Save has no in-flight guard, so a double tap adds the same transaction twice. "Undo" calls `setState` after an `await` without a `mounted` check. |
| 19 | low | `lib/ui/dashboard_screen.dart:414` | `months[v.toInt()]` is used in a chart callback with no bounds guard. This is the same class of bug as the pie `-1` fix. |
| 20 | low | `lib/logic/analytics.dart:353-360` | With weekday spend at 0 and weekend spend above ₹1000, the insight text reads "Weekends cost you Infinity× more". |
| 21 | low | `lib/ui/transactions_screen.dart:44` with `app_state.dart:320,352` | Manual notes keep their case but the search query is lowercased, so searching "coffee" misses the note "Coffee". |
| 22 | low | `lib/ui/budgets_screen.dart:63` | `double.tryParse` accepts "NaN" and "Infinity". The budget is stored, then `jsonEncode` throws inside `save()` as an unhandled error. |
| 23 | low | `main.dart:40` | `state.load()` is neither awaited nor guarded. If the documents directory is unavailable, the app shows a spinner forever. |

### A2. Fixes, in brief
- **Persistence (1, 2, 4, 23).** Parse into a fresh `AppState` snapshot and swap it in only after success. Validate that `v` and `txns` are present before restoring. Before replacing a file, keep `budget_data.json.bak`. On a failed load, rename the bad file to `budget_data.corrupt-<ts>.json` and show a banner instead of saving over it. Serialise saves through a single `Future` chain. Make `Txn.fromJson` tolerant: an unknown kind becomes `expense`.
- **Categorizer (3, 7, 8, 15).** Apply a rule's kind only when it fits the direction (debit gives expense or transfer; credit gives income, refund or transfer). Match merchant and bank keywords on word boundaries (`\bvi\b`, `\blic\b`, `\bCHARGES?\b`, but not `RECHARGE`). Make the prefix fallback require `n.length >= 4`.
- **Parser (9-11, 16).** Anchor `_upiRe` from the right, using `/<bank>/<vpa>/<note>$`, so the payee may contain `/`. Skip "opening/closing balance" and "B/F" rows, and rows with a zero amount, in the line strategy. For an amount column with unknown direction and no balance, emit a warning and use `_directionFromText` over the whole row, including the Type column.
- **Voice (12-14).** Prefer the number next to a money cue (₹, rs, "for N", the last number), not counts followed by a noun. Drop `got`/`get` unless they are followed by "from", "salary", "back" or "refund". Accept `on N` as a date only with an ordinal or a month word. Validate the day against the target month.
- **UI (5, 6, 18, 19).** LockGate asks automatically once per lock and offers only a button after a cancel. Pass a context under `HomeShell`, or a callback, to `importStatement`. Add a busy flag for voice saves. Use `safeIndex` in chart callbacks.

### A3. Missing tests (no current test covers these behaviours)
- Persistence: a corrupt file on `load`, restoring foreign or malformed JSON, two concurrent `save()` calls, and an unknown enum value.
- Categorizer: substring false positives (items 7, 8, 15) and a rule kind against the payment direction (item 3).
- Merge: same amount and day but different payees must stay separate. Also: bank plus two apps, re-importing after a merge, and `deleteAccount` on a merged transaction.
- Parser: the line strategy with opening and closing balance lines, a single amount column without type or balance, a newest-first statement whose rows are all on one date, and an `M/S` payee narration.
- Voice: a count plus an amount, "got …", "on N <noun>", month-end dates, and "one fifty".
- UI: the Add → Import → "Categorize now" route, a cancelled LockGate prompt, out-of-range bar and title indices (only the pie is tested in `test/pie_tap_test.dart`), and budget dialog input.
- Analytics: zero weekday spend, and `buildInsights` for a past month or a month with no previous month.

---

## B. Redesign: minimal, premium dark fintech

Reference: a deep navy background with a blue radial glow, glass cards, a thin-weight hero amount, pill
actions and a floating icon-only pill nav. The design is dark-first, light remains a supported theme,
and it stays on Material 3 with **no new packages**. It uses system Roboto with weights 300 and 600 and
`FontFeature.tabularFigures()`. `google_fonts` is ruled out because the app has no internet permission.

### B1. Token and widget layer: `lib/ui/theme.dart` (new, the only file allowed raw colours)
- **`AppTokens extends ThemeExtension`**, with `dark` and `light` instances:
  - Background `#05070F`, with a navy glow (`#0B1A3A` to `#1846C8` at 25%).
  - Surface glass: white at 6% (dark) or navy at 4% (light). Card border: white at 10% on a 1px stroke.
  - Primary electric blue `#2F7BFF`, with the gradient `#3B82F6` to `#1D4ED8` to `#4F46E5`.
  - Text levels hi/mid/lo (`#F5F7FF`, 64%, 40%). Success `#2BD47D`, danger `#FF5C6C`, warn `#FFB648`.
  - Radii 12/20/28/999, spacing 4/8/12/16/24, and a chart palette of 6 blues plus a cyan accent.
- **`buildTheme(Brightness)`** returns a `ThemeData`: `ColorScheme.fromSeed` overridden from the tokens, and
  transparent scaffold and app bar. It also styles cards, sheets, dialogs, `SegmentedButton`, chips,
  inputs (filled, pill radius), `FilledButton` and `SnackBar`. Text styles include `heroAmount` (w300, 44),
  `amount` (w600, tabular) and `caption`.
- **Widgets** (all small and stateless, with a widget test each):
  - `GlowBackground` is a radial gradient behind the whole app, applied once in `MaterialApp.builder`.
  - `GlassCard` replaces `SectionCard`, with the same API (title, trailing, padding). It uses a translucent fill and a 1px border, with no `BackdropFilter` in lists for performance.
  - `GradientButton` is the primary CTA. `PillButton` is the quick-action button (icon and label, glass).
  - `PillNavBar` floats with a margin of 16, is icon-only with a tooltip and Semantics label, and draws a glowing circle on the selected tab. It keeps the `selectedIndex`/`onSelected` API.
  - `HeroAmount(value, delta)` renders the rupee part at full opacity and `.paise` at 40%. Below it, a small green or red chip such as "▼ 12% vs Sep".
  - `Sparkline(List<double>)` is a `CustomPainter` with a 1.5px gradient stroke and no axes.
  - `IconBadge` is a round tinted category icon. `MoneyText` handles sign and colour for amounts.
  - `safeIndex<T>(List<T>, int)` is a guard used by every chart callback.
- **Analytics helper** (pure function, unit tested):
  - `categoryTrend(txns, categoryId, endMonth, n: 6) → List<double>` in `analytics.dart`.
  - `monthToDateDelta(cur, prev, today)` compares like for like: this month to date against the same days last month.
- `main.dart` changes to `theme: buildTheme(light)`, `darkTheme: buildTheme(dark)` and
  `themeMode: ThemeMode.dark` by default. A setting in More offers Dark, Light or System, stored in
  AppState JSON as `theme`.

### B2. Screen-by-screen migration
| Screen / file | Changes |
|---|---|
| Shell (`main.dart`) | `NavigationBar` is replaced by `PillNavBar`, with `extendBody: true`. The Add FAB is removed from the Dashboard, where the quick actions replace it, and becomes a small gradient FAB on Payments only. The `ErrorWidget` and lock screen are restyled with tokens. The lock screen gets a centred glyph and a `GradientButton`. |
| Welcome (`welcome_screen.dart`, new, optional) | Shown on first run, controlled by an `onboarded` flag in the AppState JSON. It has a glow graphic, the headline "Know where your money went", and three short dots or pages (Import PDF, Notes → categories, Private on device). It ends with the actions "Import statement" (gradient) and "Skip". |
| Dashboard | The header shows the month chip and the account filter as glass pills. **`HeroAmount`** shows "Spent this month" with the vs-last-month delta. A row of three `PillButton`s offers **Import PDF, Voice and Add**, called with a context under the shell, which fixes A1-6. The three stat cards become a single glass row (Received, Saved). The donut is restyled: a thin ring, the blue palette, the hole showing total or the selected slice, and `safeIndex`. Category rows show an icon badge, the name with a grey subtitle ("12 payments · 18%"), a right-aligned amount and a **6-month sparkline**. Insights shows the top 3 as glass rows. Daily and 6-month charts use gradient bars with no grid, a dim baseline, a glass tooltip, and spent in blue with received in cyan. Top payees use the same row style. |
| Payments (`transactions_screen.dart`, `TxnTile`) | Glass search pill, glass filter chips and sticky day headers in the lo colour. `TxnTile` gets an icon badge, payee and grey subtitle, and a `MoneyText` amount (debit in hi colour, credit in green). It keeps `ListTile` semantics. The empty state is restyled. |
| Txn sheet (`txn_sheet.dart`) | A glass bottom sheet with a large amount at the top and chips as glass pills. The category picker becomes a grid of icon badges. Destructive actions stay in red text. |
| Edit/Add (`txn_edit_screen.dart`) | A big centred amount input with dimmed paise, segmented spent/received pills, and a glass list for date, category, counts-as and account. Save becomes a `GradientButton`. |
| Voice (`voice_screen.dart`) | User bubbles use the blue gradient and bot bubbles use glass. The mic is a glowing round gradient button. Draft cards use `GlassCard` with `PillButton` actions. |
| Budgets | The total budget is a `HeroAmount` showing amount left, with a gradient progress bar. Category rows match the Dashboard rows, with the progress bar in place of the sparkline. Dialogs use the themed inputs. |
| Insights | Level icons become tinted round badges. The category-trend `DataTable` becomes rows with a sparkline and the last 4 values. Repeating payments use list rows. |
| More (+ tags, accounts subscreens) | Grouped glass sections, with a new Appearance setting (Dark/Light/System). The add-category dialog palette moves to tokens. |
| Import flow (`import_flow.dart`, `add_menu.dart`) | The progress, password and result dialogs are restyled. The add menu becomes a glass sheet with three large pill rows. `ImportDebugScreen` uses a monospace glass card. |
| Common (`common.dart`) | `SectionCard` becomes a thin alias of `GlassCard` during migration and is then removed. `MonthBar` becomes a glass pill with chevrons. `BudgetBar` gets a gradient fill. `levelColor` uses tokens. |

Charts: one `ChartStyle` helper in `theme.dart` builds the fl_chart touch, tooltip, titles and border
data, so the three charts share it. Category colours keep their identity, but the dark theme reads them
through `tokens.categoryColor(int)`, which nudges luminance and saturation for contrast on navy.

Acceptance for B: every tab renders in dark and light (`test/dash_scenarios_test.dart` already runs
both). The goldens are regenerated with `SHOTS=1 flutter test --update-goldens test/ui_smoke_test.dart`,
then copied to `docs/screenshots/`. No raw `Color(0x…)` or `Colors.*` appears outside `theme.dart`
(see C3).

---

## C. Environment: making future agent work safe by default

1. **`analysis_options.yaml`**
   - Add `formatter: page_width: 120`. The code is already formatted at 120, so plain `dart format` now rewrites all 27 files.
   - Turn on `strict-casts`, `strict-inference` and `strict-raw-types`.
   - Enable these lints: `unawaited_futures`, `avoid_dynamic_calls`, `cancel_subscriptions`, `close_sinks`, `prefer_final_locals`, `always_declare_return_types`, `avoid_print`, `use_build_context_synchronously` (as an error), `unnecessary_await_in_return`, `prefer_const_constructors`.
   - Fix the fallout in the same work package.
2. **`tool/check.sh`**, the single gate: `dart format --set-exit-if-changed lib test tool`, `flutter analyze --fatal-infos`, then `flutter test`. Agents and CI both run it.
3. **`test/standards_test.dart`** is a cheap architectural guard with no extra dependency. It fails if `lib/ui/**` other than `theme.dart` contains `Color(0x`, `Colors.` (except `Colors.transparent`) or `FontWeight.w` (use text styles). It also fails if a chart `getTitlesWidget`, `touchCallback` or `getTooltipItem` body indexes a list without going through `safeIndex` (a regex check, to keep it simple).
4. **`CODING_STANDARDS.md`** (root) covers:
   - Colours and sizes come only from theme tokens, and new widgets go in `theme.dart`.
   - Guard every index that comes from a chart, list or `firstWhere`, using `safeIndex` or `firstOrNull`.
   - Never `!` on maps from JSON.
   - Persistence changes need a load/save round-trip test.
   - `await` plus `context.mounted` after every async gap.
   - Parser and categorizer changes need a fixture or table test.
   - Run `tool/check.sh` before committing.
   - Keep one feature per PR, and do not commit to `main`.
5. **`.github/workflows/pr-check.yml`** runs on `pull_request` (and `workflow_dispatch`) with `permissions: contents: read` and `concurrency` set to cancel-in-progress. It uses the same Java and Flutter pins as `build-apk.yml` (3.47.9). Steps: `pub get`, `tool/check.sh`, then `flutter build apk --debug`. It uploads the debug APK and any `test/failures/` goldens as artifacts. It uses **no secrets and no release step**, so fork PRs are safe.
6. `build-apk.yml` keeps publishing on push to `main`. It gains `paths-ignore: ['docs/**', '**.md']` so plan and doc commits do not cut a release, and it calls `tool/check.sh` instead of separate analyze and test steps.

---

## Work packages (in order; each is one PR, "done when" includes `tool/check.sh` green)

| WP | Scope (files) | Done when | Parallel? |
|----|---------------|-----------|-----------|
| **1. Tooling gate** | `analysis_options.yaml`, `tool/check.sh`, `CODING_STANDARDS.md`, `.github/workflows/pr-check.yml`, `build-apk.yml` paths-ignore, plus lint fallout across `lib/` | The PR workflow runs on its own PR and uploads a debug APK. Analyze is clean with the new lints. No release is created. | First (it touches many files). Merge it before the others. |
| **2. Persistence safety** (A1-1, 2, 4, 22, 23) | `app_state.dart`, `models.dart`, `main.dart` (load guard), `more_screen.dart` (restore message), `test/persistence_test.dart` | Tests show: a foreign or malformed backup leaves data intact; a corrupt file is kept aside and never overwritten; 20 concurrent saves produce valid JSON; an unknown enum loads. | Parallel with 3 and 4. |
| **3. Categorizer and merge** (A1-3, 7, 8, 15, 17) | `categorizer.dart`, `app_state.dart` `_findMatch` only (coordinate with WP2: different methods), `test/categorizer_test.dart` | Table tests cover the verified cases (Ravi, Public, RECHARGE, COFFEE, pet food, rule direction, generic-token merge). | Parallel with 4. Rebase on WP2 if both touch `app_state.dart`. |
| **4. Parser and voice** (A1-9 to 14, 16) | `narration.dart`, `statement_parser.dart`, `voice_parser.dart`, `test/parser_edge_test.dart`, `test/voice_test.dart` | New synthetic-word tests (no new PDFs needed) for M/S, opening balance, the amount-only column and pending notes. Voice cases 12-14 pass. Existing fixtures are unchanged. | Parallel with 2 and 3. |
| **5. UI correctness** (A1-5, 6, 18, 19, 20, 21) | `main.dart` LockGate, `import_flow.dart`, `add_menu.dart`, `voice_screen.dart`, `dashboard_screen.dart:414`, `analytics.dart` weekend, `transactions_screen.dart` search | Widget tests cover: a cancelled auth does not re-prompt; Add → Import → Categorize opens the filtered Payments; a voice Save double tap adds one transaction. | After 1. Do before 7 or fold into it. It conflicts with 7-9 on screens, so keep it short. |
| **6. Theme layer** | `lib/ui/theme.dart` (new), `analytics.dart` (`categoryTrend`, `monthToDateDelta`), `main.dart` theme wiring only, `test/theme_widgets_test.dart`, `test/standards_test.dart` (allow-list of existing files at first) | All widgets render in both brightnesses. Helpers are unit tested. The app looks the same apart from the background and palette. | Parallel with 2, 3 and 4 (it touches different files). |
| **7. Shell, nav and Dashboard** | `main.dart` shell, `dashboard_screen.dart`, `common.dart`, `welcome_screen.dart` (optional), `ui_smoke_test.dart` | Pill nav, hero, quick actions, sparklines and restyled charts are in. The pie and smoke tests pass. Goldens are regenerated. `dashboard_screen.dart` and `common.dart` are removed from the standards allow-list. | After 6. |
| **8. Payments, sheet and edit** | `transactions_screen.dart`, `txn_sheet.dart`, `txn_edit_screen.dart` | These are restyled with tokens only and removed from the allow-list. The smoke test passes, including the `Remember for Netflix` and `Edit transaction` finds. | After 6. Parallel with 9 and 10. |
| **9. Budgets and Insights** | `budgets_screen.dart`, `insights_screen.dart` | These are restyled, the trend sparklines are added, and the files are removed from the allow-list. | Parallel with 8 and 10. |
| **10. Voice, More and Import** | `voice_screen.dart`, `more_screen.dart`, `import_flow.dart`, `add_menu.dart` | These are restyled, the Appearance setting persists, and the allow-list is empty. | Parallel with 8 and 9. |
| **11. Docs refresh** | `README.md`, `docs/screenshots/*` | The screenshots match the new UI. | Last. |

Parallel lanes once WP1 has merged: **Lane A**: WP2 then WP3 (both touch `app_state.dart`, so in
sequence). **Lane B**: WP4. **Lane C**: WP6, then WP7, then WP8, WP9 and WP10 fan out (each owns
distinct screen files). WP5 should land before WP7 or be folded into it, because both edit
`main.dart` and `dashboard_screen.dart`.
