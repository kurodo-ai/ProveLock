<div align="center">
  <img src="LockApp/Assets.xcassets/IconPreviewDawnNavy.imageset/preview.png" width="112" height="112" alt="ProveLock App Icon" />
  <h1>ProveLock</h1>
  <p><strong>Proof-gated iOS Screen Time app blocker — earn your unlock through real-world action, not willpower.</strong></p>
  <p>
    <img alt="Platform" src="https://img.shields.io/badge/platform-iOS-black?style=flat-square&logo=apple" />
    <img alt="Language" src="https://img.shields.io/badge/Swift-5.10-F05138?style=flat-square&logo=swift&logoColor=white" />
    <img alt="UI" src="https://img.shields.io/badge/UI-SwiftUI-0071E3?style=flat-square" />
    <img alt="Tests" src="https://img.shields.io/badge/LockCore%20Tests-109%20Unit%20Tests-2ea44f?style=flat-square" />
    <img alt="License" src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" />
  </p>
</div>

---

## Overview

**ProveLock** is a native iPhone app built with **SwiftUI**, Apple's **Screen Time APIs** (`FamilyControls`, `ManagedSettings`, `DeviceActivity`), **WidgetKit / ActivityKit**, and **Vision AI** (`Gemini 3.5 Flash-Lite` with Anthropic fallback).

Instead of honor-system timers that are easy to dismiss, ProveLock locks distracting apps/categories/websites on schedule and unlocks them only when you submit verifiable proof of completing your planned To-Dos:

- **Live Camera AI Photo Proof** — Take an in-app photo (no camera roll access) verified by Vision AI, with on-device 0-cost luminance/blur pre-checking (`PhotoQualityGate`), `MEDIA_RESOLUTION_LOW` + structured JSON schema optimization, and daily/cooldown quota guards (`PhotoJudgeQuota`). Photos stay strictly in memory and are never saved to disk.
- **Countdown Timer Proof** — Complete a focused session tracked in real time across the app, Lock Screen, and Dynamic Island Live Activity.
- **Timed Focus Blocks & Quick Focus** — Schedule recurring/one-off focus windows or launch a 30-minute focus lock in one tap from Home, Control Center, or Apple Shortcuts.
- **Honest 3-Minute Escape Hatch** — When you genuinely cannot complete a task, a persistent 3-minute friction wait lets you unlock without trapping you—honestly separated from clean-clear streaks in history.
- **Strict Tamper Protection** — Optional AppBlock-style OS protection (`denyAppRemoval` + `requireAutomaticDateAndTime`) enforced across both foreground and background `DeviceActivityMonitor` extensions, with lock-time immutability and a 3-minute friction wait to weaken always-on mode.

---

## Architecture (6 Targets + Pure Swift Core)

All scheduling, state transitions, tamper-resistance policies, AI request encoding, and persistence invariants live in **`Packages/LockCore`** (pure Swift Package with **109 unit tests**), shared across the app and all 5 iOS extensions via an App Group container.

```mermaid
flowchart TB
    Core["Packages/LockCore\n(State Engine · AIJudge · StrictProtectionPolicy · PreLockReminderPlanner)"]
    Group[("App Group Container\nState · Records · Theme · Selection")]

    App["LockApp\nSwiftUI Main App · App Intents · Shortcuts"]
    Monitor["LockMonitor\nDeviceActivityMonitor Extension\n(Background auto-shield & Strict Protection)"]
    ShieldUI["LockShieldConfig\nShieldConfiguration Extension\n(4-Theme Custom Brass Padlock Shield)"]
    ShieldAct["LockShieldAction\nShieldAction Extension\n(Notification Handoff → Proof / Escape)"]
    Report["LockReport\nDeviceActivityReport ExtensionKit\n(Real Usage Onboarding Charts)"]
    Widget["LockWidget\nHome / Lock Screen / StandBy Widgets\nDynamic Island Live Activity · Control Center"]

    App --> Core
    Monitor --> Core
    ShieldUI --> Core
    ShieldAct --> Core
    Widget --> Core

    App <--> Group
    Monitor <--> Group
    ShieldUI <--> Group
    ShieldAct <--> Group
    Widget <--> Group
    App --> Report
```

