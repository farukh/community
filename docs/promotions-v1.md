# NeighborHub Promotions V1

- Admin → Promotions links an existing Business Contacts listing to Featured Listing, Home Sponsor or Both. Enter the inclusive Pakistan-time dates and agreed PKR price. Renew with a new booking. There is no automatic pricing or renewal.
- Both reserves both slots atomically. Unpaid and partly paid bookings reserve the slots but are not shown. Fully paid ads appear within their booked dates and are labelled Sponsored. Pausing keeps the reservation; cancelling an unpaid booking frees it and keeps the history.
- Record cash or bank transfer. Transfers need a reference. The admin shows billed, received and due amounts with payment history. The public API never returns payment details.
- No gateway, self-service, refund handling or accounting integration. Paid ads can be paused rather than cancelled. Residents and ordinary Business Contacts listings remain free; essential services cannot be promoted.

## Staging acceptance checklist

Use the existing staging web/API, staging database and Android Internal Testing app. Do not use production credentials, data, site or Play track. The additive migration seeds no ads.

1. Back up staging and verify the guarded API targets only the staging database and still has push disabled. Check the migration adds only promotion tables, keys and indexes.
2. Create a clearly labelled synthetic Business Contacts listing. Book Both for today. Confirm no Home card or Featured badge appears while unpaid.
3. Try overlapping Home-only and Featured-only bookings. Both must fail without changing the first booking. Confirm non-overlapping dates are available.
4. Record partial cash payment and verify the balance and that both placements stay hidden. Record the remaining amount by transfer. Check Home and the top Business Contacts listing on the web and the Internal Testing build. Both should say Sponsored.
5. Pause and resume. Confirm a paused booking still holds its slots. Confirm expiry after the last day in Pakistan time. Cancel another unpaid booking and confirm those dates can be reused.
6. Verify existing contact/category endpoints are unchanged and that signed-out visitors cannot access admin bookings. Pause test ads at the end; leave production untouched until approved.
