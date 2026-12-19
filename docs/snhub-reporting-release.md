# One-time snhub release: Home sponsor reporting

This workflow-only branch does not include sponsor tracking or Official
Updates in main. It only packages and releases the tested staging integration
via a pinned Actions artifact pair. The deploy workflow requires a deliberate
`workflow_dispatch` on main; a draft PR cannot write to hosting. Never merge
integration PR #42 or reporting PR #41 as part of this staging deployment.
Production, Play, and NHUB credentials are outside this workflow's scope.

## Preflight and approval

1. Verify run 50497195560 is green for staging integration revision
   `d16c22ce1dd9b897d7c9bc8935a2046779bf29e9`. The workflow pins both artifact
   IDs and their GitHub SHA-256 digests. Stage uses the existing scoped
   `SNHUB_SFTP_PASSWORD` and the existing server host key. Require a staging
   reviewer on the `monsterasp_staging` environment where supported.
2. After reviewing and merging **only this workflow-only PR**, run
   **Release Home sponsor reporting to snhub** with publish unchecked. This
   reads staging SFTP files and HTTPS health/revision, and makes no hosting or
   database changes. Exact required current live/SFTP revision:
   `718262bcdea6bae5db060702b25decad49eca08c`. A mismatch stops the release; do
   not change the baseline to bypass a mismatch.
3. In MonsterASP make a fresh **db86872** database backup and verify it finished.
   In a read-only staging SQL session, confirm the catalog is db86872 and
   history includes existing Official Updates and creative migrations:
   `20261219040000_OfficialUpdates`, `20261219050000_AddHomeSponsorCreative`.
   Diff the complete staging history against the expected staging integration
   manifest; no other applied/pending mismatch is allowed. Confirm that
   `20261219140000_AddHomeSponsorReporting` is not in the history and
   `dbo.HomeSponsorDays` does not exist. If staging lacks another migration
   or drift exists, stop rather than approve the workflow. It does not hold SQL
   credentials and cannot itself verify the backup/DB history.

   Read-only operator queries:

   ```sql
   SELECT DB_NAME() AS CatalogName;
   SELECT MigrationId FROM dbo.__EFMigrationsHistory ORDER BY MigrationId;
   SELECT OBJECT_ID(N'dbo.HomeSponsorDays', N'U') AS HomeSponsorDaysObjectId;
   ```

4. Only after explicit upload approval, run again with publish and migration
   confirmation checked and the verified backup file name, not a password or
   database connection string. The API guard requires db86872. Startup applies
   its additive reporting migration. No config files are uploaded or read.

## Verification and rollback

The workflow captures prior bytes for every changed file, uses a scoped IIS
offline marker and waits for HTTP 503 before upload, verifies remote hashes, then
checks exact revision and JS, Water Supply, Official Updates, promotions, admin
401s and protected config paths (headers only). It automatically restores prior
files on upload or verification failure when ownership can be established. If
automatic rollback is blocked, keep/inspect the ownership marker and use the
rollback artifact and manifest rather than restarting blindly. The migration
adds only the new daily counter table; file rollback must not drop this table.

Once healthy, verify the single new migration is the only additional history
row using a read-only SQL session. Then use a clearly labeled, approved staging
fixture without changing existing bookings or placing a real call/message.
Confirm views and tap counts grow in Admin; hidden slides do not count. Verify
both existing active displays and Official Updates still work and Water Supply
opens directly. Do not ship reporting publicly before reviewing the privacy
policy, host access logs, and Google Play Data safety statement.
