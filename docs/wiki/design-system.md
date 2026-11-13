# Design system (theme tokens and shared widgets)

Source: [docs/PLAN.md](../PLAN.md) section B1 and work package 6; implementation in
tkhangaonkar/budget_analyzer@246a7cf on branch `wp-lane-c` (2026-11-05). Style reference: an image the owner shared
on 2026-11-05 (dark navy, soft blue radial glow, electric-blue gradients, glassy rounded cards, thin hero amount,
pill buttons, floating pill nav). Only the style was taken from it.

## Tokens (as of tkhangaonkar/budget_analyzer@246a7cf)

- `lib/ui/theme.dart` holds `AppTokens`, a `ThemeExtension` with `AppTokens.dark` and `AppTokens.light`. Widgets
  read it with `AppTokens.of(context)`.
- Dark: background `#05070F`; radial glow `#1846C8` into `#0B1A3A`; glass card fill blue-white at 6% with a 1px
  blue-white border at 12%; opaque `sheet` `#0C1327` for sheets, dialogs, menus and the nav; primary `#2F7BFF`;
  CTA gradient `#3B82F6 → #1D4ED8 → #4F46E5`; text hi `#F5F7FF`, mid 64%, lo 40%; success `#2BD47D`,
  danger `#FF5C6C`, warn `#FFB648`; cyan accent `#22D3EE`; chart palette of 6 blues plus the cyan.
- Light: background `#F3F6FC`, a faint blue glow, navy-4% glass, white sheets, darker success/danger/warn for
  contrast.
- Radii `rSm 12`, `rMd 20`, `rLg 28`, `rPill 999`; spacing `s1 4`, `s2 8`, `s3 12`, `s4 16`, `s6 24`.
- Text styles: `heroAmount` (44, w300, tabular figures), `amount` (w600, tabular), `title`, `label`, `caption`.
- `categoryColor(argb)` keeps a category's hue but lifts its lightness on the dark background.
- `buildTheme(Brightness)` builds `ThemeData` from the tokens: transparent scaffold and app bar, glass cards,
  opaque sheets and dialogs, pill chips, segmented buttons, filled buttons and inputs, floating snack bars,
  flat FAB.
- `main.dart` uses `buildTheme` for both brightnesses with `themeMode: ThemeMode.dark` by default and wraps every
  route in `GlowBackground` through `MaterialApp.builder`. `BudgetApp(themeMode:)` lets tests render the light theme.

## Widgets (as of tkhangaonkar/budget_analyzer@246a7cf)

`GlowBackground`, `GlassCard` (same API as `SectionCard`, plus `onTap`, no `BackdropFilter`), `GradientButton`,
`PillButton`, `PillNavBar` + `PillNavItem` (icon-only, tooltip and Semantics label per tab, glowing gradient circle
on the selected tab, keeps the `selectedIndex`/`onSelected` API), `HeroAmount` (dimmed paise, change chip with an
arrow icon), `Sparkline` (1.5px gradient stroke, no axes), `IconBadge`, `MoneyText`, `ChartStyle` (shared fl_chart
tooltip, baseline and bar gradient), and `safeIndex`. `lib/logic/analytics.dart` gained `categoryTrend` and
`monthToDateDelta` for sparklines and the hero delta. Tests: `test/theme_widgets_test.dart` (each widget in both
brightnesses) and `test/analytics_helpers_test.dart`.

## Rules

- Only `lib/ui/theme.dart` may use `Color(0x…)`, `Colors.*` (other than `Colors.transparent`) or `FontWeight.*`.
  `test/standards_test.dart` checks this. Screens not yet migrated are listed in its `notYetMigrated` allow-list;
  WP7 to WP10 remove their files. A second test fails when a listed file is already clean, so the list can only
  shrink. Planned end state: an empty list.
- Every chart callback (`getTitlesWidget`, `touchCallback`, `getTooltipItem`) indexes lists only through
  `safeIndex`. The same test checks this in all of `lib/ui`. Background:
  [grey-screen-in-release.md](grey-screen-in-release.md).
- Do not use `▲`/`▼` or other symbols that system Roboto lacks: they render as empty boxes. On 2026-11-05 the
  first gallery render showed a box for `▼`, so `HeroAmount` uses `Icons.arrow_drop_up`/`arrow_drop_down`.

