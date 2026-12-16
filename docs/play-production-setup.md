# NeighborHub: one-time Production Play setup

Do not merge or dispatch `play-production.yml` until the account and approval gate below are verified. Do not add Production permissions to the existing Internal Testing service account. Do not create or share a JSON key.

1. In the NeighborHub Google Cloud project (`navigation-hub-dha7`), use the existing dedicated service account `id-neighborhub-play-prod@navigation-hub-dha7.iam.gserviceaccount.com`. It needs no project-wide IAM roles. Ensure the Google Play Android Developer API and the IAM Service Account Credentials API are enabled for the project.
2. In Play Console, grant that account access to **NeighborHub only** (`com.neighborhub1.app`). The owner approved **View app information** and **Release to production, exclude devices, and use Play App Signing**, including the app-only Manage policy declarations and Manage deep links permissions that Play bundles with the release permission. Do not grant account admin, financial, store, or tester-list access. The browser account that performs setup must have permission to manage these grants.
3. In community **Settings → Environments**, create `neighborhub-play-production`, require a named reviewer (Farukh or a separately authorized reviewer), restrict deployment to `main`, and disable administrator bypass if available. Prevent self-review only if an independently authorized reviewer will be available. Do not dispatch if the required reviewer gate isn't available. Save environment variables `PLAY_PRODUCTION_WIF_PROVIDER` (the full provider resource name) and `PLAY_PRODUCTION_SERVICE_ACCOUNT` (the dedicated account email).
4. In Google Cloud, use a dedicated Workload Identity pool/provider for GitHub Actions. Issuer: `https://token.actions.githubusercontent.com`; map `google.subject=assertion.sub` and add the following provider condition:

       assertion.repository_id == '1375466867' &&
       assertion.ref == 'refs/heads/main' &&
       assertion.workflow_ref == 'farukh/community/.github/workflows/play-production.yml@refs/heads/main' &&
       assertion.sub == 'repo:farukh/community:environment:neighborhub-play-production'

   Grant **Workload Identity User** on the dedicated service account only to the exact subject `principal://iam.googleapis.com/projects/PROJECT_NUMBER/locations/global/workloadIdentityPools/POOL_ID/subject/repo:farukh/community:environment:neighborhub-play-production`, using the numeric Cloud project number. Do not grant the whole pool access or reuse another provider without reviewing its condition and bindings.

## Read-only preflight

After review and merge, run **NeighborHub Play Production** on `main` with `mode=preflight` (the default). Leave all release fields blank. The required environment reviewer must approve the **preflight** job. It exchanges the GitHub identity for a short-lived Play token and reads generated APK metadata for existing NeighborHub build 21. It does not download APKs, sign a bundle, create an edit, upload, or publish. Success proves that the dedicated service account can authenticate and read this app through the Play API, not that a real publishing operation will succeed.

A failure during authentication is separate from a failed Play GET. Check the federation subject and service-account binding for the former. For the latter, check that the API is enabled, the account has app access, and the known build still exists. Do not broaden permissions merely to make a probe pass.

## First release

Explicitly choose `mode=release`. Use the exact commit from the successful staging publishing run that was tested on a phone. Use a fresh higher version code; never reuse a staging version code or promote its AAB. Confirm Production API compatibility, and check Play Publishing overview has no unrelated pending, in-review, or ready-to-publish changes immediately before approval. Start with the workflow's 10% rollout, verify the result and monitor before explicitly approving any expansion. If Play says commit succeeded but verification failed, inspect Play before retrying; do not blindly upload again.

References: [Google Cloud federation](https://cloud.google.com/iam/docs/workload-identity-federation-with-deployment-pipelines), [Play API onboarding](https://developers.google.com/android-publisher/getting_started), [GitHub deployment environments](https://docs.github.com/en/actions/how-tos/deploy/configure-and-manage-deployments/manage-environments), [Play API/Console concurrency](https://developers.google.com/android-publisher/concurrency-considerations).
