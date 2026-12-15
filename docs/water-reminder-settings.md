# Water reminder settings

In the staging web admin, go to **Water Supply → Reminder settings**. Configure
the time and message for the day-before, day-of, and no-default-block reminders.
Use `{block}` in the first two messages to insert the resident’s saved block.

- Default times are 8:00 p.m. the day before and 7:00 a.m. on supply day for a saved
  block, or 10:00 a.m. every other day for residents without a saved block. Times
  follow each phone’s local clock. The no-default-block reminder does not accept
  `{block}`, and its alternating-day cadence is unchanged.
- These are local notifications, not immediate pushes. A compatible app updates
  its reminders after opening/resuming and syncing. If settings are unavailable,
  it uses its last good settings or defaults. An older API or old cache without
  the new pair uses the original generic time and copy; older Admin clients do
  not overwrite this pair when they omit it from a save.
- Back up the staging database and verify its staging connection guard before
  deploying migration `20261215213000_AddNoDefaultBlockWaterReminder` through the
  existing API migration process. Verify the public GET returns default
  `noDefaultBlockMinutes: 600` and the original message on first rollout, without
  changing existing saved-block values. Verify unauthenticated writes are rejected
  and a signed-in admin can update all three pairs. Restore original staging
  values after any temporary edit.
- On a staging phone with notifications enabled, verify the edited generic
  reminder reaches Water Supply on tap. Choose a default block with a published
  future date; the generic reminder should be cancelled and the chosen block’s
  reminders should use their own times and text. A default block with no
  published dates does not switch back to the generic reminder.
