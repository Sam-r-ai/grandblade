# Signing and TestFlight setup

This is the one-time setup that lets the release workflow put Grand Blade on your iPhone through TestFlight. You never need a Mac or a terminal: Claude runs the commands, you do the few steps that need your Apple login.

## Steps

1. **Enroll in the Apple Developer Program** at developer.apple.com/programs ($99 per year). As an individual you enroll under your legal name. Approval can take from minutes to a couple of days.
2. **Create an App Store Connect API key.** Sign in at appstoreconnect.apple.com, then Users and Access > Integrations > App Store Connect API > Team Keys > add a key with **Admin** access.
   - Write down the **Key ID** (in the key's row) and the **Issuer ID** (shown at the top of the page).
   - Click **Download** on the key. The `.p8` file can be downloaded **only once**. Save it somewhere outside this repo (for example your Documents folder) and back it up.
3. **Tell Claude** the Key ID, the Issuer ID, your **Team ID** (developer.apple.com > Account > Membership details) and where the `.p8` file is. Claude runs:

   `node scripts/signing/setup-signing.mjs --key-file <path> --key-id <id> --issuer-id <id> --team-id <id>`

   The script registers the bundle ID, creates a distribution certificate and an App Store profile, and stores seven secrets in the GitHub repo. Key files it makes stay in `%USERPROFILE%\.grandblade-signing`, outside the repo.
4. **Create the app record** in App Store Connect: My Apps > + > New App. Platform iOS, name "Grand Blade" (add a short descriptor if the name is taken), bundle ID `com.grandblademedia.grandblade`, any SKU (for example `grandblade1`).
5. **Release.** Claude runs `gh workflow run release.yml`. The build appears in TestFlight after Apple finishes processing, often 10 to 30 minutes later. Install the **TestFlight** app on your iPhone, sign in with your Apple ID, and accept the build.

## The seven GitHub secrets

| Secret | What it is |
| --- | --- |
| `ASC_KEY_ID` | Key ID of the App Store Connect API key |
| `ASC_ISSUER_ID` | Issuer ID of your App Store Connect account |
| `ASC_KEY_P8_BASE64` | The `.p8` API key file, base64 encoded; used to upload the build |
| `DIST_CERT_P12_BASE64` | The distribution certificate and its private key (`.p12`), base64 encoded |
| `DIST_CERT_PASSWORD` | Password protecting that `.p12` |
| `PROFILE_BASE64` | The App Store provisioning profile, base64 encoded |
| `APPLE_TEAM_ID` | Your Apple Developer Team ID |

Secrets are never printed in logs and are not available to workflows from forks.

## Rotating

Re-run `setup-signing.mjs` with the same arguments. It reuses the saved certificate while Apple still has it and makes a fresh profile each time, then overwrites the secrets. If you made a new API key, pass the new Key ID and `.p8`. Certificates and profiles expire after a year, so re-run it annually; if the script reports a missing certificate it makes a new one.

## Troubleshooting

- **"Missing GitHub secrets: ..." at the start of a release run.** Setup has not been run, or ran with `--skip-secrets`. Run step 3 again. Check the list with `gh secret list`.
- **Certificate limit.** Apple allows only a few distribution certificates per team. The script says so and stops; it never revokes anything. Revoke one you no longer use at developer.apple.com > Certificates, then re-run.
- **"No profiles for 'com.grandblademedia.grandblade' were found".** The profile is missing, was made for a different bundle ID, or does not include the current certificate. Re-run the script (new profile, new secrets) and release again.
- **altool authentication errors.** Wrong Key ID or Issuer ID, a key without Admin access, or a revoked key. Make a new key (step 2) and re-run the script. A "no app record" error means step 4 has not been done.
- **"The bundle version must be higher" / build number already used.** The build number is the workflow run number and only goes up, so this means a build with that number already exists. Re-run the release workflow to get the next number.
- **Certificate import or "no identity found" in the log.** Delete `%USERPROFILE%\.grandblade-signing\dist.p12` and re-run the script to make a fresh certificate.
- **Runner label not found.** If `macos-26` does not exist yet, change `runs-on` in both workflows to `macos-15`.
