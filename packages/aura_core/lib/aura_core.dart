/// Platform-independent logic of AURA.
library;

export 'src/albums.dart' show discOf;
export 'src/cover_color.dart';
export 'src/cue_sheet.dart';
export 'src/duplicates.dart';
export 'src/equalizer.dart';
export 'src/grouping.dart';
export 'src/library_repository.dart';
export 'src/listening.dart';
export 'src/listening_summary.dart';
export 'src/lyrics.dart' show LyricLine, Lyrics, decodeText, parseLyrics;
export 'src/media.dart';
export 'src/play_queue.dart';
export 'src/scan_planner.dart';
export 'src/search_index.dart';
export 'src/settings.dart';
export 'src/shuffle.dart';
export 'src/smart_playlist.dart';
export 'src/sound_analysis.dart';
export 'src/sync_data.dart';
export 'src/tag_editor.dart'
    show
        Cover,
        CoverChange,
        TagKey,
        UneditableFileException,
        canEditTags,
        copyWithTags,
        readEmbeddedCueSheet,
        readEmbeddedLyrics,
        readRiffTags;
export 'src/text_folding.dart' show fold;
