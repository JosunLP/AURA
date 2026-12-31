# AURA

*Your media. Your way.* A player for music, audiobooks, podcasts and videos on Android and iOS: no ads, no account, no
trackers. It works offline and connects only to servers you set up yourself, and to Google Play if you want to
support AURA in the version from there.

## Status

The current version is **1.5.0**; [CHANGELOG.md](CHANGELOG.md) lists what is new. Downloads for Android and iOS are on the
[releases page](https://github.com/JosunLP/AURA/releases), and [how to install them](.github/installation.md) is described
with each release.

More detailed documents are in German: [what is implemented and what is still missing](docs/status.md),
[architecture](docs/architecture.md), [testing on a device](docs/geraetetest.md) and [how releases are made](docs/release.md).

## Features

- **Playback:** gapless, crossfade, matched loudness, smart shuffle, A-B repeat, chapters, bookmarks, lyrics that follow
  along, sleep timer
- **Audiobooks and podcasts:** remember where you were and keep their own speed
- **Sound:** equalizer with 10 or 31 bands or parametric, with own settings for each pair of headphones or speaker
- **Library:** albums in one piece even with incomplete tags, search that forgives typos, smart playlists, tag editor,
  listening statistics
- **Your own servers:** add folders on Nextcloud, ownCloud or a NAS (WebDAV, SMB 2) to the library and stream them, and synchronise playlists and
  positions through them
- **Privacy:** app lock, encrypted vault, private mode
- **Around the app:** Android Auto and home screen widgets; themes, eight player views, and support for screen readers and
  large text
- **Free for everyone:** whoever wants to can support AURA from the settings; it unlocks nothing
- **Languages:** English, German and Swedish

## Structure

| Path | Contents |
|---|---|
| `packages/aura_core` | Plain Dart without Flutter: library, scanning, search, playlists, shuffle, queue, equalizer, SQLite |
| `lib/playback` | Playback control, the connection to libmpv, lock screen and audio focus |
| `lib/library` | Where media comes from: MediaStore (Android), app folder (iOS, desktop) |
| `lib/network` | Nextcloud, ownCloud, WebDAV, SMB 2 and synchronisation through your own servers |
| `lib/security` | App lock and vault |
| `lib/ui` | User interface; its texts are in `lib/l10n/*.arb` (English as the default, German, Swedish) |
| `android/app/src/main/kotlin` | Access to the MediaStore |

## Development

Flutter 3.50 or newer is required.

```sh
flutter pub get
flutter run                        # Android or iOS device
flutter analyze
flutter test                       # user interface, playback control and engine
flutter test integration_test      # sound, with the libraries of a connected device
(cd packages/aura_core && dart test)
```

The engine tests run against the real libmpv and need `libmpv` and `ffmpeg`; those for Windows shares need Samba
(`apt install libmpv-dev ffmpeg samba`). To do without them: `flutter test -x native`.

On Linux, the app can be tried without a phone (this also needs `apt install libgtk-3-dev`):

```sh
AURA_MUSIC_DIR=~/Music flutter run -d linux
```

After changes to `packages/aura_core/lib/src/database.dart`:

```sh
cd packages/aura_core && dart run build_runner build
```

Whoever changes the schema must increase `schemaVersion` and write a migration.

Every CI run provides an APK for testing on an Android device.

## License

MIT, see [LICENSE](LICENSE). libmpv with FFmpeg is included under the LGPL. The license texts are in the app under
“About AURA”, and the source code of these libraries comes with every release.
