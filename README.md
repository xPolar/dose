<p align="center"><img src="docs/hero.png" alt="Dose on iPhone: substance detail, Log dose with the IR/XR picker, the Today curve, and the Live Activity" width="100%"></p>

# Dose

Dose is a native SwiftUI dose tracker for iOS and macOS with a pharmacokinetics engine and a dark OLED interface. It estimates how much of a substance is in your body and where you are on its effect curve, from onset to wear-off.

I built it with [Capy](https://capy.ai) as a personal replacement for [Piru](https://github.com/kageroumado/piru). It uses Piru's substance data, but immediate release (IR) and extended release (XR) are first-class forms, and the interface is simpler.

Everything stays on the device. Dose has no account, no server, and no analytics.

## Features

- **IR/XR release picker** across 17 product families (Adderall, Dexedrine, Vyvanse, Ritalin, Concerta, Focalin, Wellbutrin, Xanax and others). Each form has its own release profile. Adderall XR, for example, releases 50% of the dose at once and 50% about 4 hours later, so its curve has two peaks.
- **One-compartment PK engine** with first-order and zero-order inputs, absorption lag, and a meal delay. The Today chart switches between **Effect** (the felt curve), **In body** (estimated plasma amount), and **Both**.
- **Live Activities, Dynamic Island, and Home Screen widgets** show the current amount, the phase, and when the dose wears off.
- **Catalog of 1,688 substances, 37 products, and 95 interaction rules.** Dose warns when the doses you have active form a risky combination.
- **Local storage with SwiftData.** You can export a JSON backup, optionally encrypted with AES-256-GCM using a key derived from your password with PBKDF2. Face ID lock is optional.
- **Weed pen tracking.** Log a Light, Normal, or Heavy puff, time a draw by holding a button, or backfill a session. Save carts with size, THC %, and oil type; a default cart works with no setup. When you mark a cart empty, Dose divides its THC by your logged puffs to calibrate your mg per puff. THC in body shows as a range, not a precise number.
- **Log without unlocking.** The Log Weed Pen Hit shortcut works with an NFC tag automation or the Action Button, and the pen Live Activity has a +1 button on the Lock Screen and in the Dynamic Island.
- **Optional body profile.** Weight, height, sex, and birth year, entered by hand or read from Apple Health. Alcohol uses the Watson body-water formula (Widmark when fields are missing), caffeine uses mg/kg zones and your metabolism speed, and each substance has a Low, Normal, or High tolerance. Changes recalculate curves; logged amounts never change.
- **Native macOS app** built from the same code.

## Requirements

- Xcode 26.2 or later
- iOS 26.2 or macOS 26.2 or later

## Build with Xcode

1. Clone the repository and open the project:

   ```sh
   git clone https://github.com/xPolar/dose.git
   cd dose
   open Dose.xcodeproj
   ```

2. Set your signing team and a bundle ID prefix that you own. Copy the example config, then edit it:

   ```sh
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

   ```
   DEVELOPMENT_TEAM = ABCDE12345
   DOSE_BUNDLE_ID_PREFIX = com.yourname
   ```

   `Config/Local.xcconfig` is gitignored. The prefix sets the bundle IDs of the app, the widget extension, and the shared app group. A free Apple ID (Personal Team) works. Apps signed with a free account expire after 7 days.

   Apple Health sync needs the HealthKit capability, which Xcode adds to your App ID when it signs. If your team cannot sign HealthKit, add `DOSE_IOS_ENTITLEMENTS = Config/Dose-iOS-NoHealth.entitlements` to `Config/Local.xcconfig`. The body profile still works by hand.

3. Select the **Dose** scheme for iPhone or iPad, or **DoseMac** for the Mac, and run.

To run the tests from the command line:

```sh
xcodebuild -project Dose.xcodeproj -scheme DoseMac -destination 'platform=macOS' test
```

If you change `project.yml`, regenerate the project with [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen && xcodegen generate`).

## Install the IPA

Each [release](https://github.com/xPolar/dose/releases) includes `Dose-unsigned.ipa`. It has no signature and no provisioning profile. Sign and install it with your own Apple ID through one of these tools:

- [AltStore](https://altstore.io) or [SideStore](https://sidestore.io): open the IPA from the Files app or the share sheet.
- [Sideloadly](https://sideloadly.io): drag the IPA in, sign in with your Apple ID, and start the install.

## Catalog and architecture

The bundled catalog, `Dose/Resources/catalog.json`, is built from a Piru checkout:

```sh
python3 -I Tools/build_catalog.py /path/to/piru Dose/Resources/catalog.json
```

`Tools/build_catalog.py` reads Piru's substance database and curated JSON files (products, release profiles, effect courses, food effects, interaction rules). `Tools/release-axis.json` is Dose's own data. It groups products into IR/XR families and adds release profiles that Piru does not have (Xanax XR, Dexedrine Spansule, Vyvanse), each with its label source.

| Path | Contents |
|-|-|
| `Dose/Engine` | PK model, effect curves, interaction checks |
| `Dose/Catalog` | Catalog loading and search |
| `Dose/Model` | SwiftData models and backup |
| `Dose/UI` | Today, Log dose, Weed pen, Routines, Library, Settings, Body & tolerance |
| `Dose/Intents` | App Intents and Shortcuts (Log Weed Pen Hit) |
| `DoseWidgets` | Live Activity, Dynamic Island, Home Screen widget |
| `Shared` | Code shared by the app and the widget extension |
| `DoseTests` | Swift Testing suite for the engine, catalog, interactions, backup, body profile, and weed pen |

## License and attribution

Dose is licensed under [GPL-3.0](LICENSE). The substance catalog comes from [kageroumado/piru](https://github.com/kageroumado/piru) at commit `5d5cf3e`, also GPL-3.0, and Piru's rows cite their own sources (PsychonautWiki, TripSit, dose.wiki, DailyMed labels, published literature). See [NOTICE.md](NOTICE.md).

## Disclaimer

Dose is not a medical device and does not give medical advice. Its curves are population-level estimates from published data, and your body can differ. Do not use Dose to decide how much to take or when. Ask a doctor or pharmacist.
