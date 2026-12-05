# isme.gg

isme.gg is a native media app for Android phones, Android TV and Windows x64. Browse movies, TV series, anime and Filipino cinema, then play media you have permission to access.

[Download APK](https://github.com/bastilavarias/isme.gg/releases/latest/download/isme.apk) · [Windows installer](https://bastilavarias.github.io/isme.gg/#download) · [Official website](https://bastilavarias.github.io/isme.gg/) · [Latest release and changelog](https://github.com/bastilavarias/isme.gg/releases/latest) · [Report a problem](https://github.com/bastilavarias/isme.gg/issues/new)

![isme.gg on Android TV, showing poster focus, changing artwork and episode navigation](web/assets/screenshots/tv-hero.gif)

## Android TV

![A series details screen with seasons and episode cards](web/assets/screenshots/tv-showcase.png)

Use the D-pad to browse posters, switch catalogs and move between seasons. The layout keeps artwork and navigation readable from across the room.

## Android phones and tablets

<p>
  <img src="web/assets/screenshots/mobile-home.png" width="225" alt="isme.gg portrait home screen with a featured film and bottom navigation">
  <img src="web/assets/screenshots/mobile-details.png" width="225" alt="isme.gg film details on an Android phone">
</p>

Browse in portrait or landscape. Search across categories and resume supported titles from Continue watching. The fullscreen player offers seeking, subtitle options and audio track selection when available.

## Install and update

1. Get the current signed APK from the [official download page](https://bastilavarias.github.io/isme.gg/#download). The page shows its version, publication date, file size and changelog.
2. On your phone or TV, open the downloaded APK. On Android TV, transfer it from another device if needed.
3. Follow Android's installation prompts. If Android asks for permission, allow installation for the app opening the APK. You can revoke that permission afterward.
4. Open isme.gg from the Android or Android TV launcher. To check for a newer stable build, open the app menu and choose **Check updates**.

The same APK supports phones, tablets and Android TV running **Android 9 or later** on **ARM64** or **ARMv7**. Published releases include a SHA-256 checksum and an update manifest.

## Windows x64

Download the published Windows installer from the [official download page](https://bastilavarias.github.io/isme.gg/#download). The per-user installer bundles the local playback engine and Java runtime; separate Java, Flutter or Maven installation is not required. Windows may display a confirmation for the unsigned installer. Installed public builds check for compatible updates automatically; choose Update now to download and verify the installer. See [desktop development and validation](desktop/README.md).

## Architecture and privacy

Flutter renders the phone and TV interfaces. A Java Android bridge runs libtorrent4j on the device and serves app-private playback over an authenticated loopback connection. The native player uses Android Media3. GitHub Pages serves the website, and GitHub Releases provides the signed APK and update metadata.

Browsing requires external metadata services. Watch history, playback settings and the catalog cache are stored on the device. Playback can connect to peers that can see your network address. Use only media you have permission to access. Streaming platform names indicate discovery filters and availability information. isme.gg is independent of those services.

## Development and support

Start with the [documentation index](docs/README.md) for architecture, development, testing and release notes. The [development guide](docs/DEVELOPMENT.md) covers the pinned Android and Flutter toolchain and emulator instructions; the [release guide](docs/RELEASE_UPDATES.md) explains release signing and updater verification. Include your app version, Android version, device model and reproduction steps in a [bug report](https://github.com/bastilavarias/isme.gg/issues/new).

## Preview credits

The browsing captures show isme.gg's Android and Android TV catalogs. The [website](https://bastilavarias.github.io/isme.gg/) uses posters from [TMDB](https://www.themoviedb.org/) and streaming platform data and logos from JustWatch via TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB. The TMDB logo is by Travis Bell and used unmodified under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). [Logo source](https://commons.wikimedia.org/wiki/File:Tmdb.new.logo.svg).

The player screenshot features **Tears of Steel** © Blender Foundation / mango.blender.org. [Film source](https://commons.wikimedia.org/wiki/File:Tears_of_Steel_1080p.webm). [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/).
