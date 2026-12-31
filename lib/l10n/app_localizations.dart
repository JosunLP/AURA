import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_sv.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale) : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates = <LocalizationsDelegate<dynamic>>[
    delegate,
    ...GlobalMaterialLocalizations.delegates,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[Locale('en'), Locale('de'), Locale('sv')];

  /// No description provided for @greetingMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning'**
  String get greetingMorning;

  /// No description provided for @greetingDay.
  ///
  /// In en, this message translates to:
  /// **'Hello'**
  String get greetingDay;

  /// No description provided for @greetingEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get greetingEvening;

  /// No description provided for @home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// No description provided for @library.
  ///
  /// In en, this message translates to:
  /// **'Library'**
  String get library;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @playlistsAndMixes.
  ///
  /// In en, this message translates to:
  /// **'Mixes'**
  String get playlistsAndMixes;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @welcomeTitle.
  ///
  /// In en, this message translates to:
  /// **'Welcome to AURA'**
  String get welcomeTitle;

  /// No description provided for @welcomeText.
  ///
  /// In en, this message translates to:
  /// **'Your music.\nYour media.\nYour privacy.'**
  String get welcomeText;

  /// No description provided for @promiseNoAds.
  ///
  /// In en, this message translates to:
  /// **'No ads'**
  String get promiseNoAds;

  /// No description provided for @promiseNoAccount.
  ///
  /// In en, this message translates to:
  /// **'No account needed'**
  String get promiseNoAccount;

  /// No description provided for @promiseOffline.
  ///
  /// In en, this message translates to:
  /// **'Works offline'**
  String get promiseOffline;

  /// No description provided for @chooseMedia.
  ///
  /// In en, this message translates to:
  /// **'Allow access to music'**
  String get chooseMedia;

  /// No description provided for @importFiles.
  ///
  /// In en, this message translates to:
  /// **'Import files'**
  String get importFiles;

  /// No description provided for @accessDenied.
  ///
  /// In en, this message translates to:
  /// **'AURA cannot see your music yet. You can also allow access in the system settings.'**
  String get accessDenied;

  /// No description provided for @emptyLibrary.
  ///
  /// In en, this message translates to:
  /// **'No music found'**
  String get emptyLibrary;

  /// No description provided for @emptyLibraryHint.
  ///
  /// In en, this message translates to:
  /// **'Copy music to this device, then scan again.'**
  String get emptyLibraryHint;

  /// No description provided for @emptyImportHint.
  ///
  /// In en, this message translates to:
  /// **'Import files here, or copy them into the AURA folder in the Files app.'**
  String get emptyImportHint;

  /// No description provided for @scanAgain.
  ///
  /// In en, this message translates to:
  /// **'Scan again'**
  String get scanAgain;

  /// No description provided for @scanning.
  ///
  /// In en, this message translates to:
  /// **'Looking for music…'**
  String get scanning;

  /// No description provided for @scanFailed.
  ///
  /// In en, this message translates to:
  /// **'The library could not be updated.'**
  String get scanFailed;

  /// No description provided for @continueListening.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get continueListening;

  /// No description provided for @recentlyAdded.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get recentlyAdded;

  /// No description provided for @recentlyPlayed.
  ///
  /// In en, this message translates to:
  /// **'Recently played'**
  String get recentlyPlayed;

  /// No description provided for @songs.
  ///
  /// In en, this message translates to:
  /// **'Songs'**
  String get songs;

  /// No description provided for @albums.
  ///
  /// In en, this message translates to:
  /// **'Albums'**
  String get albums;

  /// No description provided for @artists.
  ///
  /// In en, this message translates to:
  /// **'Artists'**
  String get artists;

  /// No description provided for @genres.
  ///
  /// In en, this message translates to:
  /// **'Genres'**
  String get genres;

  /// No description provided for @folders.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get folders;

  /// No description provided for @audiobooks.
  ///
  /// In en, this message translates to:
  /// **'Audiobooks & podcasts'**
  String get audiobooks;

  /// No description provided for @unknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get unknown;

  /// No description provided for @unknownArtist.
  ///
  /// In en, this message translates to:
  /// **'Unknown artist'**
  String get unknownArtist;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Songs, artists, albums, folders'**
  String get searchHint;

  /// No description provided for @noResults.
  ///
  /// In en, this message translates to:
  /// **'Nothing found'**
  String get noResults;

  /// No description provided for @play.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get play;

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @next.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// No description provided for @previous.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get previous;

  /// No description provided for @shuffle.
  ///
  /// In en, this message translates to:
  /// **'Shuffle'**
  String get shuffle;

  /// No description provided for @shuffleOff.
  ///
  /// In en, this message translates to:
  /// **'Shuffle off'**
  String get shuffleOff;

  /// No description provided for @shuffleRandom.
  ///
  /// In en, this message translates to:
  /// **'Shuffle: random'**
  String get shuffleRandom;

  /// No description provided for @shuffleSmart.
  ///
  /// In en, this message translates to:
  /// **'Shuffle: smart'**
  String get shuffleSmart;

  /// No description provided for @repeatOff.
  ///
  /// In en, this message translates to:
  /// **'Repeat off'**
  String get repeatOff;

  /// No description provided for @repeatAll.
  ///
  /// In en, this message translates to:
  /// **'Repeat all'**
  String get repeatAll;

  /// No description provided for @repeatOne.
  ///
  /// In en, this message translates to:
  /// **'Repeat one'**
  String get repeatOne;

  /// No description provided for @back15.
  ///
  /// In en, this message translates to:
  /// **'Back 15 seconds'**
  String get back15;

  /// No description provided for @forward30.
  ///
  /// In en, this message translates to:
  /// **'Forward 30 seconds'**
  String get forward30;

  /// No description provided for @nowPlaying.
  ///
  /// In en, this message translates to:
  /// **'Now playing'**
  String get nowPlaying;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @position.
  ///
  /// In en, this message translates to:
  /// **'Position'**
  String get position;

  /// No description provided for @queue.
  ///
  /// In en, this message translates to:
  /// **'Queue'**
  String get queue;

  /// No description provided for @removeFromQueue.
  ///
  /// In en, this message translates to:
  /// **'Remove from queue'**
  String get removeFromQueue;

  /// No description provided for @speed.
  ///
  /// In en, this message translates to:
  /// **'Speed'**
  String get speed;

  /// No description provided for @sleepTimer.
  ///
  /// In en, this message translates to:
  /// **'Sleep timer'**
  String get sleepTimer;

  /// No description provided for @sleepOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get sleepOff;

  /// No description provided for @sleepEndOfTrack.
  ///
  /// In en, this message translates to:
  /// **'End of track'**
  String get sleepEndOfTrack;

  /// No description provided for @equalizer.
  ///
  /// In en, this message translates to:
  /// **'Equalizer'**
  String get equalizer;

  /// No description provided for @audioInfo.
  ///
  /// In en, this message translates to:
  /// **'Audio information'**
  String get audioInfo;

  /// No description provided for @playNext.
  ///
  /// In en, this message translates to:
  /// **'Play next'**
  String get playNext;

  /// No description provided for @addToQueue.
  ///
  /// In en, this message translates to:
  /// **'Add to queue'**
  String get addToQueue;

  /// No description provided for @addToPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Add to playlist'**
  String get addToPlaylist;

  /// No description provided for @favorite.
  ///
  /// In en, this message translates to:
  /// **'Favourite'**
  String get favorite;

  /// No description provided for @addFavorite.
  ///
  /// In en, this message translates to:
  /// **'Add to favourites'**
  String get addFavorite;

  /// No description provided for @removeFavorite.
  ///
  /// In en, this message translates to:
  /// **'Remove from favourites'**
  String get removeFavorite;

  /// No description provided for @rating.
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get rating;

  /// No description provided for @exclude.
  ///
  /// In en, this message translates to:
  /// **'Leave out of shuffle and mixes'**
  String get exclude;

  /// No description provided for @more.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get more;

  /// No description provided for @newPlaylist.
  ///
  /// In en, this message translates to:
  /// **'New playlist'**
  String get newPlaylist;

  /// No description provided for @newSmartPlaylist.
  ///
  /// In en, this message translates to:
  /// **'New smart playlist'**
  String get newSmartPlaylist;

  /// No description provided for @playlistName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get playlistName;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @playlists.
  ///
  /// In en, this message translates to:
  /// **'Playlists'**
  String get playlists;

  /// No description provided for @mixes.
  ///
  /// In en, this message translates to:
  /// **'Mixes'**
  String get mixes;

  /// No description provided for @smartPlaylists.
  ///
  /// In en, this message translates to:
  /// **'Smart playlists'**
  String get smartPlaylists;

  /// No description provided for @emptyList.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get emptyList;

  /// No description provided for @removeFromPlaylist.
  ///
  /// In en, this message translates to:
  /// **'Remove from playlist'**
  String get removeFromPlaylist;

  /// No description provided for @mixNewMusic.
  ///
  /// In en, this message translates to:
  /// **'New music'**
  String get mixNewMusic;

  /// No description provided for @mixFavorites.
  ///
  /// In en, this message translates to:
  /// **'Favourites'**
  String get mixFavorites;

  /// No description provided for @mixMostPlayed.
  ///
  /// In en, this message translates to:
  /// **'Most played'**
  String get mixMostPlayed;

  /// No description provided for @mixForgotten.
  ///
  /// In en, this message translates to:
  /// **'Forgotten treasures'**
  String get mixForgotten;

  /// No description provided for @mixUndiscovered.
  ///
  /// In en, this message translates to:
  /// **'Undiscovered'**
  String get mixUndiscovered;

  /// No description provided for @mixTopRated.
  ///
  /// In en, this message translates to:
  /// **'Four stars and up'**
  String get mixTopRated;

  /// No description provided for @mixLossless.
  ///
  /// In en, this message translates to:
  /// **'Lossless'**
  String get mixLossless;

  /// No description provided for @mixShortTrip.
  ///
  /// In en, this message translates to:
  /// **'Short trip (20 min)'**
  String get mixShortTrip;

  /// No description provided for @matchAll.
  ///
  /// In en, this message translates to:
  /// **'All rules apply'**
  String get matchAll;

  /// No description provided for @matchAny.
  ///
  /// In en, this message translates to:
  /// **'Any rule applies'**
  String get matchAny;

  /// No description provided for @addRule.
  ///
  /// In en, this message translates to:
  /// **'Add rule'**
  String get addRule;

  /// No description provided for @removeRule.
  ///
  /// In en, this message translates to:
  /// **'Remove rule'**
  String get removeRule;

  /// No description provided for @fieldTitle.
  ///
  /// In en, this message translates to:
  /// **'Title contains'**
  String get fieldTitle;

  /// No description provided for @fieldArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist contains'**
  String get fieldArtist;

  /// No description provided for @fieldAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album contains'**
  String get fieldAlbum;

  /// No description provided for @fieldGenre.
  ///
  /// In en, this message translates to:
  /// **'Genre contains'**
  String get fieldGenre;

  /// No description provided for @fieldFolder.
  ///
  /// In en, this message translates to:
  /// **'Folder contains'**
  String get fieldFolder;

  /// No description provided for @fieldYearFrom.
  ///
  /// In en, this message translates to:
  /// **'Year from'**
  String get fieldYearFrom;

  /// No description provided for @fieldYearTo.
  ///
  /// In en, this message translates to:
  /// **'Year up to'**
  String get fieldYearTo;

  /// No description provided for @fieldRatingFrom.
  ///
  /// In en, this message translates to:
  /// **'Stars at least'**
  String get fieldRatingFrom;

  /// No description provided for @fieldAddedWithin.
  ///
  /// In en, this message translates to:
  /// **'Added in the last … days'**
  String get fieldAddedWithin;

  /// No description provided for @fieldNotPlayedFor.
  ///
  /// In en, this message translates to:
  /// **'Last played more than … days ago'**
  String get fieldNotPlayedFor;

  /// No description provided for @fieldFavorite.
  ///
  /// In en, this message translates to:
  /// **'Is a favourite'**
  String get fieldFavorite;

  /// No description provided for @fieldLossless.
  ///
  /// In en, this message translates to:
  /// **'Is lossless'**
  String get fieldLossless;

  /// No description provided for @value.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get value;

  /// No description provided for @sortBy.
  ///
  /// In en, this message translates to:
  /// **'Sort by'**
  String get sortBy;

  /// No description provided for @sortTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get sortTitle;

  /// No description provided for @sortRecentlyAdded.
  ///
  /// In en, this message translates to:
  /// **'Recently added'**
  String get sortRecentlyAdded;

  /// No description provided for @sortMostPlayed.
  ///
  /// In en, this message translates to:
  /// **'Most played'**
  String get sortMostPlayed;

  /// No description provided for @sortLeastRecentlyPlayed.
  ///
  /// In en, this message translates to:
  /// **'Longest not played'**
  String get sortLeastRecentlyPlayed;

  /// No description provided for @sortRating.
  ///
  /// In en, this message translates to:
  /// **'Rating'**
  String get sortRating;

  /// No description provided for @sortRandom.
  ///
  /// In en, this message translates to:
  /// **'Random'**
  String get sortRandom;

  /// No description provided for @limitItems.
  ///
  /// In en, this message translates to:
  /// **'Maximum number of songs'**
  String get limitItems;

  /// No description provided for @ownSound.
  ///
  /// In en, this message translates to:
  /// **'Own sound for “{device}”'**
  String ownSound(String device);

  /// No description provided for @ownSoundHint.
  ///
  /// In en, this message translates to:
  /// **'Equalizer, balance and mono then only apply to this device'**
  String get ownSoundHint;

  /// No description provided for @ownSoundDeleted.
  ///
  /// In en, this message translates to:
  /// **'Its sound settings are deleted, and the general ones apply again.'**
  String get ownSoundDeleted;

  /// No description provided for @outputSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get outputSpeaker;

  /// No description provided for @outputWired.
  ///
  /// In en, this message translates to:
  /// **'Wired headphones'**
  String get outputWired;

  /// No description provided for @eqEnabled.
  ///
  /// In en, this message translates to:
  /// **'Use equalizer'**
  String get eqEnabled;

  /// No description provided for @preset.
  ///
  /// In en, this message translates to:
  /// **'Preset'**
  String get preset;

  /// No description provided for @custom.
  ///
  /// In en, this message translates to:
  /// **'Custom'**
  String get custom;

  /// No description provided for @preamp.
  ///
  /// In en, this message translates to:
  /// **'Preamp'**
  String get preamp;

  /// No description provided for @presetFlat.
  ///
  /// In en, this message translates to:
  /// **'Neutral'**
  String get presetFlat;

  /// No description provided for @presetBassBoost.
  ///
  /// In en, this message translates to:
  /// **'Bass boost'**
  String get presetBassBoost;

  /// No description provided for @presetClassical.
  ///
  /// In en, this message translates to:
  /// **'Classical'**
  String get presetClassical;

  /// No description provided for @presetAcoustic.
  ///
  /// In en, this message translates to:
  /// **'Acoustic'**
  String get presetAcoustic;

  /// No description provided for @presetVocal.
  ///
  /// In en, this message translates to:
  /// **'Vocal'**
  String get presetVocal;

  /// No description provided for @presetSpeech.
  ///
  /// In en, this message translates to:
  /// **'Speech'**
  String get presetSpeech;

  /// No description provided for @presetNight.
  ///
  /// In en, this message translates to:
  /// **'Night'**
  String get presetNight;

  /// No description provided for @bass.
  ///
  /// In en, this message translates to:
  /// **'Bass'**
  String get bass;

  /// No description provided for @treble.
  ///
  /// In en, this message translates to:
  /// **'Treble'**
  String get treble;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get theme;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeAmoled.
  ///
  /// In en, this message translates to:
  /// **'Black (AMOLED)'**
  String get themeAmoled;

  /// No description provided for @uiMode.
  ///
  /// In en, this message translates to:
  /// **'Interface'**
  String get uiMode;

  /// No description provided for @modeSimple.
  ///
  /// In en, this message translates to:
  /// **'Simple'**
  String get modeSimple;

  /// No description provided for @modeStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get modeStandard;

  /// No description provided for @modeExpert.
  ///
  /// In en, this message translates to:
  /// **'Expert'**
  String get modeExpert;

  /// No description provided for @playback.
  ///
  /// In en, this message translates to:
  /// **'Playback'**
  String get playback;

  /// No description provided for @replayGain.
  ///
  /// In en, this message translates to:
  /// **'Even out loudness (ReplayGain)'**
  String get replayGain;

  /// No description provided for @replayGainOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get replayGainOff;

  /// No description provided for @replayGainTrack.
  ///
  /// In en, this message translates to:
  /// **'Per track'**
  String get replayGainTrack;

  /// No description provided for @replayGainAlbum.
  ///
  /// In en, this message translates to:
  /// **'Per album'**
  String get replayGainAlbum;

  /// No description provided for @rewindAfterPause.
  ///
  /// In en, this message translates to:
  /// **'Rewind audiobooks after a pause'**
  String get rewindAfterPause;

  /// No description provided for @rewindAfterPauseHint.
  ///
  /// In en, this message translates to:
  /// **'3 to 20 seconds, depending on how long you paused'**
  String get rewindAfterPauseHint;

  /// No description provided for @smartShuffle.
  ///
  /// In en, this message translates to:
  /// **'Smart shuffle'**
  String get smartShuffle;

  /// No description provided for @weightRecent.
  ///
  /// In en, this message translates to:
  /// **'Avoid recently played'**
  String get weightRecent;

  /// No description provided for @weightFrequent.
  ///
  /// In en, this message translates to:
  /// **'Avoid frequently played'**
  String get weightFrequent;

  /// No description provided for @weightSkipped.
  ///
  /// In en, this message translates to:
  /// **'Avoid skipped'**
  String get weightSkipped;

  /// No description provided for @weightFavorites.
  ///
  /// In en, this message translates to:
  /// **'Prefer favourites'**
  String get weightFavorites;

  /// No description provided for @privacy.
  ///
  /// In en, this message translates to:
  /// **'Privacy'**
  String get privacy;

  /// No description provided for @privacyText.
  ///
  /// In en, this message translates to:
  /// **'Everything AURA knows stays on this device, unless you synchronise it through a server of your own. The app contains no ads, no trackers and no account.'**
  String get privacyText;

  /// No description provided for @privateMode.
  ///
  /// In en, this message translates to:
  /// **'Private mode'**
  String get privateMode;

  /// No description provided for @privateModeHint.
  ///
  /// In en, this message translates to:
  /// **'Listening is not recorded, and the lock screen does not show what is playing'**
  String get privateModeHint;

  /// No description provided for @storedData.
  ///
  /// In en, this message translates to:
  /// **'Stored on this device'**
  String get storedData;

  /// No description provided for @clearHistory.
  ///
  /// In en, this message translates to:
  /// **'Delete listening history'**
  String get clearHistory;

  /// No description provided for @clearHistoryText.
  ///
  /// In en, this message translates to:
  /// **'Play counts, positions and the queue are deleted. Favourites, ratings, bookmarks and playlists stay.'**
  String get clearHistoryText;

  /// No description provided for @backup.
  ///
  /// In en, this message translates to:
  /// **'Backup'**
  String get backup;

  /// No description provided for @exportBackup.
  ///
  /// In en, this message translates to:
  /// **'Export data'**
  String get exportBackup;

  /// No description provided for @exportBackupHint.
  ///
  /// In en, this message translates to:
  /// **'Playlists, bookmarks, favourites, history and settings as a file'**
  String get exportBackupHint;

  /// No description provided for @importBackup.
  ///
  /// In en, this message translates to:
  /// **'Import data'**
  String get importBackup;

  /// No description provided for @importBackupHint.
  ///
  /// In en, this message translates to:
  /// **'Adds to what is there; replaces only the settings'**
  String get importBackupHint;

  /// No description provided for @backupInvalid.
  ///
  /// In en, this message translates to:
  /// **'This file is not a readable AURA backup. Nothing was changed.'**
  String get backupInvalid;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @about.
  ///
  /// In en, this message translates to:
  /// **'About AURA'**
  String get about;

  /// No description provided for @source.
  ///
  /// In en, this message translates to:
  /// **'Source file'**
  String get source;

  /// No description provided for @processing.
  ///
  /// In en, this message translates to:
  /// **'Processing'**
  String get processing;

  /// No description provided for @output.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get output;

  /// No description provided for @on.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get on;

  /// No description provided for @off.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get off;

  /// No description provided for @resampling.
  ///
  /// In en, this message translates to:
  /// **'Resampling'**
  String get resampling;

  /// No description provided for @bitPerfect.
  ///
  /// In en, this message translates to:
  /// **'Bit-perfect output'**
  String get bitPerfect;

  /// No description provided for @bitPerfectUnconfirmed.
  ///
  /// In en, this message translates to:
  /// **'Not confirmed'**
  String get bitPerfectUnconfirmed;

  /// No description provided for @bitPerfectNo.
  ///
  /// In en, this message translates to:
  /// **'No, the signal is processed'**
  String get bitPerfectNo;

  /// No description provided for @playbackFailed.
  ///
  /// In en, this message translates to:
  /// **'A file could not be played.'**
  String get playbackFailed;

  /// No description provided for @songCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song} other{{count} songs}}'**
  String songCount(int count);

  /// No description provided for @remaining.
  ///
  /// In en, this message translates to:
  /// **'{time} left'**
  String remaining(String time);

  /// No description provided for @minutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute} other{{count} minutes}}'**
  String minutes(int count);

  /// No description provided for @deleteQuestion.
  ///
  /// In en, this message translates to:
  /// **'Delete “{name}”?'**
  String deleteQuestion(String name);

  /// No description provided for @addedTo.
  ///
  /// In en, this message translates to:
  /// **'Added to “{name}”'**
  String addedTo(String name);

  /// No description provided for @importedWithMissing.
  ///
  /// In en, this message translates to:
  /// **'Imported. {count} files from the backup are not in this library.'**
  String importedWithMissing(int count);

  /// No description provided for @historySummary.
  ///
  /// In en, this message translates to:
  /// **'{items} files, {played} of them with listening history'**
  String historySummary(int items, int played);

  /// No description provided for @stars.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 star} other{{count} stars}}'**
  String stars(int count);

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @mono.
  ///
  /// In en, this message translates to:
  /// **'Mono'**
  String get mono;

  /// No description provided for @monoHint.
  ///
  /// In en, this message translates to:
  /// **'Plays both channels on both sides, for listening with one ear'**
  String get monoHint;

  /// No description provided for @balance.
  ///
  /// In en, this message translates to:
  /// **'Balance'**
  String get balance;

  /// No description provided for @balanceCentre.
  ///
  /// In en, this message translates to:
  /// **'Centre'**
  String get balanceCentre;

  /// No description provided for @balanceLeft.
  ///
  /// In en, this message translates to:
  /// **'L {percent} %'**
  String balanceLeft(int percent);

  /// No description provided for @balanceRight.
  ///
  /// In en, this message translates to:
  /// **'R {percent} %'**
  String balanceRight(int percent);

  /// No description provided for @marks.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks and chapters'**
  String get marks;

  /// No description provided for @bookmarks.
  ///
  /// In en, this message translates to:
  /// **'Bookmarks'**
  String get bookmarks;

  /// No description provided for @addBookmark.
  ///
  /// In en, this message translates to:
  /// **'Bookmark this position'**
  String get addBookmark;

  /// No description provided for @chapters.
  ///
  /// In en, this message translates to:
  /// **'Chapters'**
  String get chapters;

  /// No description provided for @chapterNumber.
  ///
  /// In en, this message translates to:
  /// **'Chapter {number}'**
  String chapterNumber(int number);

  /// No description provided for @loop.
  ///
  /// In en, this message translates to:
  /// **'Repeat a passage (A–B)'**
  String get loop;

  /// No description provided for @loopSetStart.
  ///
  /// In en, this message translates to:
  /// **'Tap where the passage begins'**
  String get loopSetStart;

  /// No description provided for @loopSetEnd.
  ///
  /// In en, this message translates to:
  /// **'Starts at {start}. Tap where it ends'**
  String loopSetEnd(String start);

  /// No description provided for @loopActive.
  ///
  /// In en, this message translates to:
  /// **'Repeating {start} to {end}. Tap to stop'**
  String loopActive(String start, String end);

  /// No description provided for @eqBands.
  ///
  /// In en, this message translates to:
  /// **'{count} bands'**
  String eqBands(int count);

  /// No description provided for @eqParametric.
  ///
  /// In en, this message translates to:
  /// **'Parametric'**
  String get eqParametric;

  /// No description provided for @eqAddBand.
  ///
  /// In en, this message translates to:
  /// **'Add band'**
  String get eqAddBand;

  /// No description provided for @eqBand.
  ///
  /// In en, this message translates to:
  /// **'Band {number}'**
  String eqBand(int number);

  /// No description provided for @eqRemoveBand.
  ///
  /// In en, this message translates to:
  /// **'Remove band {number}'**
  String eqRemoveBand(int number);

  /// No description provided for @eqFrequency.
  ///
  /// In en, this message translates to:
  /// **'Frequency'**
  String get eqFrequency;

  /// No description provided for @eqGain.
  ///
  /// In en, this message translates to:
  /// **'Gain'**
  String get eqGain;

  /// No description provided for @eqQ.
  ///
  /// In en, this message translates to:
  /// **'Q factor'**
  String get eqQ;

  /// No description provided for @eqTypePeaking.
  ///
  /// In en, this message translates to:
  /// **'Bell'**
  String get eqTypePeaking;

  /// No description provided for @eqTypeLowShelf.
  ///
  /// In en, this message translates to:
  /// **'Low shelf'**
  String get eqTypeLowShelf;

  /// No description provided for @eqTypeHighShelf.
  ///
  /// In en, this message translates to:
  /// **'High shelf'**
  String get eqTypeHighShelf;

  /// No description provided for @eqTypeLowPass.
  ///
  /// In en, this message translates to:
  /// **'Low-pass'**
  String get eqTypeLowPass;

  /// No description provided for @eqTypeHighPass.
  ///
  /// In en, this message translates to:
  /// **'High-pass'**
  String get eqTypeHighPass;

  /// No description provided for @tagEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit details'**
  String get tagEdit;

  /// No description provided for @tagEditAlbum.
  ///
  /// In en, this message translates to:
  /// **'Edit album'**
  String get tagEditAlbum;

  /// No description provided for @tagHint.
  ///
  /// In en, this message translates to:
  /// **'Changes are written into the music file itself. Only fields you change are touched.'**
  String get tagHint;

  /// No description provided for @tagHintMany.
  ///
  /// In en, this message translates to:
  /// **'Changes are written into {count} music files. Only fields you change are touched.'**
  String tagHintMany(int count);

  /// No description provided for @tagSkipped.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file is left out because its format cannot be edited.} other{{count} files are left out because their format cannot be edited.}}'**
  String tagSkipped(int count);

  /// No description provided for @tagDifferent.
  ///
  /// In en, this message translates to:
  /// **'Differs between the files'**
  String get tagDifferent;

  /// No description provided for @tagConfirm.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Change 1 file?} other{Change {count} files?}}'**
  String tagConfirm(int count);

  /// No description provided for @tagRemoved.
  ///
  /// In en, this message translates to:
  /// **'(removed)'**
  String get tagRemoved;

  /// No description provided for @tagWrite.
  ///
  /// In en, this message translates to:
  /// **'Write to file'**
  String get tagWrite;

  /// No description provided for @tagDenied.
  ///
  /// In en, this message translates to:
  /// **'Nothing was changed because access was not allowed.'**
  String get tagDenied;

  /// No description provided for @tagFailed.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file could not be edited safely and stays as it was.} other{{count} files could not be edited safely and stay as they were.}}'**
  String tagFailed(int count);

  /// No description provided for @tagTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get tagTitle;

  /// No description provided for @tagArtist.
  ///
  /// In en, this message translates to:
  /// **'Artist'**
  String get tagArtist;

  /// No description provided for @tagAlbum.
  ///
  /// In en, this message translates to:
  /// **'Album'**
  String get tagAlbum;

  /// No description provided for @tagAlbumArtist.
  ///
  /// In en, this message translates to:
  /// **'Album artist'**
  String get tagAlbumArtist;

  /// No description provided for @tagGenre.
  ///
  /// In en, this message translates to:
  /// **'Genre'**
  String get tagGenre;

  /// No description provided for @tagYear.
  ///
  /// In en, this message translates to:
  /// **'Year'**
  String get tagYear;

  /// No description provided for @tagTrack.
  ///
  /// In en, this message translates to:
  /// **'Track number'**
  String get tagTrack;

  /// No description provided for @tagDisc.
  ///
  /// In en, this message translates to:
  /// **'Disc number'**
  String get tagDisc;

  /// No description provided for @lyrics.
  ///
  /// In en, this message translates to:
  /// **'Lyrics'**
  String get lyrics;

  /// No description provided for @lyricsNone.
  ///
  /// In en, this message translates to:
  /// **'This file contains no lyrics.'**
  String get lyricsNone;

  /// No description provided for @crossfade.
  ///
  /// In en, this message translates to:
  /// **'Crossfade'**
  String get crossfade;

  /// No description provided for @crossfadeOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get crossfadeOff;

  /// No description provided for @crossfadeHint.
  ///
  /// In en, this message translates to:
  /// **'Not between consecutive album tracks, audiobooks or podcasts'**
  String get crossfadeHint;

  /// No description provided for @seconds.
  ///
  /// In en, this message translates to:
  /// **'{count} seconds'**
  String seconds(int count);

  /// No description provided for @accent.
  ///
  /// In en, this message translates to:
  /// **'Accent colour'**
  String get accent;

  /// No description provided for @accentViolet.
  ///
  /// In en, this message translates to:
  /// **'Violet'**
  String get accentViolet;

  /// No description provided for @accentBlue.
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get accentBlue;

  /// No description provided for @accentGreen.
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get accentGreen;

  /// No description provided for @accentOrange.
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get accentOrange;

  /// No description provided for @accentPink.
  ///
  /// In en, this message translates to:
  /// **'Pink'**
  String get accentPink;

  /// No description provided for @accentCustom.
  ///
  /// In en, this message translates to:
  /// **'Your own colour'**
  String get accentCustom;

  /// No description provided for @playerLayout.
  ///
  /// In en, this message translates to:
  /// **'Player layout'**
  String get playerLayout;

  /// No description provided for @layoutClassic.
  ///
  /// In en, this message translates to:
  /// **'Classic'**
  String get layoutClassic;

  /// No description provided for @layoutArtwork.
  ///
  /// In en, this message translates to:
  /// **'Large cover'**
  String get layoutArtwork;

  /// No description provided for @layoutMinimal.
  ///
  /// In en, this message translates to:
  /// **'Minimal'**
  String get layoutMinimal;

  /// No description provided for @layoutDriving.
  ///
  /// In en, this message translates to:
  /// **'On the go: large buttons'**
  String get layoutDriving;

  /// No description provided for @coverColors.
  ///
  /// In en, this message translates to:
  /// **'Colours from the cover'**
  String get coverColors;

  /// No description provided for @coverColorsHint.
  ///
  /// In en, this message translates to:
  /// **'The player takes on the colour of the cover'**
  String get coverColorsHint;

  /// No description provided for @highContrast.
  ///
  /// In en, this message translates to:
  /// **'High contrast'**
  String get highContrast;

  /// No description provided for @duplicates.
  ///
  /// In en, this message translates to:
  /// **'Duplicates'**
  String get duplicates;

  /// No description provided for @duplicatesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Files with the same title, artist and length'**
  String get duplicatesSubtitle;

  /// No description provided for @duplicatesHint.
  ///
  /// In en, this message translates to:
  /// **'These files probably hold the same recording. The best quality comes first. AURA deletes nothing by itself; every copy has its own delete button.'**
  String get duplicatesHint;

  /// No description provided for @duplicatesNone.
  ///
  /// In en, this message translates to:
  /// **'No duplicates found'**
  String get duplicatesNone;

  /// No description provided for @cover.
  ///
  /// In en, this message translates to:
  /// **'Cover'**
  String get cover;

  /// No description provided for @coverNew.
  ///
  /// In en, this message translates to:
  /// **'(new image)'**
  String get coverNew;

  /// No description provided for @coverChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose cover'**
  String get coverChoose;

  /// No description provided for @coverRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove cover'**
  String get coverRemove;

  /// No description provided for @coverUndo.
  ///
  /// In en, this message translates to:
  /// **'Keep previous cover'**
  String get coverUndo;

  /// No description provided for @coverUnusable.
  ///
  /// In en, this message translates to:
  /// **'Only intact JPEG and PNG images up to 5 MB can be used.'**
  String get coverUnusable;

  /// No description provided for @layoutCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact, with queue'**
  String get layoutCompact;

  /// No description provided for @layoutWaveform.
  ///
  /// In en, this message translates to:
  /// **'Waveform'**
  String get layoutWaveform;

  /// No description provided for @layoutAudiophile.
  ///
  /// In en, this message translates to:
  /// **'Audiophile: signal and spectrum'**
  String get layoutAudiophile;

  /// No description provided for @layoutRetro.
  ///
  /// In en, this message translates to:
  /// **'Retro: cassette'**
  String get layoutRetro;

  /// No description provided for @visualizer.
  ///
  /// In en, this message translates to:
  /// **'Visualizer'**
  String get visualizer;

  /// No description provided for @visualizerHint.
  ///
  /// In en, this message translates to:
  /// **'Moving bars in the layouts “Audiophile” and “Retro”'**
  String get visualizerHint;

  /// No description provided for @analyze.
  ///
  /// In en, this message translates to:
  /// **'Analyse sound'**
  String get analyze;

  /// No description provided for @analyzeHint.
  ///
  /// In en, this message translates to:
  /// **'Finds tempo and similar songs. Everything stays on this device; keep the app open meanwhile.'**
  String get analyzeHint;

  /// No description provided for @analyzeProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} · tap to stop'**
  String analyzeProgress(int done, int total);

  /// No description provided for @similarSongs.
  ///
  /// In en, this message translates to:
  /// **'Similar songs'**
  String get similarSongs;

  /// No description provided for @similarNone.
  ///
  /// In en, this message translates to:
  /// **'Analyse the sound of your library in the settings first.'**
  String get similarNone;

  /// No description provided for @tempo.
  ///
  /// In en, this message translates to:
  /// **'Tempo'**
  String get tempo;

  /// No description provided for @bpm.
  ///
  /// In en, this message translates to:
  /// **'{count} BPM'**
  String bpm(int count);

  /// No description provided for @upNext.
  ///
  /// In en, this message translates to:
  /// **'Up next'**
  String get upNext;

  /// No description provided for @security.
  ///
  /// In en, this message translates to:
  /// **'Security'**
  String get security;

  /// No description provided for @appLock.
  ///
  /// In en, this message translates to:
  /// **'App lock'**
  String get appLock;

  /// No description provided for @appLockHint.
  ///
  /// In en, this message translates to:
  /// **'Opens AURA only with your face, fingerprint or device code, and hides it in the app switcher. Your files themselves stay readable for other apps.'**
  String get appLockHint;

  /// No description provided for @appLockUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Set up a screen lock on this device first.'**
  String get appLockUnavailable;

  /// No description provided for @appLockAfter.
  ///
  /// In en, this message translates to:
  /// **'Lock after leaving the app'**
  String get appLockAfter;

  /// No description provided for @immediately.
  ///
  /// In en, this message translates to:
  /// **'Immediately'**
  String get immediately;

  /// No description provided for @locked.
  ///
  /// In en, this message translates to:
  /// **'AURA is locked'**
  String get locked;

  /// No description provided for @unlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get unlock;

  /// No description provided for @unlockReason.
  ///
  /// In en, this message translates to:
  /// **'Unlock to continue'**
  String get unlockReason;

  /// No description provided for @vault.
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get vault;

  /// No description provided for @vaultHint.
  ///
  /// In en, this message translates to:
  /// **'Encrypted copies of files, only readable in AURA on this device'**
  String get vaultHint;

  /// No description provided for @vaultExplanation.
  ///
  /// In en, this message translates to:
  /// **'Files in the vault can only be opened here. If AURA is uninstalled or the device is reset, they are gone for good: export what you want to keep.'**
  String get vaultExplanation;

  /// No description provided for @vaultEmpty.
  ///
  /// In en, this message translates to:
  /// **'The vault is empty. Add files with the plus button or from the menu of a song.'**
  String get vaultEmpty;

  /// No description provided for @vaultBroken.
  ///
  /// In en, this message translates to:
  /// **'The key to the vault is missing or cannot be read. Its files have not been touched.'**
  String get vaultBroken;

  /// No description provided for @vaultAdd.
  ///
  /// In en, this message translates to:
  /// **'Add files'**
  String get vaultAdd;

  /// No description provided for @vaultCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy to vault'**
  String get vaultCopy;

  /// No description provided for @vaultCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied to the vault. The original file is still in its place.'**
  String get vaultCopied;

  /// No description provided for @vaultFailed.
  ///
  /// In en, this message translates to:
  /// **'That did not work. Nothing has been changed.'**
  String get vaultFailed;

  /// No description provided for @export.
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get export;

  /// No description provided for @deleteFile.
  ///
  /// In en, this message translates to:
  /// **'Delete from device'**
  String get deleteFile;

  /// No description provided for @deleteFileText.
  ///
  /// In en, this message translates to:
  /// **'“{name}” will be deleted from this device for good.'**
  String deleteFileText(String name);

  /// No description provided for @deleteFailed.
  ///
  /// In en, this message translates to:
  /// **'The file was not deleted.'**
  String get deleteFailed;

  /// No description provided for @vaultLocked.
  ///
  /// In en, this message translates to:
  /// **'The vault is locked'**
  String get vaultLocked;

  /// No description provided for @videos.
  ///
  /// In en, this message translates to:
  /// **'Videos'**
  String get videos;

  /// No description provided for @videoAccess.
  ///
  /// In en, this message translates to:
  /// **'Show videos'**
  String get videoAccess;

  /// No description provided for @videoAccessHint.
  ///
  /// In en, this message translates to:
  /// **'To find videos on this device, AURA needs access to them. It is asked for separately and is not needed for music.'**
  String get videoAccessHint;

  /// No description provided for @videosNone.
  ///
  /// In en, this message translates to:
  /// **'No videos found'**
  String get videosNone;

  /// No description provided for @videoGestures.
  ///
  /// In en, this message translates to:
  /// **'Gestures in videos'**
  String get videoGestures;

  /// No description provided for @videoGesturesHint.
  ///
  /// In en, this message translates to:
  /// **'Double tap: 10 seconds back or forward · swipe sideways: seek · swipe up or down: brightness on the left, volume on the right · two fingers: zoom · hold: double speed'**
  String get videoGesturesHint;

  /// No description provided for @videoLock.
  ///
  /// In en, this message translates to:
  /// **'Lock screen'**
  String get videoLock;

  /// No description provided for @videoUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock screen'**
  String get videoUnlock;

  /// No description provided for @videoFloat.
  ///
  /// In en, this message translates to:
  /// **'Picture in picture'**
  String get videoFloat;

  /// No description provided for @videoRotate.
  ///
  /// In en, this message translates to:
  /// **'Rotate'**
  String get videoRotate;

  /// No description provided for @videoFill.
  ///
  /// In en, this message translates to:
  /// **'Fill screen'**
  String get videoFill;

  /// No description provided for @videoFit.
  ///
  /// In en, this message translates to:
  /// **'Show whole picture'**
  String get videoFit;

  /// No description provided for @videoStretch.
  ///
  /// In en, this message translates to:
  /// **'Stretch'**
  String get videoStretch;

  /// No description provided for @videoControls.
  ///
  /// In en, this message translates to:
  /// **'Show or hide controls'**
  String get videoControls;

  /// No description provided for @tracks.
  ///
  /// In en, this message translates to:
  /// **'Audio and subtitles'**
  String get tracks;

  /// No description provided for @audioTracks.
  ///
  /// In en, this message translates to:
  /// **'Audio track'**
  String get audioTracks;

  /// No description provided for @subtitles.
  ///
  /// In en, this message translates to:
  /// **'Subtitles'**
  String get subtitles;

  /// No description provided for @subtitlesFile.
  ///
  /// In en, this message translates to:
  /// **'From a file'**
  String get subtitlesFile;

  /// No description provided for @none.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get none;

  /// No description provided for @track.
  ///
  /// In en, this message translates to:
  /// **'Track {number}'**
  String track(String number);

  /// No description provided for @audioDelay.
  ///
  /// In en, this message translates to:
  /// **'Audio delay'**
  String get audioDelay;

  /// No description provided for @subtitleDelay.
  ///
  /// In en, this message translates to:
  /// **'Subtitle delay'**
  String get subtitleDelay;

  /// No description provided for @secondsPrecise.
  ///
  /// In en, this message translates to:
  /// **'{seconds} s'**
  String secondsPrecise(String seconds);

  /// No description provided for @earlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get earlier;

  /// No description provided for @later.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get later;

  /// No description provided for @brightness.
  ///
  /// In en, this message translates to:
  /// **'Brightness'**
  String get brightness;

  /// No description provided for @volume.
  ///
  /// In en, this message translates to:
  /// **'Volume'**
  String get volume;

  /// No description provided for @network.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get network;

  /// No description provided for @servers.
  ///
  /// In en, this message translates to:
  /// **'Own servers'**
  String get servers;

  /// No description provided for @serversHint.
  ///
  /// In en, this message translates to:
  /// **'Play, download and synchronise from a NAS or your own cloud'**
  String get serversHint;

  /// No description provided for @serversExplanation.
  ///
  /// In en, this message translates to:
  /// **'AURA only connects to the servers you add here. Without one, the app never goes online.'**
  String get serversExplanation;

  /// No description provided for @serverAdd.
  ///
  /// In en, this message translates to:
  /// **'Add server'**
  String get serverAdd;

  /// No description provided for @serverCloud.
  ///
  /// In en, this message translates to:
  /// **'Nextcloud or ownCloud'**
  String get serverCloud;

  /// No description provided for @serverOther.
  ///
  /// In en, this message translates to:
  /// **'NAS or other server'**
  String get serverOther;

  /// No description provided for @serverOtherHint.
  ///
  /// In en, this message translates to:
  /// **'By WebDAV or as a Windows share'**
  String get serverOtherHint;

  /// No description provided for @cloudAddressHint.
  ///
  /// In en, this message translates to:
  /// **'As in the browser, such as cloud.example.org'**
  String get cloudAddressHint;

  /// No description provided for @cloudSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in with the browser'**
  String get cloudSignIn;

  /// No description provided for @cloudSignInHint.
  ///
  /// In en, this message translates to:
  /// **'For Nextcloud, also with two-factor authentication. AURA gets a password of its own, which you can revoke there at any time.'**
  String get cloudSignInHint;

  /// No description provided for @cloudPasswordText.
  ///
  /// In en, this message translates to:
  /// **'Or sign in with an app password, as ownCloud needs it. You create one in the security settings of your cloud.'**
  String get cloudPasswordText;

  /// No description provided for @cloudWaiting.
  ///
  /// In en, this message translates to:
  /// **'Confirm the sign-in in the browser and then come back here.'**
  String get cloudWaiting;

  /// No description provided for @cloudBrowserAgain.
  ///
  /// In en, this message translates to:
  /// **'Open the browser again'**
  String get cloudBrowserAgain;

  /// No description provided for @cloudNoBrowser.
  ///
  /// In en, this message translates to:
  /// **'This cloud does not offer signing in with the browser. Enter your user name and an app password instead.'**
  String get cloudNoBrowser;

  /// No description provided for @cloudNotFound.
  ///
  /// In en, this message translates to:
  /// **'There is no Nextcloud or ownCloud at this address.'**
  String get cloudNotFound;

  /// No description provided for @playFolder.
  ///
  /// In en, this message translates to:
  /// **'Play all, including the folders inside'**
  String get playFolder;

  /// No description provided for @streamFromServer.
  ///
  /// In en, this message translates to:
  /// **'Play from your own cloud'**
  String get streamFromServer;

  /// No description provided for @libraryInclude.
  ///
  /// In en, this message translates to:
  /// **'Add to the library'**
  String get libraryInclude;

  /// No description provided for @libraryIncludeHint.
  ///
  /// In en, this message translates to:
  /// **'Songs appear in library, search and playlists, and are streamed from the server'**
  String get libraryIncludeHint;

  /// No description provided for @libraryPartOf.
  ///
  /// In en, this message translates to:
  /// **'Already included through “{folder}”'**
  String libraryPartOf(String folder);

  /// No description provided for @libraryLooking.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Looking for songs …} one{Looking for songs … 1 found} other{Looking for songs … {count} found}}'**
  String libraryLooking(int count);

  /// No description provided for @libraryReading.
  ///
  /// In en, this message translates to:
  /// **'Reading song {number} of {total}'**
  String libraryReading(int number, int total);

  /// No description provided for @libraryFolders.
  ///
  /// In en, this message translates to:
  /// **'Folders in the library'**
  String get libraryFolders;

  /// No description provided for @libraryChecked.
  ///
  /// In en, this message translates to:
  /// **'Last checked on {date}'**
  String libraryChecked(DateTime date);

  /// No description provided for @onServer.
  ///
  /// In en, this message translates to:
  /// **'On a server'**
  String get onServer;

  /// No description provided for @serverEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit server'**
  String get serverEdit;

  /// No description provided for @serverAddress.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get serverAddress;

  /// No description provided for @serverAddressHint.
  ///
  /// In en, this message translates to:
  /// **'WebDAV: https://nas.example.org/dav — Windows share: \\\\nas\\Music'**
  String get serverAddressHint;

  /// No description provided for @serverAddressInvalid.
  ///
  /// In en, this message translates to:
  /// **'This is not a complete address'**
  String get serverAddressInvalid;

  /// No description provided for @serverUser.
  ///
  /// In en, this message translates to:
  /// **'User name'**
  String get serverUser;

  /// No description provided for @serverUserHint.
  ///
  /// In en, this message translates to:
  /// **'Empty if none is needed'**
  String get serverUserHint;

  /// No description provided for @serverPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get serverPassword;

  /// No description provided for @serverPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'Kept encrypted on this device. Many clouds offer app passwords for this.'**
  String get serverPasswordHint;

  /// No description provided for @serverPasswordKept.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to keep the current one'**
  String get serverPasswordKept;

  /// No description provided for @serverName.
  ///
  /// In en, this message translates to:
  /// **'Name in AURA'**
  String get serverName;

  /// No description provided for @serverConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get serverConnect;

  /// No description provided for @connectAnyway.
  ///
  /// In en, this message translates to:
  /// **'Connect anyway'**
  String get connectAnyway;

  /// No description provided for @serverOpen.
  ///
  /// In en, this message translates to:
  /// **'Unencrypted connection'**
  String get serverOpen;

  /// No description provided for @serverOpenText.
  ///
  /// In en, this message translates to:
  /// **'With http, everyone in the same network can read along, including your password. Use https if the server supports it.'**
  String get serverOpenText;

  /// No description provided for @serverUntrusted.
  ///
  /// In en, this message translates to:
  /// **'The certificate of the server is not known'**
  String get serverUntrusted;

  /// No description provided for @serverUntrustedText.
  ///
  /// In en, this message translates to:
  /// **'This is normal for a server at home, but could also be somebody else pretending to be it. Compare this SHA-256 fingerprint with the one the server shows:\n\n{fingerprint}'**
  String serverUntrustedText(String fingerprint);

  /// No description provided for @serverUnreachable.
  ///
  /// In en, this message translates to:
  /// **'The server cannot be reached.'**
  String get serverUnreachable;

  /// No description provided for @serverRefused.
  ///
  /// In en, this message translates to:
  /// **'The server does not accept user name and password, or does not allow this.'**
  String get serverRefused;

  /// No description provided for @serverNotFound.
  ///
  /// In en, this message translates to:
  /// **'This folder does not exist on the server.'**
  String get serverNotFound;

  /// No description provided for @serverBusy.
  ///
  /// In en, this message translates to:
  /// **'The server is busy or has the file locked. Try again later.'**
  String get serverBusy;

  /// No description provided for @serverStorage.
  ///
  /// In en, this message translates to:
  /// **'AURA cannot store anything on this device. There may be no space left.'**
  String get serverStorage;

  /// No description provided for @serverUnexpected.
  ///
  /// In en, this message translates to:
  /// **'The server answered in a way AURA does not understand.'**
  String get serverUnexpected;

  /// No description provided for @serverDeleteText.
  ///
  /// In en, this message translates to:
  /// **'AURA forgets the address and the password. Nothing changes on the server.'**
  String get serverDeleteText;

  /// No description provided for @serverFolderEmpty.
  ///
  /// In en, this message translates to:
  /// **'No music or videos here'**
  String get serverFolderEmpty;

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download to this device'**
  String get download;

  /// No description provided for @downloadAll.
  ///
  /// In en, this message translates to:
  /// **'Download all'**
  String get downloadAll;

  /// No description provided for @downloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading {number} of {total}'**
  String downloading(int number, int total);

  /// No description provided for @downloaded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{One file is now on this device} other{{count} files are now on this device}}'**
  String downloaded(int count);

  /// No description provided for @downloadFailed.
  ///
  /// In en, this message translates to:
  /// **'The file could not be saved on this device'**
  String get downloadFailed;

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @sync.
  ///
  /// In en, this message translates to:
  /// **'Synchronise devices'**
  String get sync;

  /// No description provided for @syncWith.
  ///
  /// In en, this message translates to:
  /// **'Synchronise through'**
  String get syncWith;

  /// No description provided for @syncOn.
  ///
  /// In en, this message translates to:
  /// **'Synchronise through {server}'**
  String syncOn(String server);

  /// No description provided for @syncHint.
  ///
  /// In en, this message translates to:
  /// **'Favourites, ratings, playlists, bookmarks, history, positions and settings are kept in one file on your server, AURA/sync.json. Music files are not copied.'**
  String get syncHint;

  /// No description provided for @syncNow.
  ///
  /// In en, this message translates to:
  /// **'Synchronise now'**
  String get syncNow;

  /// No description provided for @syncRunning.
  ///
  /// In en, this message translates to:
  /// **'Synchronising …'**
  String get syncRunning;

  /// No description provided for @syncFailed.
  ///
  /// In en, this message translates to:
  /// **'Synchronising failed.'**
  String get syncFailed;

  /// No description provided for @syncLast.
  ///
  /// In en, this message translates to:
  /// **'Last on {date}'**
  String syncLast(DateTime date);

  /// No description provided for @folderAdd.
  ///
  /// In en, this message translates to:
  /// **'Add folder'**
  String get folderAdd;

  /// No description provided for @folderAddHint.
  ///
  /// In en, this message translates to:
  /// **'Plays music from other places, such as a USB stick, without copying it'**
  String get folderAddHint;

  /// No description provided for @folderRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove from the library'**
  String get folderRemove;

  /// No description provided for @folderUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Not reachable at the moment'**
  String get folderUnavailable;

  /// No description provided for @privacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get privacyPolicy;

  /// No description provided for @sortDuration.
  ///
  /// In en, this message translates to:
  /// **'Length'**
  String get sortDuration;

  /// No description provided for @showAsGrid.
  ///
  /// In en, this message translates to:
  /// **'Show as covers'**
  String get showAsGrid;

  /// No description provided for @showAsList.
  ///
  /// In en, this message translates to:
  /// **'Show as list'**
  String get showAsList;

  /// No description provided for @select.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get select;

  /// No description provided for @selectAll.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get selectAll;

  /// No description provided for @selectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String selectedCount(int count);

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @removed.
  ///
  /// In en, this message translates to:
  /// **'Removed'**
  String get removed;

  /// No description provided for @queued.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 song queued} other{{count} songs queued}}'**
  String queued(int count);

  /// No description provided for @queueSave.
  ///
  /// In en, this message translates to:
  /// **'Save as playlist'**
  String get queueSave;

  /// No description provided for @queueClear.
  ///
  /// In en, this message translates to:
  /// **'Clear what comes next'**
  String get queueClear;

  /// No description provided for @goToAlbum.
  ///
  /// In en, this message translates to:
  /// **'Go to album'**
  String get goToAlbum;

  /// No description provided for @goToArtist.
  ///
  /// In en, this message translates to:
  /// **'Go to artist'**
  String get goToArtist;

  /// No description provided for @keepListening.
  ///
  /// In en, this message translates to:
  /// **'Keep listening'**
  String get keepListening;

  /// No description provided for @heard.
  ///
  /// In en, this message translates to:
  /// **'{percent} % heard'**
  String heard(int percent);

  /// No description provided for @disc.
  ///
  /// In en, this message translates to:
  /// **'Disc {number}'**
  String disc(int number);

  /// No description provided for @shuffleAll.
  ///
  /// In en, this message translates to:
  /// **'Shuffle everything'**
  String get shuffleAll;

  /// No description provided for @sleepEndOfChapter.
  ///
  /// In en, this message translates to:
  /// **'End of the chapter'**
  String get sleepEndOfChapter;

  /// No description provided for @sleepExtend.
  ///
  /// In en, this message translates to:
  /// **'{count} minutes longer'**
  String sleepExtend(int count);

  /// No description provided for @statistics.
  ///
  /// In en, this message translates to:
  /// **'Your listening'**
  String get statistics;

  /// No description provided for @statisticsPlays.
  ///
  /// In en, this message translates to:
  /// **'Times played'**
  String get statisticsPlays;

  /// No description provided for @statisticsTime.
  ///
  /// In en, this message translates to:
  /// **'Time, roughly'**
  String get statisticsTime;

  /// No description provided for @statisticsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Listen to something first. Then this page shows what you play most.'**
  String get statisticsEmpty;

  /// No description provided for @statisticsHint.
  ///
  /// In en, this message translates to:
  /// **'Counted by AURA only, and never sent to anyone but servers of your own.'**
  String get statisticsHint;

  /// No description provided for @playedTimes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Played once} other{Played {count} times}}'**
  String playedTimes(int count);

  /// No description provided for @hoursMinutes.
  ///
  /// In en, this message translates to:
  /// **'{hours} h {minutes} min'**
  String hoursMinutes(int hours, int minutes);

  /// No description provided for @support.
  ///
  /// In en, this message translates to:
  /// **'Support AURA'**
  String get support;

  /// No description provided for @supportHint.
  ///
  /// In en, this message translates to:
  /// **'Voluntary, and it unlocks nothing'**
  String get supportHint;

  /// No description provided for @supportText.
  ///
  /// In en, this message translates to:
  /// **'AURA is free, with every feature and for everyone, and it stays that way. If you like the app and want to help it along, you can give something here, once or as often as you like. You get nothing for it but thanks: no extra features and no other advantage.'**
  String get supportText;

  /// No description provided for @supportPlayPayment.
  ///
  /// In en, this message translates to:
  /// **'Google Play handles the payment and keeps a part of it. AURA learns neither your name nor how you pay, and does not record that you gave something.'**
  String get supportPlayPayment;

  /// No description provided for @supportThanks.
  ///
  /// In en, this message translates to:
  /// **'Thank you! That helps AURA along.'**
  String get supportThanks;

  /// No description provided for @supportPending.
  ///
  /// In en, this message translates to:
  /// **'Thank you! Google Play is still waiting for your payment.'**
  String get supportPending;

  /// No description provided for @supportFailed.
  ///
  /// In en, this message translates to:
  /// **'That did not work. Please try again later.'**
  String get supportFailed;

  /// No description provided for @supportUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Google Play is not available right now.'**
  String get supportUnavailable;

  /// No description provided for @supportWeb.
  ///
  /// In en, this message translates to:
  /// **'Open {site} in the browser'**
  String supportWeb(String site);

  /// No description provided for @supportWebPayment.
  ///
  /// In en, this message translates to:
  /// **'You pay on {site}, whose operator processes your data under its own policy. AURA does not learn whether you gave something.'**
  String supportWebPayment(String site);
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>['de', 'en', 'sv'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'sv':
      return AppLocalizationsSv();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