## Visual check (2026-11-05)

- `SHOTS=1 flutter test --update-goldens test/theme_widgets_test.dart` writes `test/shots/gallery_dark.png` and
  `gallery_light.png` (gitignored). On 2026-11-05 the dark gallery matched the reference style: navy glow,
  glass cards with light borders, thin hero amount with dimmed paise, pill quick actions, a gradient CTA and a
  floating pill nav with a gradient selected circle.
- The flutter test renderer draws `BoxShadow` without blur, so CTA and nav glows look like hard bands in goldens.
  Judge glow on a device.

## Review fixes (2026-11-05)

- On 2026-11-05 an independent review of `wp-lane-c` approved WP6 with nits, fixed in
  tkhangaonkar/budget_analyzer@7614f8b. As of that commit:
  - `test/standards_test.dart` scans all of `lib/`, not only `lib/ui`. It strips comments with a string-aware
    lexer, so `'http://x'` and `/* … */` no longer hide code. It flags any `Color(...)` or `Color.from*(...)`
    constructor, `Colors.*` (except `transparent`) and `FontWeight.*`. Its chart check also flags `.elementAt` and
    resolves tear-offs (`getTitlesWidget: _title`) to their declaration in the same file. It reports tear-offs
    it cannot resolve.
  - `lib/models/models.dart` joined the allow-list for `SpendCategory.col` (another lane owned it on 2026-11-05).
  - The release error screen moved from `main.dart` to `ErrorPanel` in `theme.dart`.
  - `ChartStyle.barTooltip` takes a named `getTooltipItem:` closure, so the chart check sees callers' code.
  - The `HeroAmount` change chip ellipsizes instead of overflowing (tested 360 wide at 1.5× text).

## Deferred

- The Dark/Light/System setting (stored as `theme` in the AppState JSON) needs `lib/data/app_state.dart`, which
  lane A owned on 2026-11-05. It moves to WP10 with the More screen's Appearance row. Done in WP10
  (tkhangaonkar/budget_analyzer@5e1109b, below).

## WP7: shell, nav and Dashboard (2026-11-05)

Implementation in tkhangaonkar/budget_analyzer@0b13083 on branch `wp7`. As of that commit:

- The shell (`lib/main.dart`) uses `PillNavBar` with `extendBody: true`. The Dashboard pads its own list
  for the floating nav; the other tabs are wrapped so they stop above it until WP8 to WP10 restyle them.
  The Add FAB is gone from the Dashboard (its quick actions replace it) and is a `GradientIconButton`
  (tooltip "Add") on Payments only. The lock screen uses an `IconBadge` and a `GradientButton`.
- `main()` runs the app, then awaits `AppState.load()`; `LockGate` shows a spinner on the glow meanwhile.
- First-run `WelcomeScreen` (`lib/ui/welcome_screen.dart`): shown while `AppState.onboarded` is false, there
  is no data and no load error. "Import statement" and "Skip" set the flag (saved as `onboarded`; a file
  without the key counts as onboarded). See [persistence-and-backups.md](persistence-and-backups.md).
- Dashboard: header, glass month and account pills (`MonthBar` in `common.dart`), `HeroAmount` with
  `monthToDateDelta`, Import/Voice/Add `PillButton`s (Add opens the add menu), a Received/Saved glass row,
  a thin donut (the -1 touch guard and `test/pie_tap_test.dart` unchanged), category rows with badge,
  "N payments · share" subtitle, 6-month `Sparkline` and delta, top 3 insights, `ChartStyle` charts
  (gradient spent bars, cyan received) and top payees.
- New tokens/widgets in `theme.dart`: `display` and `body` text styles, `GlassPill`, `GradientIconButton`,
  `AppTokens.catColor(SpendCategory)`, `builtinCategoryColors` and `categoryPalette`. Built-in categories
  now carry `SpendCategory.builtinColor` (0) and take their colour from the token map by id; custom
  categories keep their stored ARGB int, so data files and backups are unchanged. Uncategorized is drawn
  in a muted text colour.
- `common.dart` is token-only (`SectionCard` is a typedef of `GlassCard`, gradient `BudgetBar`). It,
  `dashboard_screen.dart` and `lib/models/models.dart` left the `notYetMigrated` list.
