# Reusable snhub release
This workflow is deliberately restricted to repository ID 1375466867 and main.
It cannot deploy production, publish Android, read or write production settings,
or change the hosting connection string. Run only after all staging changes
are reviewed and integrated, including the previously staged Official Updates
API and its original EF migration.

## First run / preflight
1. Read `https://snhub.runasp.net/web/deployment-revision.txt` (exact 40-character SHA).
2. Using the existing database admin interface, independently confirm the
   connection is the staging database. Run this **read-only SQL**:
   ```sql
   SELECT DB_NAME() AS DatabaseName;
   SELECT MigrationId FROM dbo.__EFMigrationsHistory ORDER BY MigrationId;
   ```
   The first result must be `db86872`. Supply the second as a comma-separated,
   ordered list of IDs (no spaces). Keep credentials outside the workflow.
3. Inspect the exact reviewed main commit's migrations and determine the ordered
   pending IDs; do not guess or delete/rewrite migrations. On the hosting panel,
   take a fresh private backup of **db86872**, verify completed/restorable status,
   and record its filename. This provider does not expose a verified backup API
   in this workflow; checking a confirmation is not evidence that a backup ran.
4. Run **Guarded reusable snhub release** with exact reviewed main SHA, current
   live baseline, migration inventory and reviewed pending IDs. Initially leave
   Publish unchecked. The workflow builds and tests the identical source,
   fingerprints the same-run artifacts, checks staging web scope, pinned SFTP
   host/root, existing runtime dependency versions, live JS hash and the
   migration inventory. The first deployment has a legacy staging API with no
   schema endpoint; manual verified SQL is required. Thereafter the staging-only
   /api/staging/deployment-health response checks the exact fingerprint against
   the supplied inventory before deployment and confirms the full expected
   migration set afterwards.
5. Inspect the preflight result. Only approved, additive and backwards-compatible
   migrations are eligible; old API must tolerate the upgraded schema. Retry by
   dispatching the same approved main SHA and current baseline with the backup
   reference and its confirmation, compatibility confirmation, Publish checked.
   This rebuilds the same reviewed source and rechecks the artifact integrity.
6. Staging startup already enforces db86872 before EF's Database.MigrateAsync;
   the workflow replaces only the reviewed API DLL and web assets, verifies
   readback and live asset digest, DB schema fingerprint, Official Updates and
   core APIs plus protected admin/config routes. It never changes config or
   remote backups. File rollback is automated if smoke checks fail; additive DB
   migrations are **not** rolled back automatically. Stop and assess the
   private backup if the old API does not recover. Never retry blindly.

Dependency set changes deliberately block the DLL-only overlay. Plan a separate
reviewed runtime package when packages change, not a blind bulk overwrite.

Expected test case: Official Updates migration is 20261219040000_OfficialUpdates;
it must exist in the source and its public and guarded admin endpoint must work.
The workflow intentionally refuses the historical main branch missing this
migration and controller, to prevent regression on snhub.

Run the Android Internal Testing workflow separately after an integrated staging
source is approved. Do not promote the staging bundle to Production.
