# Water reminder settings

In the staging web admin, go to **Water Supply → Reminder settings**. Configure
the time and message for the day-before and day-of reminders. Use `{block}`
where the app should insert the user's saved block name.

- The defaults are 8:00 p.m. and 7:00 a.m., using the phone's local clock.
- These settings apply to all supported blocks. The every-other-day reminder
  for residents without a saved block is unchanged.
- This is not an immediate push. A compatible Android/iOS build updates its
  local reminders on the next successful refresh after opening/resuming.
  Older builds keep their hardcoded settings. On a settings outage, a compatible
  app uses its last good settings (or the defaults on first use).
- Deploy the settings migration and API to staging before testing the web
  form or the Android build. Verify the public GET starts at 1200/420
  minutes, the unauthenticated write is rejected, and a signed-in admin can
  change both fields and see the saved values after reloading. Restore the
  original settings after any temporary staging edit.
- On a staging phone with notifications enabled and a default block with a
  published future supply date, verify both test times and the block text.
  Verify that denying notification permission still prevents reminders.
