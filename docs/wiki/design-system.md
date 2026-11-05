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

Related: [decision-reliability-and-redesign-plan.md](decision-reliability-and-redesign-plan.md),
[tooling-gate.md](tooling-gate.md), [ui-correctness-fixes.md](ui-correctness-fixes.md).
