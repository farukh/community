# Staging official-source sync

A small GitHub Actions workflow polls official documents at 06:15 and 12:35 PKT. No paid API or LLM, no mobile app update required for new values. Fuel is ex-depot, not a pump quote; LPG is consumer price, not producer. PMD displays H-8 Islamabad, not DHA Valley. Local TDS is outside this importer.

## Safety
- Staging API route is compiled only in the guarded snhub artifact. It is inaccessible in production; no production scheduling or credentials.
- New migration adds an automatic-updates permission flag defaulting to false, retaining all prior records as manual entries. An Admin save resets the flag. In staging Admin → Daily Utilities, choose Allow automatic to release a current manual override without changing the value, dates, visibility or source. Even hidden manual entries with a current valid-through date are preserved. No older data replaces newer data.
- Every source is independently checked: HTTPS host, approved document link, effective date, expected units/rows, both fuel and LPG pairs, numerical consistency, station and date for pollen. Fuel expires on its explicit end date if supplied; otherwise on its effective day under the daily pricing regime (Ministry of Energy July 18, 2026 notice). No rolling extension based on yesterday's notice. Conflicting or stale entries are not imported. The automated workflow doesn't refresh expiry on an unverified result.
- OGRA legacy press and LPG pages contain independent-information disclaimers, so they are removed from the active collector and server allowlist until authority is independently confirmed. LPG parser is ready but cannot auto-import without a new verified consumer notice on an approved publication host. The OGRA price portal currently shows no December publications. PMD has returned HTTP 503. The first valid source-only check is a dry run; never infer a price from a stale search result or substitute producer prices.
- The existing public API filters expired entries; an unavailable source doesn't overwrite or zero data. Admin may enter verified prices manually.

## First deployment
1. Review tests, migration and fresh completed private staging DB backup; use existing guarded staging deploy. No production deploy.
2. Source-only workflow dispatch (checkbox off) prints candidates, logs source unavailability without exposing tokens, and performs no API write.
3. To enable actual writes, generate a random secret (at least 32 chars) and configure it privately as `DailyUtilityImport__Token` in snhub host configuration and `SNHUB_DAILY_UTILITY_IMPORT_TOKEN` in GitHub's `monsterasp_staging` environment. Never put it in code or chat.
4. Only after verifying source candidates, staging endpoint authentication, database backup and manual-override guard, explicitly dispatch with apply_to_snhub enabled. Verify the public GET API and ticker. No data is changed if there are zero verified candidates.
5. Enable scheduled writes by setting staging environment variable `SNHUB_DAILY_UTILITY_IMPORT_ENABLED=true` only after review. Default is source-only checks. Schedule may be delayed; manual dispatch is supported. Stop scheduled writes by removing the variable.
