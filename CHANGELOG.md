# Changelog

Every release has a section here, which becomes its text on GitHub. Versions follow [semver](https://semver.org).

## 1.5.0

- **Support AURA**, if you like: the settings now lead to a page for that. It is voluntary and unlocks nothing. Every feature
  stays free for everyone, and AURA never asks for money anywhere else.
- AURA is being prepared for Google Play. There, Google handles these payments; the versions on GitHub open a page in the
  browser instead and contain nothing of Google's library for payments.

## 1.4.1

- **Nextcloud:** AURA asks for all songs at once instead of looking into every folder, of which there may be thousands.
  That takes seconds where it took many minutes. External storages directly inside the folder are still looked
  into one by one.
- On other servers, songs of a new folder appear while AURA is still looking for more, and it tells how many there are so far
- A connection that breaks for a moment, or a single folder that does not answer, no longer makes all of it start over
- **Fixed:** looking for songs could seem to go on forever after it had failed
- If there is no space left on this device for reading tags, AURA says so, and reads those of the remaining songs later

## 1.4.0

Your cloud becomes part of your library.

- **Folders on a server join the library:** open one under *Your servers* and turn on *Add to the library*. Its songs then
  appear in library, search, playlists, mixes and statistics, with favourites, ratings and positions, and are streamed
  when they play. A small cloud marks them.
- **Sparing with data:** AURA reads a small part of each file for its tags, and later only what has changed. It looks for
  changes twice a day at most, and whenever you refresh the library.
- **Without a connection**, everything stays in its place, and reading goes on later where it was
- Covers from servers are kept on the device
- **Fixed:** synchronisation with Nextcloud stopped for good once its file had grown, with the message that the server's
  answer was not understood. Nextcloud compresses such a file and then gives it a version it does not accept itself.
- **Fixed:** on servers without encryption or with digest sign-in, an empty file could be stored, which stopped
  synchronisation as well
- **Fixed:** synchronisation cleared favourites, bookmarks and playlist entries on all devices if their files only appeared
  on a device after it had been synchronised

## 1.3.0

Your music straight from Nextcloud and ownCloud.

- **Setting up** only takes the address the browser shows, such as `cloud.example.org`
- **Nextcloud:** sign in with the browser, also with two-factor authentication. AURA gets a password of its own, which can be
  revoked there. ownCloud takes an app password.
- **ownCloud Infinite Scale** can be used at all; until now it refused every sign-in
- **Title, artist and cover** of what plays from a server, read from a small part of the file
- **Whole folders** play with everything inside, beginning as soon as the first song is found
- **Broken connections:** playback goes on where it was if the network is back within 45 seconds, instead of skipping to
  the next song

## 1.2.0

Quicker to what you want to hear.

- **Start page:** new albums appear once instead of song by song, mixes show their covers, one tap shuffles everything, and
  what you heard last can be continued right there
- **Long lists:** drag the scroll bar to get anywhere, with the letter or year shown as you go
- **Albums, artists, genres and folders:** a long press plays, shuffles or queues them without opening them; albums show
  the numbers of their songs, and lists mark what is playing
- **Swiping:** on the cover or the small player to other songs, up to open the player and down to close it. In books
  swiping skips nothing, so that you never lose your place.
- **Audiobooks and podcasts** keep their speed, also after a restart, and no longer pass it on to music
- **Sleep timer:** can wait for the end of the chapter; one set to a time shows what is left of it and can be extended by ten
  minutes if you are still awake
- **Your listening:** the artists, albums and songs you play most. Counted by AURA only.
- **Queue** with covers and the time that is left; genres to browse on the search page
- Random mixes keep their order for a day instead of being reshuffled whenever something is played

## 1.1.0

Albums as you know them, and a library that is easier to handle.

- **Albums** are recognised across several discs, samplers, inconsistent tags and numbered folders without any tags.
  Albums that only share a title stay apart. Your files are not changed.
- **Browsing:** albums as covers or as a list, songs and albums in the order you like, albums on the page of their artist,
  and the way from a song to its album and artist
- **Several songs at once:** select them, or take whole albums, to queue them or add them to a playlist
- **Playlists and queue:** rearrange playlists, take back what you removed, save the queue as a playlist or clear it
- **Search** finds albums, artists, audiobooks and playlists as well
- **Audiobooks** you have begun are on the start page and go on where you left them, instead of at the first chapter

## 1.0.0

The first version.

- **Playback:** the usual formats for music and videos, gapless, crossfade, queue, smart shuffle, speed without a change of
  pitch, sleep timer, ReplayGain, chapters, cue sheets, bookmarks, A-B repeat and lyrics that follow along
- **Sound:** equalizer with 10 or 31 bands or parametric, balance, mono, own settings for each output, and an honest
  account of what happens to the sound
- **Library:** albums, artists, genres, folders, audiobooks and podcasts, forgiving search, smart playlists, mixes,
  duplicates, and a tag editor that also changes covers
- **Videos:** several sound and subtitle tracks, gestures, sound in the background, picture in picture (Android)
- **Design:** simple, standard and expert mode, five themes, eight player views, layouts for tablets; made for screen
  readers and large text
- **System:** Android Auto, widgets for Android and iOS 17, shortcuts, "Open with", folders from outside the app on iOS
- **Privacy:** no ads, account or tracking; private mode, app lock, encrypted vault
- **Your own servers:** play and download by WebDAV and SMB 2, and synchronise playlists, history and positions
- In English, German and Swedish
