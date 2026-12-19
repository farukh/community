# Home sponsor reporting (pilot)

Admin → Promotions → expand a Home or Both booking → **Home sponsor stats**.
The default range is the last 30 days (Pakistan time); use **Change dates**
to select a range within the last year. Cancelled and expired Home bookings
keep their historical counts. Featured placement is not tracked by this pilot.

- An ad view requires the selected live Home card to have at least half of
  its area on-screen in consecutive foreground samples spanning one second.
  Within one Home screen instance, repeat views of the same booking within
  30 seconds are suppressed. Background, below-the-fold, hidden slides,
  previews and cached-only renders are not intended to increment views.
- Call and WhatsApp count button taps, even when no app opens; they do not
  confirm a phone call, conversation or sale. Repeat taps of the same button
  on a booking within two seconds are suppressed.
- Stats are approximate across supported Android and web versions. They do
  not measure unique viewers, all residents, installations or historical reach.
  Clients do not queue failed events. Only active paid and eligible placements
  accept counts. Anonymous collection is globally rate-limited in-process
  (180 events/minute); do not treat counts as fraud-proof, billing-grade or
  suitable for paid-per-view contracts. Saturated, blocked, offline, or older
  clients may contribute fewer or no counts.
- Stored data: booking reference, PKT date, and three totals. The request
  adds no resident, device, location, telephone number, or session identifiers.
  Check hosting/access log settings and review the privacy policy and Google
  Play Data safety disclosure for app interactions before public rollout.
  Share sponsor-specific totals only, never admin access.

## Staging acceptance

1. Back up the staging database, validate the additive HomeSponsorDays
   migration against the actual staging migration set (which may also have
   Official Updates), and use a disposable staging test booking/date. Do not
   alter live or existing bookings.
2. Open that booking's stats. Confirm it starts at zero. In a resident session,
   keep the card off-screen for two seconds (no increment); scroll to it and
   wait two seconds (one view). Repeat with Shared Home to check that only
   the visible card's booking counts and with the same card still visible
   to check for duplicates.
3. Tap Call and WhatsApp without placing a call or sending a message. Confirm
   the corresponding tap totals. Pick a date range excluding today and confirm
   it shows zero. Recheck the same flow on Android and web before any release.
4. Verify Water Supply opens normally and using Home offline does not replay
   queued events when connectivity returns. Check signed-out stats GET
   receives 401, and events for unpaid, inactive or Featured-only bookings
   get rejected. No hosting or Play release is part of this change.