- Screenshots: `docs/screenshots/dashboard_dark.png`, `dashboard_light.png`, `welcome_dark.png` from
  `SHOTS=1 flutter test --update-goldens test/ui_smoke_test.dart` (Roboto Light/Regular/Medium/Bold loaded).
  On 2026-11-05 a review of the renders led to a muted Uncategorized colour (the default grey dominated the
  donut) and to hiding the per-category delta when there is no previous month (it read "new" on every row).

- Review nits (2026-11-05), fixed in the commit after tkhangaonkar/budget_analyzer@577fc8e:
  `categoryTrend(..., fromFirstData: true)` drops the months before a category's first spending. Before
  this, a category with one month of data drew flat-then-jump (`[0,0,0,0,0,100]`). With fewer than two
  points the Dashboard reserves the sparkline's space and draws no line. The welcome screen scrolls when
  space is short (min-height layout: `LayoutBuilder` + `ConstrainedBox` + `IntrinsicHeight`). At normal
  size the render is pixel-identical; before the fix it overflowed at 360x640 with text scale 2.0 and at
  320x568 with 1.5. `GradientButton` labels now ellipsize. Tests: `test/analytics_helpers_test.dart`,
  `test/dashboard_test.dart`.

## WP8: Payments, payment sheet and add/edit (2026-11-05)

Implementation in tkhangaonkar/budget_analyzer@a6f32d2 on branch `wp8`. As of that commit:

- Payments (`transactions_screen.dart`): title, glass search pill (a themed `TextField`), `MonthBar`, then
  `FilterPill`s for All months, Needs category and the category picker. Payments are grouped by day: a quiet
  `caption` header ("Today", "Yesterday", or "Wed, 7 Oct") with the day's net spend, then one `GlassCard` per
  day. `TxnTile` stays a `ListTile` with an `IconBadge`, grey subtitle and `MoneyText` (own transfers muted).
  "Nothing matches these filters" has a Clear filters pill (the old 🎉 is gone: Roboto has no emoji glyph).
- Day headers are not sticky, a deviation from PLAN.md B2: a pinned header needs an opaque band, which shows
  as a hard edge over the glow. The screen keeps the shell's stop-above-the-nav wrapper (main.dart unchanged)
  and pads the list for the Add button.
- Sheet (`txn_sheet.dart`): centred badge, payee, thin 40px amount with dimmed paise, "Paid · date · account",
  glass info pills, category and "Remember for <payee>" in one glass card, Counts as pills, statement details
  in a glass `ExpansionTile`, Auto-categorize in mid grey and Delete in danger red (the confirm button is red
  too). `pickCategory` (also used by More) is a 4-column grid of icon badges with a ring and tick on the
  selected one; "All categories" when clearing is allowed.
- Add/edit (`txn_edit_screen.dart`): Money spent/received pills, a centred `heroAmount` input whose paise are
  dimmed by a custom `TextEditingController.buildTextSpan`, validated through a `FormField` with the error
  centred below. Paid to and Note have caption labels above glass fields; date, category, counts as and paid
  with are badge rows in a `GlassCard`. Save is a `GradientButton` pinned at the bottom (the app bar Save is
  gone). `DropdownButton` does not inherit the default text style, so it starts from `textTheme.labelLarge`:
  without that the test renderer drew boxes.
- New in `theme.dart` (appended at the end): `FilterPill` (glass pill, blue tint and border when selected,
  Semantics `selected`).
- `transactions_screen.dart` left the `notYetMigrated` list. Tests: `test/payments_test.dart` (day labels,
  filters and Clear filters, category grid filter and clear, Remember applies to all payments to the payee,
  Delete confirm, add-screen validation and save); `ui_fixes_test.dart` now finds `FilterPill` and `TextField`.
- Screenshots: `docs/screenshots/payments_dark.png`, `payments_light.png`, `sheet_dark.png`, `edit_dark.png`
  from `SHOTS=1 flutter test --update-goldens test/ui_smoke_test.dart --plain-name 'payments, sheet'`.
  On 2026-11-05 the first renders showed the sheet header left-aligned, the amount's rupee sign pinned to the
  far left and floating labels cutting the pill border; all three were fixed before the commit.

## WP8 review fixes (2026-11-06)

On 2026-11-06 an independent review of `wp8` asked for two fixes, made in the commit that adds this note:

