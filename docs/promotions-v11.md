# NeighborHub Promotions V1.1 (staging first)
- Allow promotions per category in Admin → Promotions → Promotion categories. Existing Business Contacts remains enabled after upgrade; other categories start off. Built-in essential categories cannot be enabled.
- Each eligible category has up to three Featured listings per day. Home has three shared spots, or a single exclusive sponsor. Both still reserves all requested capacity together; an exclusive Home booking uses all three Home spots. In the booking form, select shared or exclusive if the package includes Home.
- Residents see one Home sponsor card with manual previous/next controls. The initial sponsor is selected on each new Home instance; no timed slideshow. Sponsored directory listings are grouped above regular listings within their own categories.
- Optionally enter the business's separate WhatsApp number in Contacts, in full international format. No WhatsApp button is shown without it. Water Supply is unchanged.
- Full payment, scheduled dates, pause and expiry still control visibility. Upgrading converts existing Home reservations to exclusive and retains V1 booking and payment history.
- Rehearsal: verify two bookings can overlap for different businesses in one eligible category; the fourth Featured booking in one category cannot displace the three booked slots, and an independent category can still book. Book shared Home for up to three businesses and confirm an exclusive booking conflicts. Confirm elective category off hides placements but retains financial records, and emergency categories remain ineligible. Default unmatched or unpaid listings are never advertised.
- Back up staging before applying the migration. Do not run the V1.0 API binary against the V1.1 schema; restore the pre-V1.1 staging backup if a rollback to V1.0 is required.

## Booking corrections

Expand a booking under Admin → Promotions. Edit is available for current or upcoming bookings that have no payment; a conflicting edit leaves the original booking and dates untouched. Cancel releases the dates and preserves the booking and its payment history. Cancelling a booking with recorded funds requires explicit confirmation and does not issue or record a refund.
