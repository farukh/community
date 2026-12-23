# Staging only: operator access and Lilly A water tests

Existing admin accounts are owners (Admin role); existing login remains the same.
Create a test-only operator under Admin > Operator accounts, with a unique
email and 12+ character password, then sign out and sign in as the operator.
No automatic user email or real account seed is provided. Share passwords
securely, never in chat. Reset or deactivate any non-owner account in that
screen: its old tokens become invalid as soon as the change is saved.

- Manager: water calendar/opening times, mosque timetable, shuttle timetable and filtration readings; cannot manage accounts or promotions.
- WaterOperator: only the assigned society calendar (Lilly or Oleander).
- NamazOperator: only the existing Lilly mosque schedule.
- FiltrationOperator: only handheld TDS entries for Lilly A. No lab publishing.
- ShuttleOperator: reserved for an approved vehicle tracking pilot; no timetable editing.

Admin / Manager can publish lab report *summaries*, with report reference,
actual sample date/time and scope/notes, and withdraw erroneous measurements.
No invented readings or potable-water claim. Public filtration screen displays
the latest handheld and lab records independently, history and date/time in PKT.
A reading older than seven days is labeled older; freshness does not certify
safety. Lab results remain separate from handheld TDS. Only owner/manager can
withdraw entries; the audit event survives. No personal operator details are
returned publicly.

Before a staging deployment: backup db86872, verify additive migration, run
backend and Flutter tests, publish guarded staging API then web, test accounts
and role boundary denials (direct API plus web/phone). Test existing owner
login and logout. Cross-society water access must return 403. Revoking an
account invalidates existing JWT on the next authenticated API call.
Production requires separate approval. This increment does not deliver email
invites or a driver tracking feed.
