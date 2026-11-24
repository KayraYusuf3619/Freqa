<p align="center">
  <img src="assets/logo.png" width="128" alt="Freqa Logo" />
</p>

<h1 align="center">Freqa</h1>

<p align="center">Fast, ad-free, open-source music streaming and offline audio player for iOS.</p>

## Features

### Playback & Audio Engine
- **Native Background & Lock-Screen Playback** — Streams directly through Apple's `AVPlayer` with full Lock Screen, Control Center, AirPlay (`AVRoutePickerView`), and headphone route-change support.
- **Crossfade & Gapless Playback** — Configurable 0–12s smooth crossfade transitions, gapless playback, and audio normalization.
- **6-Band Equalizer** — Interactive 6-band EQ with 13 presets (*Flat, Bass Booster, Bass Reducer, Vocal Booster, Electronic, Hip-Hop, Rock, Pop, Acoustic, Jazz, Classical, Late Night, Podcast*).
- **Playback Speed** — Adjustable playback speed from `0.5x` to `2.0x`.
- **Sleep Timer** — Presets from 5 minutes to 1 hour plus *End of Track*, with gentle fade-out before pausing.
- **3-State Shuffle & Repeat** — Cycle through *Off → Shuffle → Smart Shuffle* (automatically weaves related recommendations into your queue) and *Off → Repeat All → Repeat One*.
- **Autoplay & Song Radio** — Automatically queues related songs when your playlist finishes, or start an instant Song Radio from any track.

### Library, Discovery & Social
- **Freqa Together** — Real-time collaborative listening sessions (host & join nearby over Wi-Fi/Bluetooth) with synced play/pause/seek and a shared live queue.
- **Home & Discovery** — Time-of-day greeting, *Jump Back In* (Recently Played), *Your Liked Songs*, and personalized music carousels.
- **Search & Browse** — Dedicated Search tab with 12 genre & mood browse cards, recent search history, and song/playlist filtering.
- **Your Library** — Manage *Liked Songs*, custom local playlists (create, add/remove, drag-to-reorder, batch download), synced YouTube Music playlists, offline downloads, followed artists, and local audio files.
- **Local Audio Import** — Import `.mp3`, `.m4a`, `.wav`, and `.flac` files directly from the iOS Files app with automatic ID3/metadata extraction.
- **Up Next Queue** — *Play Next*, *Add to Queue*, drag-to-reorder, swipe-to-remove, and clear queue.
- **Word-Synced Lyrics & Shareable Lyric Cards** — Multi-provider synced lyrics (LRCLIB, NetEase, YouTube) with manual offset adjustment and Spotify-style shareable lyric card image generation.
- **Freqa Wrapped (Listening Stats)** — Track total listening minutes, top songs, top artists, peak listening hours, and export a shareable Wrapped summary card.
- **Privacy & Integrations** — *Private Session* toggle, *Data Saver* mode, Dark/Light/System appearance, and optional Discord Rich Presence webhook support.

## Building & Installing (IPA)

Freqa uses **XcodeGen** and **GitHub Actions** to compile an unsigned `.ipa` automatically on every push to `main`:

1. Fork or clone this repository.
2. Open the **Actions** tab and run **Build Freqa iOS IPA** (or push a commit to `main`).
3. Download the **`Freqa-IPA`** artifact from the completed workflow run and extract `Freqa.ipa`.
4. Sideload `Freqa.ipa` onto your iPhone (iOS 15.0+) using **Sideloadly**, **AltStore**, or **SideStore**.

## Tech Stack
- **Language & UI:** Swift 5, UIKit, Compositional Layouts
- **Audio & Media:** AVFoundation (`AVPlayer`, `AVAudioSession`), AVKit (`AVRoutePickerView`), MediaPlayer (`MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`)
- **Project Generation & CI:** XcodeGen (`project.yml`), GitHub Actions (`macos-latest`)

## Disclaimer
Freqa is an independent, non-commercial open-source project and is not affiliated with, endorsed by, or connected to YouTube, Google, or Spotify.