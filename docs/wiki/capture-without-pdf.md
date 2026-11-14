# Capture payments without the monthly PDF

Source: owner request in the chief-of-staff session, 2026-11-14. Credit rules: [agent-operations.md](agent-operations.md).

## Decision (2026-11-14)

On 2026-11-14 the owner asked for three ways to capture payments between statement imports. All three stay on
the phone; the app keeps no internet permission (see [owner-preferences.md](owner-preferences.md)).

1. **POP nudge.** Read POP UPI's notification (it carries no amount or payee; it only says a payment or scan
   happened) and post our own "Looks like you just paid — tap to add" notification that opens quick add / voice.
   Needs a `NotificationListenerService`; the owner grants it once in system settings. Our code reads only
   notifications from POP's package and must not store their text.
2. **Share a POP receipt.** An Android share target (image and text) reads amount and payee on the phone. Any OCR
   must be a bundled, offline model; a model fetched through Google Play services at run time is not acceptable.
3. **SBI SMS.** Read SBI alert SMS as they arrive (`RECEIVE_SMS`, no `READ_SMS` history unless needed) and flag
   "missing money" when the balance in the SMS differs from the balance the app expects.

## Order and why

- Build 1, then 2, then 3, one builder plus one reviewer each, one feature per session (CLAUDE.md credit rules).
  They share `AndroidManifest.xml`, so they run one after another, not in parallel.
- 1 first: smallest, needs no sample data. 3 last: the biggest privacy step (SMS permission) and the most
  parser risk.

## Open inputs

- No real POP receipt or SBI SMS sample is in the repo. Until the owner supplies redacted ones (kept in
  `/home/user/private_fixtures/`, never committed), builders write synthetic fixtures from the commonly seen
  formats and the corpus tests say so. Parser cases go in the corpus tests per CLAUDE.md.

## Progress log

- 2026-11-14: plan written; feature 1 dispatched.
