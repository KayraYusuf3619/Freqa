<p align="center">
  <img src="assets/logo.png" width="128" alt="Freqa Logo" />
</p>

<h1 align="center">Freqa</h1>

<p align="center">Fast, ad-free, open-source Studio Obsidian music streaming and offline audio player for iOS.</p>

<p align="center">
  <a href="https://discord.gg/6tArYatvR9">
    <img src="https://img.shields.io/badge/Discord-Join%20Freqa%20Community-5865F2?style=for-the-badge&logo=discord&logoColor=white" alt="Join Freqa Discord" />
  </a>
</p>

## Features

### Playback & Audio Engine
- **Studio Obsidian Design (v3.3+)** — Refined dark-first interface with dynamic artwork-extracted ambient glows across Home, Mini-Player, Full Player, Playlist/Artist hero headers, and Lyrics.
- **Fast Stream Resolution & Offline Downloads** — Multi-source `StreamResolver` engine with instant playback start, `.m4a` / HLS / `.flac` / `.wav` / `.alac` downloads, custom Files folder export, and background download queue controls.
- **Native Background & Lock-Screen Playback** — Streams directly through Apple's `AVPlayer` with full Lock Screen, Control Center, AirPlay (`AVRoutePickerView`), and headphone route-change support.
- **Crossfade & Gapless Playback** — Configurable 0–12s smooth crossfade transitions, gapless playback, and audio normalization.
- **6-Band Equalizer** — Live interactive CoreGraphics 6-band EQ with 13 presets (*Flat, Bass Booster, Bass Reducer, Vocal Booster, Electronic, Hip-Hop, Rock, Pop, Acoustic, Jazz, Classical, Late Night, Podcast*).
- **Playback Speed & Sleep Timer** — Adjustable playback speed from `0.5x` to `2.0x` and sleep timer presets (5m–1h or *End of Track*).
- **3-State Shuffle & Repeat** — Cycle through *Off → Shuffle → Smart Shuffle* and *Off → Repeat All → Repeat One*.

### Library, Lyrics & Community
- **Freqa Together** — Real-time collaborative listening sessions (host & join nearby over Wi-Fi/Bluetooth) with synced play/pause/seek and a shared live queue.
- **Your Library & Offline Playlists** — Dedicated *Offline* playlists tab, *Offline Only* filter inside playlists, persistent per-playlist sort preferences, **Multi-Select + Select All** bulk actions, YouTube Music playlist sync, and local audio import (`.mp3`, `.m4a`, `.wav`, `.flac`).
- **Animated Word-Synced Lyrics & Lyric Cards** — Multi-provider synced lyrics (LRCLIB, NetEase, YouTube) with spring animations, progressive karaoke highlight, manual offset drawer, and shareable lyric card image generation.
- **Freqa Wrapped (Listening Stats)** — Track total listening minutes, top songs, top artists, peak listening hours, and export a shareable Wrapped summary card.
- **Community & Support** — Official [Freqa Discord](https://discord.gg/6tArYatvR9) with dedicated ticket panels for feature suggestions and bug reports, plus optional Discord Rich Presence in Settings.

## Building & Installing (IPA)

Freqa uses **XcodeGen** and **GitHub Actions** to run automated `XCTest` iOS Simulator checks and compile an unsigned `.ipa` automatically on every push to `main`:

1. Download the latest **`Freqa-IPA`** artifact from the **Actions** tab (or fork/clone and run **Build Freqa iOS IPA**).
2. Extract `Freqa.ipa`.
3. Sideload `Freqa.ipa` onto your iPhone (iOS 15.0+) using **SideStore**, **AltStore**, or **Sideloadly**.
4. Need help or found a bug? Join our [Discord Server](https://discord.gg/6tArYatvR9) and open a ticket in `#support-and-bugs` or `#suggestions`.

## Tech Stack
- **Language & UI:** Swift 5, UIKit, Compositional Layouts, CoreGraphics
- **Audio & Media:** AVFoundation (`AVPlayer`, `AVAudioSession`), AVKit (`AVRoutePickerView`), MediaPlayer (`MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`)
- **Testing & CI:** `XCTest` (iOS Simulator unit & UI smoke suite), XcodeGen (`project.yml`), GitHub Actions (`macos-15-intel`)

## Disclaimer
Freqa is an independent, non-commercial open-source project and is not affiliated with, endorsed by, or connected to YouTube, Google, or Spotify.