- The `pickCategory` grid used a fixed `childAspectRatio`, so two-line names such as "Savings & Investments"
  overflowed their cells (8.7px at 360x640 with text scale 1.0, 25px at 1.5). Cells now have a
  `mainAxisExtent` of 82 plus two label lines scaled by `MediaQuery.textScalerOf`.
  `test/payments_test.dart` scrolls the whole grid at 360x640 and 412x915 with text scales 1.0, 1.5 and 2.0.
- The edit screen's date picker had `firstDate` 2015, which fails an assert for a payment dated earlier. It
  now starts at the payment's date when that is before 2015 (tested with a 2012 payment).

## WP9: Budgets and Insights (2026-11-05)

Implementation in tkhangaonkar/budget_analyzer@2340746 on branch `wp9`. As of that commit:

- Budgets: `ScreenHeader`, `MonthBar`, then a `HeroAmount` "Left to spend in <month>" (or "Over budget in")
  with an Edit pill, a gradient `BudgetBar`, "spent of total · %" and, for the current month, a per-day pace.
  Without a total, a glass card with a "Set total budget" `GradientButton`. Categories with a limit sit in a
  "Category budgets" card with slim bars; the rest in "No limit yet" (avg per month, "Set limit"). Editing is a
  bottom sheet: large amount field, a "Suggested … · 10% below average" pill, `GradientButton` Save, red
  Remove, Cancel. Invalid input keeps the sheet open.
- Insights: all insights in one glass card (`InsightTile` badges); category trend rows with badge, earlier
  months in grey, a 6-month `Sparkline` and this month's amount, plus a Total row; repeating payments with a
  `TagPill` "NEW" and the monthly total. Values are read with `safeIndex`/`?.`.
- Both screens pad their list by the bottom inset plus 24, so they clear the floating nav whether or not the
  shell keeps wrapping them.
- New in `theme.dart` (WP9 section at the end): `ScreenHeader` and `TagPill`. `BudgetBar` (`common.dart`) now
  takes the full width: under loose constraints it used to shrink to its fill and hide the track (seen in the
  first render of the category rows).
- `insights_screen.dart` left `notYetMigrated` (`budgets_screen.dart` was already clean).
- Tests and screenshots: `test/budgets_insights_test.dart` imports SBI+POP plus a copy shifted one month back
  (every third row dropped) so trends and repeating payments show. `SHOTS=1 flutter test --update-goldens
  test/budgets_insights_test.dart` writes `docs/screenshots/budgets_dark.png`, `insights_dark.png`,
  `insights_light.png`. The fixture's "Stayed within budget 🎉" shows a box in goldens (no emoji font in tests).

- Review fixes (2026-11-06): the Budgets hero counts a negative net spend (refunds above spending) as ₹0
  for the amount left, the percentage and the bar. The hero amount sits in a `FittedBox` (scaleDown), so a
  7-digit amount at 1.5× text shrinks instead of wrapping mid-number. The "spent of total · %" and pace
  texts are in a `Wrap` rather than an ellipsized row. The edit sheet rejects 0 with "Use Remove to clear the
  limit" (`setBudget(0)` removes a limit) and shows "Enter an amount" for invalid input. Tests are in
  `test/budgets_insights_test.dart`; all three fail without the fix.

## WP10: voice, More, import flow and add menu (2026-11-05)

Implementation in tkhangaonkar/budget_analyzer@5e1109b on branch `wp10`. As of that commit:

- Voice (`voice_screen.dart`): bot bubbles are raised glass with a small assistant `IconBadge`, user bubbles
  use the CTA gradient. The mic is a round gradient button with a glow (red while listening; tooltip "Speak" /
  "Stop listening"). Draft cards are `GlassCard`s with `MoneyText` and a `GradientButton` Save; Discard, Edit,
  Save (double-tap guard from WP5) and Undo are unchanged. The Save button sits in an `Expanded`: a fixed
  row overflowed at 313px with the test font on 2026-11-05.
- More (`more_screen.dart`): no app bar; a "More" header and grouped `GlassSection`s (Add payments,
  Organise, Appearance, Your data, Security) plus a "Private by design" card. It pads its own list for the
  floating nav, so the shell (`main.dart`) no longer wraps tab 4. Appearance is a `SegmentedButton` (Dark,
  Light, System). Tags, Remembered payees and Accounts use the same rows; removals use a red
  `confirmDestructive` dialog; the add-category palette is drawn with `categoryColor` (no `Color(int)`).
