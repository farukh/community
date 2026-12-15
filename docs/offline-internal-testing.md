# NeighborHub offline build: staging acceptance

Use snhub only (staging web, API, database db86872, and Play Internal Testing).
Back up the staging DB before deploying the guarded API and deploy that API
before the web and Android clients. Do not promote the staging Android bundle
to any other track. No production changes are part of this rollout.

## Android phone pass

1. Install the new Internal Testing build. Confirm the build number in More.
   With a network connection, see an active staging Home sponsor, open the
   actual Water Supply calendar, and select a block with published dates.
2. Enable airplane mode and confirm both cellular data and Wi-Fi are off.
   Force-stop and reopen the app. The saved calendar for that society and
   month should render without waiting for the network and show when it last
   synced. A never-opened month should show a plain retry state, with no
   local API, port, or exception details. Home may show only a sponsor
   snapshot that is still fresh and eligible (15 minutes or Pakistan midnight,
   whichever comes first).
3. Reconnect after editing a staging date and pausing the staging sponsor.
   Open or resume the app: the new schedule replaces the old one and the
   sponsor disappears. Force another offline launch to check they do not
   revert. Separately verify that an authoritative unpublished calendar
   clears the saved dates online and on the next offline launch.
4. In Admin → Water Supply → Reminder settings, save a temporary time and
   message for No default block; verify with a test phone that has reminders
   enabled and no default selected. A reminder tap opens Water Supply.
   Back on the phone, choose a default block. Verify the generic reminder
   is replaced by the schedule-based reminders. Restore the staging settings.
5. Check the Android clock and battery icons are readable on Home and More,
   and remain readable when moving between them and the blue Water Supply
   header. Check that the public web calendar and Home still work online.

If no active staging sponsor or published calendar is present, set up approved
staging-only test data or record that part of the pass as not run. Do not use
production sponsor data for this test.
