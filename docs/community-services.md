# Community services (staging checklist)

- Hospitals: edit a listing in Admin → Hospitals. Keep Directions, add reception
  and other verified public numbers only. A hospital emergency number needs a
  verification date; WhatsApp is for non-urgent enquiries.
- Contacts: primary and optional labelled alternate numbers open the system
  dialer. Add WhatsApp with +country code when the listing offers it.
- Admin → Community Services: save a public maintenance contact once, attach it to
  both Water Supply and Shuttle, then edit that record and verify both change.
  The official timetables stay available even if there are no contact records.
- Try Gym in Open, Temporarily closed (with a message), and Hidden states. Check
  Home and More, including the website menu. Add a test custom section and hide
  it again. Unlink test contacts when done.
- Local Ride Options is hidden by default. Add public business contacts or
  official HTTPS booking links, never private driver numbers without permission.
  Optionally link an eligible Promotions category created specifically for rides.
  Only matching active paid Featured listings appear in the separate Sponsored
  local rides group. No ads in water, hospital, emergency or shuttle support.

Deployment: use only the guarded snhub CI artifacts on staging. The API is
compiled for the existing staging DB (db86872) and blocks notification workers
and admin notification routes; web is compiled with NEIGHBORHUB_ENV=staging.
Verify all checks pass, back up staging DB, then deploy the API before web.
Legacy number and schedule data remain unchanged; no verification dates or real
contacts are invented. This change is not authorization for production deploy.