- Import (`import_flow.dart`): password, "No transactions found" and the result are glass sheets; the
  result (`ImportSummarySheet`) lists account/period, matched, skipped and uncategorized as rows, warnings in
  red with an icon (no `⚠`, which Roboto lacks), and "Categorize now" as the gradient CTA when needed.
  `ImportDebugScreen` shows the lines in a monospace glass card, with Copy.
- Add menu (`add_menu.dart`): a glass sheet with three large rows.
- New in `theme.dart` (WP10 section at the end): `GlassSection`, `GlassListTile`, `showGlassSheet` (draws its
  own drag handle so the top glow covers the whole sheet; a separate handle left a visible band in the
  2026-11-05 render) and `SheetHeader`.
- `voice_screen.dart`, `more_screen.dart` and `import_flow.dart` left `notYetMigrated`, which is now typed
  `<String>{}` so it stays a Set when the last entries (WP8, WP9) go.
- Screenshots: `docs/screenshots/voice_dark.png`, `more_dark.png`, `more_light.png` from
  `SHOTS=1 flutter test --update-goldens test/more_voice_import_test.dart` (also writes import summary and add
  menu renders in both themes to `test/shots/`).

## WP10 review fixes (2026-11-06)

On 2026-11-06 an independent review of `wp10` approved it after fixes. After merging `origin/ui-redesign`
(WP8, WP9; the `notYetMigrated` list is now empty), the fixes landed in
tkhangaonkar/budget_analyzer@f3cd273 on `wp10`. Each has a test in `test/more_voice_import_test.dart`:

- **First import from the empty Dashboard showed no summary (since WP7).** The empty Dashboard is replaced
  as soon as the import adds payments, so `importStatement` returned on `!context.mounted`. It now captures
  `HomeShellState` before importing, shows the summary sheet from the shell's context when the caller is
  gone, and "Categorize now" opens the filtered Payments through the shell.
- **The mic button had no tap action for TalkBack**: `Semantics(excludeSemantics: true)` hid the InkWell's
  action; the `Semantics` now passes `onTap`.
- **More did not show "What was read from the last PDF" until another rebuild**: the import now calls
  `AppState.setImportDebug`, which notifies listeners.
- **Hard dark lips under user bubbles and draft Save buttons** in the render: user bubbles have no shadow;
  `GradientButton` gained `glow` (default true), off for the small Save; the mic glow is centred (no offset).
- `ImportDebugScreen` builds lines lazily with `ListView.builder` (a 5000-line test builds under 300 rows).

## WP11 polish (2026-11-06)

On 2026-11-06, after the final whole-PR review of the screenshots, tkhangaonkar/budget_analyzer@c4a9b48 (branch `wp11`)
changed the following; "before" means as of tkhangaonkar/budget_analyzer@8164453.

- **One rounding rule for money.** Totals, summaries and insights show whole rupees, rounded half away from zero,
  through `rupees()` and `money()` in `lib/logic/analytics.dart`. A difference such as "left" or "saved" uses
  `rupeeDiff(a, b)`, which subtracts the rounded values, so "₹21,682 of ₹30,000" sits next to "₹8,318 left" and
  never ₹8,319. Only one payment's own amount keeps its paise (`paymentMoney`: rows, the sheet, voice drafts).
  `HeroAmount` takes `paise: false` for totals (Dashboard spent, Budgets left), so ₹21,681.50 reads ₹21,682
  everywhere. Before this, the Dashboard hero showed ₹21,681.50 and Insights "saved ₹8,319".
- **Savings tone.** In the month-over-month category insights, `invest` (Savings & Investments) is the
  exception: more is good, less is a warning. Before this, investing less got a green thumbs-up.
- **Payments Add button.** The shell hides it (`AnimatedSlide` + `AnimatedScale`, pointer ignored) while the
  Payments list scrolls down and shows it on scroll up, when the list rests at its end (the 88px bottom padding
  keeps the last row clear) and on a tab change. At the top of the list it can still sit over a row's amount.
- **Clock.** `AppState.clock` (not saved, `DateTime.now` by default) is what voice drafts use for "yesterday";
  tests and `test/screenshots_test.dart` set a fixed clock so `voice_dark.png` is the same on every run. Other
  screens still read `DateTime.now()`.
