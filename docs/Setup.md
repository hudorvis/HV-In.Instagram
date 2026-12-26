# In.Instagram setup and release guide

**Hudor Visual · v26.12.27.02 · version 1.0 · iPhone and iPad · iOS 17 or later**

For the fastest test on a Mac, follow section 1. For a real iPhone using Codemagic, complete sections 2–7. You can start with files from an Instagram export. Add section 8 for live links to your own professional posts, then complete sections 9–10 before publication.

> **Release dependency.** The default build imports photos and videos from Files. The Paste Link controls appear only when a login service is configured. Meta access covers an authorised Business or Creator account’s own posts. Public visibility alone does not authorise a download. Confirm explicit permission for the download functionality and Instagram branding before distribution.

## Configuration at a glance

| Setting | Exact value |
|---|---|
| GitHub | [hudorvis/HV-In.Instagram](https://github.com/hudorvis/HV-In.Instagram) |
| Branch | `main` |
| Apple bundle ID | `au.h-v.in.instagram` |
| Trial product | `au.h-v.in.instagram.trial` |
| Full product | `au.h-v.in.instagram.full` |
| Codemagic app and workflow label | `HV-In.Instagram` |
| Codemagic Apple API integration | `In.Sync` (verify your team has this exact name) |
| Project and release scheme | `InInstagram.xcodeproj` · `InInstagram` |
| Local StoreKit scheme | `InInstagram-Local` |
| App Store version | `1.0` |
| Suggested SKU | `HV-IN-INSTAGRAM-001` |
| Distribution | Free app, free 14-day trial, paid permanent unlock |

The workflow label and Apple integration are separate. The API key can be shared with other apps on your Apple team. The provisioning profile and both product records must belong to this new app.

## 1. Run it immediately with Xcode

1. On a Mac, open the [repository](https://github.com/hudorvis/HV-In.Instagram), choose **Code → Download ZIP**, unzip it and open `InInstagram.xcodeproj`. Alternatively clone with the command below. There is no dependency installation.
2. Choose **InInstagram-Local** in the top toolbar, choose an iPhone simulator and press **Run**. Under **Product → Scheme → Edit Scheme → Run → Options**, confirm **StoreKit Configuration** points to `Local.storekit`. Reselect that file if needed.
3. A new installation opens the Download screen. Choose **14 Days of Full Access** to view both products. Choose **Start 14-day Trial** and approve the simulated free purchase. This scheme uses a sample Australian price of A$9.99. Change the real price in App Store Connect.
4. Import photos and videos from Files. On a simulator, drag files from the Mac into the Files app or copy them to a Files location available to the simulator. Follow the checks in section 7.
5. In Settings choose the one-off unlock. In Xcode open **Debug → StoreKit → Manage Transactions** to inspect, refund or delete test purchases. Delete both transactions to reset the local test. Test behaviour with a clean launch.
6. Switch to **InInstagram** before testing real App Store Connect sandbox products. Codemagic uses this release scheme. The test catalogue is excluded from the app bundle.

```sh
git clone https://github.com/hudorvis/HV-In.Instagram.git
cd HV-In.Instagram
open InInstagram.xcodeproj
```

## 2. Check GitHub and prepare signing

1. The source is already on [main](https://github.com/hudorvis/HV-In.Instagram/tree/main). Check for `codemagic.yaml` and the Xcode project at the top level. No second repository or ZIP upload is required.
2. Open [Actions → iOS checks](https://github.com/hudorvis/HV-In.Instagram/actions/workflows/ios.yml). A green result confirms Swift checks, simulated login tests and compilation for the iOS Simulator. Signing and purchases still need device testing.
3. Use the same Apple team as In.Sync. In [Codemagic](https://codemagic.io/apps) open your team settings and **Code signing identities → iOS certificates**. Identify the valid **Apple Distribution** certificate with its private key. Note its serial number and expiry. Reuse it if possible. Never revoke a working certificate to add another app.
4. If the team has no usable certificate, complete the API integration in section 5 first. Then generate an Apple Distribution certificate under Code signing identities or upload a password-protected .p12 exported with its private key. A .cer alone cannot sign builds.
5. The repository is public. Never commit API keys, signing files, access tokens, user exports, unredacted receipts or login secrets. Use manual builds of trusted commits on main.

## 3. Apple Developer registration

1. Open [Certificates, Identifiers & Profiles](https://developer.apple.com/account/resources/identifiers/list). Confirm the correct team.
2. Under **Identifiers** choose **+ → App IDs → App → Continue**. Enter a description such as **Hudor Visual In Instagram**. Select **Explicit** and paste `au.h-v.in.instagram`.
3. Confirm **In-App Purchase** is available for the App ID. If selected automatically, leave it selected. Review and register. Photos access uses the permission description already supplied in the project. No push, Sign in with Apple or iCloud entitlement is required by this implementation.
4. Open [Profiles](https://developer.apple.com/account/resources/profiles/list) and choose **+ → Distribution → App Store Connect**. Choose this new App ID and the Apple Distribution certificate from section 2. Name the profile **HV In Instagram App Store**, generate it and download it.
5. In Codemagic, go to **Team settings → Code signing identities → iOS provisioning profiles**. Fetch the new profile from the Developer Portal or upload the downloaded .mobileprovision. Confirm it has a matching certificate and is for this bundle ID. TestFlight does not require registering the device UDID.

## 4. App Store Connect and the two purchases

1. In [App Store Connect](https://appstoreconnect.apple.com/) open **Business → Agreements**. The Account Holder should accept current agreements including **Paid Apps**. Complete tax and banking information for paid purchases. Check the active team.
2. Open **Apps → + → New App**. Choose iOS, select English (Australia) if available, choose your cleared app name, the exact bundle ID from section 3 and a unique SKU. Set team access and create the record. The working name in the code and icon is **In.Instagram**. Resolve naming rights before public use.
3. In **Pricing and Availability** set the app price to **Free**. Select the markets you intend to support. Choose version **1.0** and manual release while testing.
4. Open **Monetisation → In-App Purchases → +**. Create the two **Non-Consumable** products below, one at a time. Paste each product ID exactly. Check it before creating the record because it cannot be renamed. Keep Family Sharing off for this initial configuration.
5. For each product add a localisation, availability matching the app, and pricing. Choose the zero/free price point for the trial and your desired one-off price for Full Access. The app checks the trial price is zero and gets the full price from Apple.
6. Save the records. Once the purchase screen is visible in Xcode or TestFlight, add a genuine review screenshot showing the relevant button and price to each product. Add review notes. Resolve any missing metadata so both products are **Ready to Submit**. Submit them with version 1.0 in section 10.

| Field | Trial | Permanent purchase |
|---|---|---|
| Type | Non-Consumable | Non-Consumable |
| Reference and display name | 14-day Trial | Full Access |
| Product ID | `au.h-v.in.instagram.trial` | `au.h-v.in.instagram.full` |
| Price | Free (zero) | Your choice, e.g. A$9.99 |
| Description | Try all features for 14 days. No automatic charge. | Unlock all features with a one-off purchase. |

**How expiry works.** InInstagram/Access.swift checks verified StoreKit transactions. InInstagram/Models.swift adds 1,209,600 seconds to the trial’s original purchase date. An active Full Access purchase takes precedence. No subscription or automatic charge is created. A normal reinstall with the same App Store account does not renew the trial. A different account or deliberate clock manipulation is outside this guarantee. The code uses the device time and the latest signed trial date it has observed, without an independent server clock.

## 5. Connect Codemagic

1. In [Codemagic](https://codemagic.io/apps) choose the same team as In.Sync. Open **Team settings → Team integrations → Developer Portal** (Apple Developer Portal or App Store Connect API keys in some versions).
2. Look for an active integration named exactly **In.Sync**. That is the value in your In.Level workflow and the new YAML. If it exists and has access to the correct team, reuse it. If the name differs, change only `integrations.app_store_connect` in the YAML to the actual name.
3. If no suitable key exists, in App Store Connect go to **Users and Access → Integrations → App Store Connect API → Team Keys**. Have the Account Holder request API access if necessary. Generate a team key with appropriate access for signing and uploading, typically App Manager. Record its **Issuer ID** and **Key ID**, and download the private .p8 once. Keep a secure backup. Add these to the Codemagic team integration. Never paste them into the repository.
4. Verify the profile and certificate in section 3. In Codemagic select **Applications → Add application**, choose GitHub, authorise access to **hudorvis/HV-In.Instagram** and select that repository. If it is missing, edit the Codemagic GitHub App installation’s selected repositories to include it.
5. Select the native iOS project and use the checked-in **codemagic.yaml**. Set the application name to **HV-In.Instagram** if it is editable. On **Start new build**, select branch **main** and file workflow **HV-In.Instagram**. No Apple numeric app ID or separate product-ID environment variable is needed by this YAML.
6. For the first Files-only test, leave the login variables unset. To test Instagram links, complete section 8 and rebuild. The login service credentials never go in Codemagic.
7. Start the build. Look for successful checks, profile selection, build numbering, archive, IPA verification and App Store Connect upload. Download the build logs and dSYM if needed for diagnosis. The expected bundle is **au.h-v.in.instagram**.

**Build numbering.** Codemagic passes its workflow BUILD_NUMBER into agvtool. The app version stays 1.0. Each new run should use a new build number. Avoid switching to another workflow with a lower counter. If Apple already received a higher build, raise the counter or add a fixed offset and update the IPA validation to use that same number. Never upload a lower or duplicate number for the same version.

## 6. Get the build on your iPhone or iPad

1. Open **App Store Connect → Apps → your app → TestFlight → iOS**. Wait for Apple to process the uploaded build. Answer any export compliance prompt based on the actual encryption used, including the final login implementation. The project does not pre-answer the declaration.
2. Choose **Internal Testing → +**, create a group such as **Hudor Visual Internal**, add your App Store Connect user, then add the processed 1.0 build. Select automatic distribution for later builds only if you want it.
3. Install Apple’s TestFlight app on your device and accept the invitation. Internal testing can begin once the build is eligible and assigned. External testers may require Beta App Review.
4. The YAML uploads to Apple. Both automatic beta review and public App Review submission are disabled. Add the build to your internal group yourself. Apple’s TestFlight purchase flow uses the sandbox.
5. If product information is missing, allow up to an hour after metadata changes, relaunch and press Retry App Store. Check both IDs, the app record and the active Apple team before rebuilding.

## 7. Verify the first device build

The automated checks run the media reader against portrait, landscape, square and EXIF-rotated JPEGs plus a rotated H.264 file. They compare the staged data byte for byte. Check the final Photos and Files destinations separately on a device.

Open **In.Instagram-Media-Tests.zip** in the Files app to extract it. Choose the four media files, omitting Checksums.txt. On the Files-only build choose **Import**. On the connected build choose **Import from Files**. You can also select up to 50 individual photos and videos from an extracted Instagram export.

| Test | Expected result |
|---|---|
| 1080x1350.png | Portrait, 1080 × 1350, 4:5. Both edge labels are visible. |
| 1080x1080.png | Square, 1080 × 1080. The ring stays circular. |
| 1920x1080.png | Landscape, 1920 × 1080, 16:9. Rotate the device without changing the file. |
| Rotation90.mp4 | H.264 video with AAC audio, 2 seconds, 25 fps. Encoded 640 × 360 with 90° rotation, displayed upright at 360 × 640. |
| Carousel and filters | Swipe, expand, play, close, switch between All Media, Photos and Videos. Save All applies to the visible filter. |
| Photos | Allow Add Photos Only. Save one, then Save All. Confirm four distinct items, correct orientations and sound. Try saving again and check the duplicates message. |
| Denied permission | Deny Photos access. Check the error, then choose Settings → Save to → Files. |
| Files | Export to a new folder. Compare SHA-256 values with Checksums.txt using the command below. Filenames may differ. The hashes should match. |
| History | Confirm Photos saves have thumbnails and dates. Clear History, then confirm the original items remain in Photos. Files exports have no history entry. |
| Licence | Confirm a trial, record the expiry, delete and reinstall via TestFlight with the same account, and check the expiry is unchanged. Restore Purchases if needed. Purchase Full Access during the trial and retest after reinstall. |
| Switching sources | On a connected build, import from Files, then paste an invalid link. Verify the previous preview clears and Save is unavailable. Disconnect during a post load and confirm the old account’s preview cannot reappear. |
| Cancel sign-in | Cancel the connection in Settings. A late reply must leave Connect Instagram available. |
| Expiry | Use a separate trial-only account for the full 14-day check. Verify the paywall appears at expiry, Restore works, and no automatic payment occurred. The Swift checks exercise the expiry boundary immediately. |

On a Mac, open Terminal in a folder containing only the exported test originals and run:

```sh
shasum -a 256 ./*
```

The app passes the received file to Photos. The smaller preview and history images are separate. Instagram may have already compressed the source, removed music, or returned a lower-resolution version. The app uses the single authorised media URL returned for each item. It cannot guarantee the camera original or select a higher rendition that Meta does not expose.

## 8. Enable Instagram links

This step requires an Instagram professional test account, a Meta developer app and an HTTPS login service. The included Cloudflare Worker exchanges a login code for a temporary access token. Photos, video and post lookups go directly from the device to Meta. The worker is a separate deployment. Apple purchasing works independently.

### A. Create the login endpoint

1. Open [Cloudflare Workers](https://dash.cloudflare.com/). Under **Workers & Pages** create a Worker, start from the simple Hello World option and deploy it to reserve its address. Use a name such as **hv-in-instagram-login**.
2. Copy its actual HTTPS origin without a trailing slash. For example, replace `https://hv-in-instagram-login.example.workers.dev` everywhere below with your real origin.
3. Open **Edit code**, replace the example module with [Login/worker.mjs](https://github.com/hudorvis/HV-In.Instagram/blob/main/Login/worker.mjs) and deploy. Use module syntax as supplied. The worker returns an error until its configuration is complete.
4. In the Worker settings configure the variables below. Keep credentials in **Secrets**. Disable request logging, traces and any external analytics that capture callback URLs, cookies, bodies or tokens. Check hosting usage, rate limits and charges before opening public access.

| Worker setting | Type | Value |
|---|---|---|
| PUBLIC_ORIGIN | Text | Exact public HTTPS origin without a trailing slash |
| IG_APP_ID | Text | Instagram App ID from the Instagram product on Meta |
| IG_APP_SECRET | Secret | Matching Instagram App Secret |
| STATE_SECRET | Secret | A separate random secret. Generate privately with `openssl rand -hex 32` on your Mac. |

### B. Configure Meta

1. Open [Meta for Developers](https://developers.facebook.com/apps/). Create or select an app with the Instagram API use case. Set up **Instagram API with Instagram Login**. Dashboard labels depend on the selected use case.
2. In Instagram business login settings, register the exact HTTPS redirect URI, for example `https://hv-in-instagram-login.example.workers.dev/callback`. It must match PUBLIC_ORIGIN followed by `/callback`. The iOS scheme `au.h-v.in.instagram://login` is only used for the return from the worker to the app.
3. Use **instagram_business_basic**. Add your own Business or Creator test account to the app’s roles and accept any invitation from Instagram. Complete the app contact, privacy, deletion and deauthorisation requirements displayed by Meta. The supplied service handles start, callback and exchange only. If your configuration requires separate signed deletion or deauthorisation callbacks, implement those endpoints before going live.
4. Set the matching Instagram ID and secret on the worker. Save and deploy. Never put a Meta secret in Info.plist, the Swift app, a GitHub issue or the Codemagic YAML.
5. For users beyond authorised roles, obtain the required Meta access level, reviews, business verification and permission to offer the intended downloads. A successful test login alone does not grant these rights.

### C. Point the iOS build at the service

In the GitHub repository edit **codemagic.yaml** and add the following line directly below XCODE_SCHEME at the same indentation under **environment → vars**. Replace the sample address. This value is a public endpoint.

```yaml
        HV_LOGIN_ORIGIN: "https://hv-in-instagram-login.example.workers.dev"
```

The sample project uses Graph API **v24.0**. Verify the supported version for your Meta app. To change it, set **HV_GRAPH_VERSION** alongside HV_LOGIN_ORIGIN, using the form `vNN.0`. For a local Xcode build change **HVLoginOrigin** and, if required, **HVGraphVersion** in InInstagram/Info.plist instead. Commit the non-secret configuration and start a new build. The Codemagic script writes the values before archiving.

### D. Test the connected build

1. Open **Settings → Connect Instagram**. Complete the browser login and return to the app. Use the same professional account that owns the test post.
2. Copy a direct Instagram post or Reel permalink. Tap **Paste Link**, or paste manually and tap **Load**. Use a direct /p/ or /reel/ link. Redirecting share links and Stories are unsupported.
3. Test a single image, Reel with audio, and a mixed carousel. Check swipe order and dimensions. A post from another account should produce a no-match message. The lookup checks up to 20 API pages, requesting 50 posts per page.
4. Test cancellation, an expired session and Disconnect. Sign in again after relaunch or expiry. The short-lived token is kept in memory. Disconnect forgets the token. Revoke permission separately in Instagram’s Apps and Websites settings.
5. If sign-in fails, compare the exact origin, redirect, Instagram app credentials, permissions, account role and API version. If the app shows only Import, confirm the origin was included in the build. Never paste a callback URL or access token into support requests.

## 9. Prepare public support, privacy and listing details

1. Review the supplied support and privacy drafts under **docs**. Add a monitored private contact method and any disclosures needed for your actual hosting, data retention and distribution regions. Ensure the in-app policy in Components.swift matches. GitHub Issues are public.
2. To host these pages on GitHub, open **Settings → Pages → Build and deployment → Deploy from a branch**. Choose **main** and **/docs**, then Save. Check the Pages deployment result. If you use your own domain, publish equivalent pages there.
3. Open the site address GitHub displays and check the privacy link on a device signed out of GitHub. Typical addresses are `https://hudorvis.github.io/HV-In.Instagram/` and `https://hudorvis.github.io/HV-In.Instagram/privacy.html`. Only use URLs that you have confirmed work. No Pages deployment is assumed.
4. In App Store Connect add the working support and privacy URLs. Complete App Privacy based on both app and service practices. Review any service logs and third-party processing before answering. Complete age rating, category, content rights, availability, pricing and export compliance.
5. Confirm that the use of **Instagram** in the name, icon and listing is authorised. If it is not, choose a cleared name and update the icon, display name, wordmark, privacy and review material before release. Preserve the registered bundle and product identifiers.
6. Capture actual iPhone and iPad screenshots from the submitted build at the sizes requested in App Store Connect. Include an accurate trial and purchase disclosure. Use your own media. Design renders are planning material only.

**Suggested description for the connected version, subject to permission**

Preview and save photos and videos from your own connected Instagram professional account or import files from your device. Inspect dimensions, swipe through carousels and save to Photos or Files without app-side resizing. Try all features free for 14 days. Continuing afterwards requires a one-time Full Access purchase. There is no subscription or automatic charge.

## 10. Submit the build and both products

1. In **Apps → your app → 1.0** select the processed and tested build under **Build**. Confirm its build number against the successful Codemagic run. If you upload another build, explicitly select the replacement before submission.
2. Under **In-App Purchases and Subscriptions** choose the add or select option and attach **14-day Trial** and **Full Access** to the same initial submission. Check both are present. Complete review screenshots, localisations and the one-off price first.
3. Add contact details, accurate review notes and access to an approved test account with test posts when login is enabled. Supply credentials only via the private reviewer fields. Include proof of authorisation for the platform, media saving and branding. Provide a short screen recording if useful.
4. Choose manual release. Save, select **Add for Review**, inspect the submission including both products and choose **Submit to App Review**. After approval test the release configuration, confirm the unlock price and select **Release This Version** when ready.
5. For a subsequent build under 1.0, rerun the same Codemagic workflow. For a new public version, edit MARKETING_VERSION for Debug and Release in Xcode, create the matching App Store version and select the newly processed build.

**Suggested review notes for a configured, authorised build**

> On Download, tap 14 Days of Full Access and then Start 14-day Trial to activate full access. Full Access is a separate non-consumable and can be purchased during the trial in Settings. Restore Purchases is available on the purchase screen and in Settings. Use the supplied test professional account to connect and paste its own post link. Select Save to add a source file to Photos, or select Files in Settings. A local import path is available without Instagram sign-in. After expiry choose Purchase App for permanent access. No automatic charge is made.

## Launch and purchase behaviour

New users can open the main screen and Settings before activation. Selecting Import or Paste Link opens the same offer as the trial button. Media access begins after a verified trial or purchase. Active trials and paid users go straight to the app. After expiry, Purchase App, Restore Purchases and Retry App Store stay visible. The trial control is removed. Restore works independently of the price lookup, which times out after 12 seconds. A timeout does not terminate an active, verified licence. If no price appears, Purchase App first retries the lookup without charging. Once the local price appears, tap again to open Apple’s purchase confirmation. Retry App Store also refreshes missing products. Customers with an active trial can purchase early from Settings.

### Missing purchase controls or prices

The initial entitlement check has a separate 12-second timeout. When it times out or a licence cannot be verified, **Check App Store Access** provides **Restore Purchases** and **Retry App Store**. A failed initial check does not start or expire a trial. A later failed check retains an already verified licence within its existing time limit. Checkout waits until verification succeeds. A late read started before a verified purchase cannot overwrite that purchase.

If the offer has no price, expand **App Store Details**. Compare the displayed IDs against **App Store Connect → Apps → In.Instagram → Monetisation → In-App Purchases → Product ID**, including every capital letter. The reference name is a separate field. The trial must be a free non-consumable and Full Access must be a paid non-consumable. If only Full Access loads, you can still buy it. The free trial requires the one-off price to be shown before activation. If neither loads, recovery controls remain available. See [Apple’s sandbox troubleshooting guide](https://developer.apple.com/documentation/technotes/tn3186-troubleshooting-in-app-purchases-availability-in-the-sandbox).

For a TestFlight check, use a fresh sandbox account, activate the trial, then relaunch offline. Check that the original expiry is preserved. With an expired account, confirm the three controls are visible and no new trial is offered. With a paid account, verify a fresh installation restores access. Repeat with the device in landscape. The automated checks use controlled inputs and cannot validate the live App Store Connect catalogue.

## Troubleshooting

| Symptom | First check |
|---|---|
| No matching profiles | Match the new explicit bundle ID, App Store Connect distribution profile, team, certificate and private key. An In.Sync profile cannot sign this app. |
| Integration does not exist | The YAML integration must match the team API key name exactly, including punctuation. The workflow label stays HV-In.Instagram. |
| Purchase screen has no prices | Confirm app record, both non-consumables, free trial price, agreements, storefront availability and propagation. In Xcode select the Local scheme to isolate App Store Connect issues. |
| Build exists in Codemagic only | Read the publishing log, confirm Apple upload success, team and bundle ID, then check processing and any email from Apple. |
| Duplicate build number | Check the last build Apple accepted. Set a higher counter and make sure the export validation expects the same number. |
| Changes to links do not appear | Origin is compiled into the app. Start a new build after configuration. |
| Media unavailable | Check ownership, account type, permission, link shape and whether Meta supplied every file. Use the original exported file if needed. |

## Official references

- Apple [App Review Guidelines, particularly 3.1.1 and 5.2](https://developer.apple.com/app-store/review/guidelines/), [App IDs](https://developer.apple.com/help/account/identifiers/register-an-app-id/) and [provisioning profiles](https://developer.apple.com/help/account/provisioning-profiles/create-an-app-store-provisioning-profile/)
- Apple [create purchases](https://developer.apple.com/help/app-store-connect/manage-in-app-purchases/create-consumable-or-non-consumable-in-app-purchases/), [submit purchases](https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase/), [StoreKit in Xcode](https://developer.apple.com/documentation/xcode/setting-up-storekit-testing-in-xcode) and [TestFlight purchase testing](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testing-subscriptions-and-in-app-purchases-in-testflight/)
- Codemagic [YAML](https://docs.codemagic.io/getting-started/yaml/), [signing](https://docs.codemagic.io/yaml-code-signing/signing-ios/) and [App Store Connect publishing](https://docs.codemagic.io/yaml-publishing/app-store-connect/)
- [Meta Instagram API](https://developers.facebook.com/docs/instagram-platform/instagram-api-with-instagram-login/), [Worker deployment](https://developers.cloudflare.com/workers/get-started/dashboard/) and [GitHub Pages](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site)
