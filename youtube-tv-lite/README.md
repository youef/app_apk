# YouTube TV Lite

Minimal Android TV-oriented YouTube launcher using the official YouTube mobile website in Android WebView.

- Minimum Android: 4.4.4 / API 19
- Target SDK: 31
- Landscape
- Leanback launcher entry
- D-pad navigation is delegated to the YouTube website/WebView
- Opens YouTube URLs shared to the app
- No third-party playback extraction, ad bypass, or DRM circumvention

## Build
GitHub Actions workflow: `.github/workflows/build-youtube-tv-lite.yml`
The workflow builds a debug APK and publishes it as an Actions artifact.

## Compatibility note
YouTube's website and playback support depend on the TV's installed Android System WebView and current YouTube requirements. Android 4.4.4 is obsolete, so successful playback on every KitKat device cannot be guaranteed.