- Tests: `test/analytics_helpers_test.dart` (rounding, savings tone), `test/payments_test.dart` (Add button
  hide/show), `test/more_voice_import_test.dart` (voice clock).

## Account balance card (2026-11-06)

On 2026-11-06 the owner reported "my bank balance and the balance in the app are different". The Dashboard showed no
balance: the figure they compared was "Saved" (the month's income minus spending). In
tkhangaonkar/budget_analyzer@4d025a6 (branch `fix-import-balance`):

- **Account balance card** under the Received/Saved row: for each bank account (UPI-app and manual entries have no
  balance), the balance of its most recent statement row with "as of <date>", and a "Total balance" row when
  there are several accounts. It follows the account filter and is hidden when no account has a balance.
  Balances keep their paise (`paymentMoney`), because they are compared with the bank's own figure; a negative
  balance uses `danger`. The amount takes up to half the row; the account name wraps to two lines.
- `latestBalances()` in `lib/logic/analytics.dart` picks the closing row of the last day by the running balance,
  with statement order as tie-break. `AppState` sorts payments by date with a stable sort since that commit, so
  rows of one day keep statement order (`List.sort` is not stable).
- On 2026-11-06 an independent review of 4d025a6 found that list order is not statement order once a bank row
  merges into an app row imported earlier (the merged payment keeps the app row's list position): POP "received
  ₹100" on 5 Nov, then SBI 5 Nov debit 100 (bal 900) and credit 100 (bal 1000, merged) showed 900, not 1000.
  As of tkhangaonkar/budget_analyzer@59411dc, every imported payment stores its statement position (`Txn.seq`,
  saved as `seq`; each import continues after the largest stored value; a merge keeps the bank row's value),
  and `latestBalances()` picks the largest position on the last day. Files saved before have no `seq` and still
  use the running-balance check.
- **Labels**: "Received in Nov" and "Saved in Nov" / "Overspent in Nov" (the month shown), two lines allowed.
  Before this they read "Received" and "Saved".
- The SBI fixtures' per-row balances were checked to be the statement's closing balance after each row.
- Tests: `test/balance_card_test.dart`, including 360x640 and 412x915, dark and light, text x1.5 with the real
  Roboto font; `BALANCE_SHOTS=<dir> flutter test --update-goldens test/balance_card_test.dart` writes the renders.

## Categories page (2026-11-06)

As of tkhangaonkar/budget_analyzer@898b470 (branch `fix-lock-categories`):

- More → Organise → "Categories" (replacing "Add a category") opens `CategoriesPage`
  (`lib/ui/categories_screen.dart`): "Your categories" and "Built-in" `GlassSection`s with `IconBadge` rows,
  payment counts, "hidden from pickers" and "was <default name>". An add button opens the same sheet.
- `CategoryEditor` (glass sheet): name; for custom categories the `categoryPalette` colours and the icon grid,
  plus a red "Delete category"; for built-in ones a "Show in pickers" switch (not for Other) and "Use <default>".
  Uncategorized does not open. `DeleteCategorySheet` lists what moves and a "Move to" row that opens
  `pickCategory` (which gained `exclude` and `includeHidden`).
- Renders on 2026-11-06 (`SHOTS=1 flutter test --update-goldens test/categories_test.dart`, written to
  `test/shots/`) at 412x915 dark and light and 360x640 with 1.5x text. The first render showed boxes for the
  red `FilledButton` label (the button theme's text style has no font family, a test-renderer artifact also
  noted for the WP8 dropdown) and an ellipsized switch subtitle at 1.5x; both were fixed before the commit.

Related: [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md),
[tooling-gate.md](tooling-gate.md), [ui-correctness-fixes.md](ui-correctness-fixes.md).

## Busy and disabled states (2026-11-13)

As of tkhangaonkar/budget_analyzer@2a9b843: buttons whose action is running are disabled through `GradientButton(onPressed: null)` (0.45 opacity,
no glow) and may change their label ("Saving…" on the add/edit screen and voice drafts). The voice mic shows a
small spinner in place of its icon while starting up or stopping, and the listening pill reads "Stopping…".
Secondary text buttons (Discard, Edit) use their disabled colour while a draft saves. See
[ui-correctness-fixes.md](ui-correctness-fixes.md).
