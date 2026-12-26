# In.Instagram

Hudor Visual · iOS and iPadOS 17+ · v26.12.27.02 · 1.0

[Setup, signing, TestFlight and submission guide](docs/Setup.md) · [Build results](https://github.com/hudorvis/HV-In.Instagram/actions) · [Support](https://github.com/hudorvis/HV-In.Instagram/issues)

## First run

Open `InInstagram.xcodeproj` with Xcode. Run the **InInstagram-Local** scheme for simulated StoreKit products. On the Download screen tap **14 Days of Full Access**, then **Start 14-day Trial** and import photos or videos from Files. Select **InInstagram** for sandbox or distribution. The Codemagic workflow **HV-In.Instagram** uses the existing **In.Sync** team API integration and needs a new App Store Connect profile for `au.h-v.in.instagram`.

## Media sources

The default configuration supports local originals and extracted Instagram export files. A configured HTTPS login service enables lookup of a connected professional account’s own direct post or Reel links. The optional Cloudflare Worker in `Login/` only exchanges sign-in credentials. App and server credentials are never committed to this project. Confirm platform rights and brand permission before public distribution. This project is independent of Meta.

The app offers original-file imports to Photos and copies to Files. Photos history stores up to 500 small thumbnails and content hashes locally. Preview dimensions account for EXIF orientation and video transforms. The media supplied by Meta can differ from the file originally uploaded.

## Verification

GitHub Actions runs Swift policy checks, verification timeout and restore tests, simulated purchase races, mock API and login tests, and a Release simulator build. Media checks compare staged bytes with the originals and verify JPEG orientation and rotated H.264 video dimensions. For signing, test purchases, media acceptance checks and release prerequisites see the [full guide](docs/Setup.md). No automatic App Review submission is configured.
