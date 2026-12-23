# Official Updates

The resident Home and More entry points on web and Android open the shared
noticeboard. The bell remains a separate per-device notification inbox.
No placeholder notices are seeded, and publishing here never sends a push.

1. In Admin → Official Updates, create a notice with a category, verified source,
   description, and optional last day visible in Pakistan time.
2. Save as draft or select Published. To unpublish, edit and turn Published off.
3. In Admin → Community Services, change Official Updates from Hidden to Open
   when residents should see it. Hidden or temporarily closed suppresses the
   public feed too. On clients connected to an older API, the entry stays hidden.

Staging checks: start hidden; create a draft; enable the section; check empty
state; publish and check Home and More on web/Android; unpublish and verify it
disappears; hide the section and verify both entry points disappear. Ensure the
bell still opens the Inbox and the API's public response has no draft content.
Use a staging-only test notice. Production publishing requires verified content
and the normal separate release authorization.

The staging database has already received migration `20261219040000_OfficialUpdates`.
Preserve this migration ID and schema when integrating subsequent migrations;
do not drop or recreate the table. Existing visibility and authored notices
remain unchanged. New environments start hidden until an admin explicitly
opens the section. Deploy this integration to snhub only for acceptance.