### Highlights
- **Two Lock Modes**: *All-Clear Daily Lock* (unlocks once all of today's To-Dos are proved) and *Per-To-Do Scheduled Lock* (independent time windows throughout the day).
- **Cost-Optimized Vision Pipeline**: Downscaled `640px` JPEG + `MEDIA_RESOLUTION_LOW` + strict `responseSchema` + `maxOutputTokens: 120` + on-device dark/flat-frame rejection (`~360` total tokens per request).
- **Native iOS Ecosystem Integration**:
  - Home Screen (Small / Medium), Lock Screen (Circular / Rectangular / Inline), and high-contrast **StandBy** widget layouts
  - **Dynamic Island & Lock Screen Live Activity** for active timers, focus blocks, and 3-minute waits
  - **Control Center (`ControlWidget`)** 1-tap 30-minute focus lock & **App Intents** for Apple Shortcuts / Siri
  - 5-minute pre-lock warning notifications (`PreLockReminderPlanner`)
  - 14-day / monthly calendar history & privacy-safe share card export (`ImageRenderer`)
  - 4 cohesive themes (*Cool Light*, *Dawn Navy*, *Charcoal*, *Chalkboard Green*) with matching alternate app icons, procedural sound effects, haptics, Dynamic Type (`aXXXL`), VoiceOver, and Reduce Motion support.

---

## Project Structure

```text
.
├── LockApp/                      # Main SwiftUI iOS app (Home, Rules, Photo/Timer/Escape Proof, History, Onboarding, Settings, App Intents)
├── Extensions/
│   ├── LockMonitor/              # DeviceActivityMonitor (background auto-lock & Strict Protection sync)
│   ├── LockShieldConfig/         # Custom themed Screen Time Shield UI
│   ├── LockShieldAction/         # Shield CTA → local notification deep-link routing
│   ├── LockReport/               # ExtensionKit DeviceActivityReport onboarding analytics
│   ├── LockWidget/               # Home / Lock Screen / StandBy Widgets, Live Activity, Control Center button
│   └── Entitlements/             # FamilyControls & App Group entitlements
├── Packages/
│   └── LockCore/                 # Pure Swift Package (engine, storage, AIJudge, policies, 109 XCTest cases)
├── Config/Base.xcconfig          # Shared build settings (includes gitignored Secrets.xcconfig)
├── Secrets.xcconfig.example      # Template for local API keys & Apple signing Team ID
└── project.yml                   # XcodeGen project specification
```

---

## Running Tests & Building Locally

### 1. Run `LockCore` Unit Tests (no API key or signing required)

```bash
cd Packages/LockCore
swift test
```

All **109 tests** run locally in under 1 second (`108 pass`, `1 live-API smoke test skipped` when no key is set).

### 2. Generate Xcode Project & Configure Local Secrets

1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
2. Copy the local secrets template (gitignored):
   ```bash
   cp Secrets.xcconfig.example Secrets.xcconfig
   ```
3. Fill in your own values in `Secrets.xcconfig`:
   - `DEVELOPMENT_TEAM`: Your Apple Developer Team ID (FamilyControls capability is required for real third-party app blocking on a physical iPhone).
   - `GEMINI_API_KEY`: Optional Google Gemini API key for live camera photo proof.
4. Generate and open the project:
   ```bash
   xcodegen generate
   open LockApp.xcodeproj
   ```

---

## Privacy & Security by Design

- **No Photo Persistence**: Captured proof photos exist only in transient memory for AI verification, are obscured when the app moves to the background (`PrivacyCoverView`), and are immediately discarded.
- **No Committed Secrets**: API keys and signing Team IDs live strictly in gitignored `Secrets.xcconfig`.
- **No Telemetry**: All To-Do rules, schedules, and streaks remain on-device inside your private App Group container.

---

## 日本語サマリー

**ProveLock** は、「気合いや自己申告」ではなく **写真AI証明（その場撮影のみ・カメラロール不可）** や **タイマー証明** をクリアすることで初めてスマホのアプリ制限を解除できる、iPhone 向けのネイティブ自己規律ロックアプリです。

- **6ターゲット構成 + Swift Package コア**：本体 (`LockApp`)、バックグラウンド自動ロック (`LockMonitor`)、カスタム遮断画面 (`LockShieldConfig` / `LockShieldAction`)、実測スクリーンタイム診断 (`LockReport`)、ホーム/ロック画面/StandBy ウィジェット・Live Activity・コントロールセンター (`LockWidget`) の全状態を一貫管理（`LockCore` 単体テスト **109件**）。
- **公開を見据えた AI コスパ最適化**：端末内 0円品質チェック（真っ暗・単色壁の即時却下）、`640px` リサイズ、`MEDIA_RESOLUTION_LOW` + `responseSchema` による最小トークン設計、クールダウン＆日次上限ガードを搭載。
- **抜け道防止（Strict Protection）**：ロック中のルール改ざん禁止に加え、`ManagedSettings` による「アプリ削除禁止」「時刻手動変更の禁止」と、常時オン引き下げ時の3分待機に対応。
- **誠実な非常解除と継続設計**：どうしてもできない日の「3分待ちで解除」を正直に記録しつつ、14日／月間スタンプ・連続クリア記録・達成シェアカード・5分前予告通知・ショートカット連携を備えています。
