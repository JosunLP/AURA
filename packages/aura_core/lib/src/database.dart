import 'package:drift/drift.dart';

import 'media.dart';

part 'database.g.dart';

/// Reconstructible index. Rows are flagged [missing] instead of deleted, so that user data (playlists,
/// favourites, progress) survives an unplugged SD card or a revoked permission.
@DataClassName('MediaItemRow')
class MediaItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get path => text().unique()();
  TextColumn get uri => text()();
  TextColumn get title => text()();
  TextColumn get artist => text().nullable()();
  TextColumn get album => text().nullable()();
  TextColumn get albumArtist => text().nullable()();
  TextColumn get genre => text().nullable()();
  TextColumn get composer => text().nullable()();
  IntColumn get year => integer().nullable()();
  IntColumn get trackNumber => integer().nullable()();
  IntColumn get discNumber => integer().nullable()();
  IntColumn get startMs => integer().nullable()();
  IntColumn get durationMs => integer()();
  IntColumn get sizeBytes => integer()();
  IntColumn get modifiedAtMs => integer()();
  IntColumn get addedAtMs => integer()();
  TextColumn get mimeType => text()();
  TextColumn get kind => textEnum<MediaKind>()();
  BoolColumn get missing => boolean().withDefault(const Constant(false))();

  @override
  String get tableName => 'media_items';
}

/// Personal data: cannot be rebuilt from the files.
@DataClassName('MediaStatsRow')
class MediaStatsTable extends Table {
  IntColumn get mediaId => integer().references(MediaItems, #id)();
  BoolColumn get favorite => boolean().withDefault(const Constant(false))();
  IntColumn get rating => integer().withDefault(const Constant(0))();
  BoolColumn get excluded => boolean().withDefault(const Constant(false))();
  IntColumn get playCount => integer().withDefault(const Constant(0))();
  IntColumn get skipCount => integer().withDefault(const Constant(0))();
  IntColumn get lastPlayedAtMs => integer().nullable()();
  IntColumn get resumePositionMs => integer().withDefault(const Constant(0))();

  @override
  String get tableName => 'media_stats';

  @override
  Set<Column> get primaryKey => {mediaId};
}

/// Positions the listener marked. Deliberate, so they are kept in private mode too.
@DataClassName('BookmarkRow')
class Bookmarks extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get mediaId => integer().references(MediaItems, #id)();
  IntColumn get positionMs => integer()();
  TextColumn get name => text().withDefault(const Constant(''))();

  @override
  List<Set<Column>> get uniqueKeys => [
    {mediaId, positionMs},
  ];
}

@DataClassName('PlaylistRow')
class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  IntColumn get createdAtMs => integer()();
}

@DataClassName('PlaylistItemRow')
class PlaylistItems extends Table {
  IntColumn get playlistId => integer().references(Playlists, #id, onDelete: KeyAction.cascade)();
  IntColumn get position => integer()();
  IntColumn get mediaId => integer().references(MediaItems, #id)();

  @override
  Set<Column> get primaryKey => {playlistId, position};
}

@DataClassName('SmartPlaylistRow')
class SmartPlaylists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  TextColumn get definition => text()();
}

@DataClassName('SettingRow')
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// What was heard in a file; can be found out again at any time.
@DataClassName('AnalysisRow')
class Analyses extends Table {
  IntColumn get mediaId => integer().references(MediaItems, #id)();

  /// The state of the file this is about.
  IntColumn get modifiedAtMs => integer()();
  RealColumn get bpm => real().nullable()();
  BlobColumn get waveform => blob()();
  BlobColumn get features => blob()();

  @override
  Set<Column> get primaryKey => {mediaId};
}

@DriftDatabase(
  tables: [MediaItems, MediaStatsTable, Bookmarks, Playlists, PlaylistItems, SmartPlaylists, Settings, Analyses],
)
class AuraDatabase extends _$AuraDatabase {
  AuraDatabase(super.e);

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, _) async {
      if (from < 2) await m.createTable(bookmarks);
      if (from < 3) await m.addColumn(mediaItems, mediaItems.startMs);
      if (from < 4) await m.createTable(analyses);
    },
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );
}
