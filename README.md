# CarCast — videos on your CarPlay screen

A CarVue-style iPhone app: play your own videos, web videos, and IPTV
playlists on the car display through Apple CarPlay. Built for the new
CarPlay video app category in **iOS 27** (WWDC26 session 212, "Rev up your
CarPlay app").

CarCast is a player. It includes no channels, movies, or videos — you add
your own files and sources.

## What it does

| Feature | Where |
| --- | --- |
| **Library** — import videos from Photos or Files (or copy from a computer with Finder); thumbnails, delete, play | iPhone + CarPlay browsing |
| **Web** — built-in browser with YouTube / YouTube Music / Vimeo / Dailymotion / Twitch shortcuts, full-screen video, AirPlay route picker | iPhone (browse on the phone, beam to the car) |
| **Playlists** — M3U / M3U8 playlists from a link, and Xtream Codes accounts (live TV, movies, series) | iPhone + CarPlay browsing |
| **Cast** — mirror the whole iPhone to the car display via ReplayKit screen recording (Control Center → long-press Screen Recording → CarCast) | iPhone live preview; see "Screen mirroring" below |
| **Auto-pause when moving** — playback pauses on the phone once you pass ~5 mph; CarPlay video is suspended by the system while driving | iPhone + CarPlay |
| **CarPlay browsing** — Library / Playlists / Web / Now Playing grid, with progress bars and play/pause state on each row (`CPPlaybackConfiguration`) | CarPlay display |

## How video gets to the car screen

Three ways, in increasing order of setup:

1. **AirPlay (simplest, works today).** Play any video in CarCast on the
   iPhone, tap the AirPlay button, pick the car display. Works in cars that
   support AirPlay video — no CarPlay entitlement needed.
2. **CarPlay video browsing (iOS 27).** Connect to CarPlay and CarCast
   appears on the car home screen. Browse Library and Playlists right on the
   display and tap to play. Requires the `CarPlay video` entitlement (below)
   and a car that supports the video-in-car feature.
3. **Screen mirroring.** The Cast tab starts a ReplayKit broadcast; the
   `CarCastBroadcast` extension encodes the screen to H.264 and the app
   decodes it live (see `Cast/MirrorPreview.swift`).

**Safety rule, enforced by Apple — not by this app:** video on the car
screen only plays while the car is parked. When the car reports video
unavailable (e.g. while driving), playback falls back to audio-only
automatically. There is no way around this in a legitimately signed app.

## What you need to put it on your phone

I built the full project here, but I can't install it on your phone from
this machine — iOS apps need a Mac with Xcode and your Apple Developer
account, same as the Stash app. You need:

1. **A Mac with Xcode 26+** (iOS 27 SDK) and the CarPlay Simulator
   (from the Additional Tools for Xcode package) if you want to test
   without the car.
2. **An Apple Developer account** ($99/yr) — for signing and TestFlight.
   If you don't have one yet, enroll at developer.apple.com.
3. **The CarPlay entitlements.** `com.apple.developer.carplay-video` and
   `com.apple.developer.carplay-audio` are already in
   `CarCast/CarCast.entitlements`, but Apple grants them per developer:
   request them at developer.apple.com/contact/carplay (choose the video
   and audio categories). Until Apple grants them, Xcode will refuse to
   sign the app — that's expected, not a bug.
4. **iPhone on iOS 27** (iPhone 11 or newer) and a **car that supports the
   video-in-car feature**. If your car doesn't, the app simply won't appear
   on the CarPlay home screen — AirPlay (way 1 above) is the fallback.

## Build & install

```sh
# Open the project (generated project.pbxproj is already in the repo).
open CarCast.xcodeproj
# Or regenerate it from the spec if you prefer:
#   brew install xcodegen && xcodegen
```

1. In Xcode, select the **CarCast** target → Signing & Capabilities →
   pick your Team (your Apple Developer account).
2. Add an app icon in `CarCast/Assets.xcassets/AppIcon.appiconset`
   (currently an empty placeholder — Xcode warns, but it builds).
3. Plug in your iPhone, select it as the run destination, and press Run.
   The app and its broadcast extension install together.
4. On the phone: Settings → General → CarPlay → your car → Customise,
   and make sure CarCast is shown.
5. To share with others, archive and distribute via TestFlight.

**Note:** this project was written and structurally checked on a Linux
machine without Xcode, so it hasn't been compiled yet. The first build in
Xcode is the real test — if the iOS 27 SDK names anything differently
(most likely candidate: `CPPlaybackConfiguration` details in
`CarPlay/CarPlayCoordinator.swift`, per WWDC26 session 212), Xcode will
flag it and it's a one-line fix.

## Screen mirroring — what's done, what's next

Done: the broadcast picker, the `CarCastBroadcast` extension
(`SampleHandler.swift`, VideoToolbox H.264 encoding to Annex B in the
shared App Group container), and a live on-phone preview
(`MirrorPreview.swift`, VideoToolbox decoding).

Next step: feeding that live stream into the CarPlay video pipeline. The
standard way is a tiny local HLS relay — the extension's frames become an
HTTP Live Stream served on localhost, and the shared `AVPlayer` plays
`http://localhost:<port>/live.m3u8`, which AirPlay/CarPlay then shows.
That relay isn't in this version; the capture half is, and the player half
already handles any HLS URL as a playlist item.

## Project map

```
CarCast.xcodeproj/          generated Xcode project (see tools/gen_project.py)
project.yml                 XcodeGen spec (regenerate the project if needed)
CarCast/
  App/                      SwiftUI entry, tabs, settings
  Player/                   VideoItem model, PlaybackManager (AVPlayer +
                            AirPlay + Now Playing + speed auto-pause), PlayerView
  Library/                  local video store (Photos/Files import, thumbnails)
  Web/                      WKWebView browser + AirPlay route picker
  Playlists/                M3U parser, Xtream Codes client, shared PlaylistStore
  Cast/                     ReplayKit broadcast picker + live mirror preview
  CarPlay/                  CarPlay scene delegate + browsing/playback coordinator
  Info.plist                scene manifest (CarPlay + main), ATS, location usage
  CarCast.entitlements      CarPlay video + audio, App Group
CarCastBroadcast/
  SampleHandler.swift       ReplayKit broadcast extension (screen → H.264)
  Info.plist                broadcast upload extension declaration
  CarCastBroadcast.entitlements  App Group (shared with the app)
tools/gen_project.py        regenerates CarCast.xcodeproj/project.pbxproj
```

## Credits / references

- Apple, WWDC26 session 212 — "Rev up your CarPlay app" (CarPlay video
  apps, `CPPlaybackConfiguration`, Mini Player, voice control).
- CarVue (carvue.app) — the feature model: saved videos, online sources,
  screen cast, speed-based pause.
