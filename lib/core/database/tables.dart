import 'package:clean_gallery/domain/enums.dart';
import 'package:clean_gallery/domain/memory.dart';
import 'package:clean_gallery/domain/ritual.dart';
import 'package:drift/drift.dart';

/// Media items indexed from the device, keyed by their MediaStore id.
///
/// The media index: every list of the app reads it, and `MediaIndex` keeps it
/// in sync with MediaStore. Analysis columns are nullable because they are
/// filled incrementally by the analysis engine. `analysisVersion` records
/// which algorithm produced them.
@DataClassName('AssetRow')
@TableIndex(name: 'assets_taken_at', columns: {#takenAt})
@TableIndex(name: 'assets_bucket_id', columns: {#bucketId})
class Assets extends Table {
  /// MediaStore id of the item.
  IntColumn get id => integer()();

  /// Folder (album) name as reported by MediaStore.
  TextColumn get folder => text()();

  /// Folder id (MediaStore `BUCKET_ID`); `null` until the item is indexed.
  TextColumn get bucketId => text().nullable()();

  /// Path relative to the storage root, e.g. `DCIM/Camera/`.
  TextColumn get relativePath => text()();

  /// File name with extension.
  TextColumn get fileName => text()();

  /// MIME type, e.g. `image/jpeg`.
  TextColumn get mimeType => text()();

  /// Whether this item is a photo or a video.
  TextColumn get kind => textEnum<MediaKind>()();

  /// File size in bytes.
  IntColumn get sizeBytes => integer()();

  /// Width in pixels.
  IntColumn get width => integer()();

  /// Height in pixels.
  IntColumn get height => integer()();

  /// Duration in milliseconds, videos only.
  IntColumn get durationMs => integer().nullable()();

  /// Last modification date of the file.
  DateTimeColumn get modifiedAt => dateTime()();

  /// Capture date as reported by MediaStore: `DATE_TAKEN`, or `DATE_ADDED`
  /// when unset. Timelines are sorted and grouped by it.
  DateTimeColumn get takenAt => dateTime()();

  /// MediaStore `GENERATION_MODIFIED` when the row was last indexed. It
  /// changes whenever the item changes; `null` forces a refresh.
  IntColumn get mediaRevision => integer().nullable()();

  /// Capture date resolved by the analysis engine (EXIF, file name).
  DateTimeColumn get captureAt => dateTime().nullable()();

  /// Where [captureAt] was read from.
  TextColumn get captureSource => textEnum<DateSource>().nullable()();

  /// SHA-256 of the file content, used for exact duplicates.
  TextColumn get contentHash => text().nullable()();

  /// 64-bit difference hash (dHash), stored as a signed integer. A Dart
  /// `int` holds 64 bits on Android, so no `BigInt` is needed.
  IntColumn get dHash => integer().nullable()();

  /// 64-bit perceptual hash (pHash), stored as a signed integer.
  IntColumn get pHash => integer().nullable()();

  /// Sharpness score (variance of the Laplacian). Higher is sharper.
  RealColumn get blurScore => real().nullable()();

  /// Mean brightness of the photo, 0 (black) to 255 (white), from schema
  /// version 3.
  RealColumn get brightness => real().nullable()();

  /// Contrast of the photo (standard deviation of its pixels, 0–128), from
  /// schema version 4: tells hazy photos from blurry ones.
  RealColumn get contrast => real().nullable()();

  /// Burst identifier, shared by all photos of one burst sequence.
  TextColumn get burstId => text().nullable()();

  /// Whether the item is a screenshot.
  BoolColumn get isScreenshot => boolean().withDefault(const Constant(false))();

  /// Whether the item is marked as a favorite in MediaStore.
  BoolColumn get isFavorite => boolean().withDefault(const Constant(false))();

  /// Latitude from EXIF GPS data (or the video's location), in degrees.
  RealColumn get latitude => real().nullable()();

  /// Longitude from EXIF GPS data (or the video's location), in degrees.
  RealColumn get longitude => real().nullable()();

  /// Whether the location was read from the file, from schema version 5:
  /// [latitude] and [longitude] are `null` both before and when the file
  /// has none.
  BoolColumn get locationRead => boolean().withDefault(const Constant(false))();

  /// Camera model from EXIF data.
  TextColumn get cameraModel => text().nullable()();

  /// Version of the analysis algorithms that produced the analysis columns.
  IntColumn get analysisVersion => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// A group of assets considered duplicates of each other.
@DataClassName('DuplicateGroupRow')
class DuplicateGroups extends Table {
  /// Auto-incremented identifier.
  IntColumn get id => integer().autoIncrement()();

  /// Category of the group.
  TextColumn get kind => textEnum<DuplicateKind>()();

  /// When the group was computed.
  DateTimeColumn get computedAt => dateTime()();
}

/// Membership of an asset in a duplicate group.
@DataClassName('DuplicateMemberRow')
class DuplicateMembers extends Table {
  /// Group this membership belongs to.
  IntColumn get groupId =>
      integer().references(DuplicateGroups, #id, onDelete: KeyAction.cascade)();

  /// Asset that is a member of the group.
  IntColumn get assetId =>
      integer().references(Assets, #id, onDelete: KeyAction.cascade)();

  /// Whether this asset is the one suggested to keep (the "Best" badge).
  BoolColumn get isSuggestedKeep =>
      boolean().withDefault(const Constant(false))();

  /// Confidence score of the match, from 0 to 1.
  RealColumn get score => real().withDefault(const Constant(1))();

  @override
  Set<Column<Object>> get primaryKey => {groupId, assetId};
}

/// Groups the user built by hand (schema version 8).
///
/// Kept apart from [DuplicateGroups], which each analysis rebuilds: a manual
/// group survives any analysis. Shown as the `manual` kind of
/// `DuplicateKind`, with the id negated so it never meets an automatic id.
@DataClassName('ManualGroupRow')
class ManualGroups extends Table {
  /// Auto-incremented identifier.
  IntColumn get id => integer().autoIncrement()();

  /// When the group was created.
  DateTimeColumn get createdAt => dateTime()();
}

/// Items of the manual groups. An item can be in several groups.
///
/// [assetId] is not a foreign key to `assets`, as in the user albums: with
/// limited access, or while the index is rebuilt, items leave the index
/// without leaving the device, and the group must keep them. Rows whose
/// item is not indexed are simply not shown; items deleted for good are
/// removed by `ManualGroupRepository.forget`.
@DataClassName('ManualGroupItemRow')
@TableIndex(name: 'manual_group_items_asset', columns: {#assetId})
class ManualGroupItems extends Table {
  /// Group the item belongs to.
  IntColumn get groupId =>
      integer().references(ManualGroups, #id, onDelete: KeyAction.cascade)();

  /// MediaStore id of the item.
  IntColumn get assetId => integer()();

  /// Order in the group from 0; the first item carries the "Best" badge.
  IntColumn get position => integer()();

  @override
  Set<Column<Object>> get primaryKey => {groupId, assetId};
}

/// Pairs of assets the user marked as "not duplicates".
///
/// Always stored with `assetA < assetB` so each pair appears once.
@DataClassName('IgnoredPairRow')
class IgnoredPairs extends Table {
  /// Smaller asset id of the pair.
  @ReferenceName('ignoredAsFirst')
  IntColumn get assetA =>
      integer().references(Assets, #id, onDelete: KeyAction.cascade)();

  /// Larger asset id of the pair.
  @ReferenceName('ignoredAsSecond')
  IntColumn get assetB =>
      integer().references(Assets, #id, onDelete: KeyAction.cascade)();

  /// Whether the pair is also kept apart in identical copies and bursts:
  /// the user ungrouped such a group. *Not duplicates* on a similar group
  /// only sets it to `false`, so copies inside that group stay grouped.
  BoolColumn get certain => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {assetA, assetB};
}

/// Assets moved to the app trash. The file stays on disk until purged.
@DataClassName('TrashRow')
class TrashEntries extends Table {
  /// Asset in the trash.
  IntColumn get assetId =>
      integer().references(Assets, #id, onDelete: KeyAction.cascade)();

  /// When the asset was moved to the trash.
  DateTimeColumn get trashedAt => dateTime()();

  /// When the asset becomes eligible for permanent deletion.
  DateTimeColumn get expiresAt => dateTime()();

  /// Folder the asset came from, used when restoring it.
  TextColumn get originalFolder => text()();

  @override
  Set<Column<Object>> get primaryKey => {assetId};
}

/// Actions taken during swipe sessions, so sessions can be resumed.
@DataClassName('SwipeHistoryRow')
class SwipeHistory extends Table {
  /// Auto-incremented identifier.
  IntColumn get id => integer().autoIncrement()();

  /// Identifier of the swipe session.
  TextColumn get session => text()();

  /// Position of the card within the session.
  IntColumn get order => integer()();

  /// Asset that was swiped.
  IntColumn get assetId =>
      integer().references(Assets, #id, onDelete: KeyAction.cascade)();

  /// Action taken on the card.
  TextColumn get action => textEnum<SwipeAction>()();
}

/// Application key/value settings.
@DataClassName('SettingRow')
class Settings extends Table {
  /// Setting name, e.g. `trash_retention_days`.
  TextColumn get key => text()();

  /// Setting value, stored as text.
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Albums created by the user (schema version 6).
///
/// An album is only a list in the database: the app never moves, copies or
/// deletes a file for it, so deleting an album or uninstalling the app
/// leaves every photo on the device (ADR 0025).
@DataClassName('UserAlbumRow')
class UserAlbums extends Table {
  /// Auto-incremented identifier.
  IntColumn get id => integer().autoIncrement()();

  /// Name chosen by the user.
  TextColumn get name => text()();

  /// Item chosen as the cover, or `null` for the newest item. Not a
  /// foreign key: a cover that left the album or the device is ignored.
  IntColumn get coverAssetId => integer().nullable()();

  /// When the album was created; albums are listed newest first.
  DateTimeColumn get createdAt => dateTime()();
}

/// Items of the user albums. An item can be in several albums.
///
/// [assetId] is not a foreign key to `assets`: with limited access, or
/// while the index is rebuilt, items leave the index without leaving the
/// device, and the album must keep them. Rows whose item is not indexed
/// are simply not shown; items deleted for good are removed from albums.
@DataClassName('UserAlbumItemRow')
@TableIndex(name: 'user_album_items_asset', columns: {#assetId})
class UserAlbumItems extends Table {
  /// Album the item belongs to.
  IntColumn get albumId =>
      integer().references(UserAlbums, #id, onDelete: KeyAction.cascade)();

  /// MediaStore id of the item.
  IntColumn get assetId => integer()();

  /// When the item was added.
  DateTimeColumn get addedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {albumId, assetId};
}

/// Slideshows saved by the user (schema version 7).
///
/// Saved on the user's tap only, to play again: no video file is written
/// (ADR 0026).
@DataClassName('SlideshowRow')
class Slideshows extends Table {
  /// Auto-incremented identifier.
  IntColumn get id => integer().autoIncrement()();

  /// Title chosen by the user.
  TextColumn get title => text()();

  /// Its options and music, as `SlideshowOptions.encode` writes them.
  TextColumn get options => text()();

  /// When it was saved; slideshows are listed newest first.
  DateTimeColumn get createdAt => dateTime()();
}

/// Items of the saved slideshows, in playing order.
///
/// [assetId] is not a foreign key, as in `user_album_items`: items that
/// leave the index are kept and skipped while playing; items deleted for
/// good are removed.
@DataClassName('SlideshowItemRow')
@TableIndex(name: 'slideshow_items_asset', columns: {#assetId})
class SlideshowItems extends Table {
  /// Slideshow the item belongs to.
  IntColumn get slideshowId =>
      integer().references(Slideshows, #id, onDelete: KeyAction.cascade)();

  /// Place of the item in the slideshow, from 0.
  IntColumn get position => integer()();

  /// MediaStore id of the item.
  IntColumn get assetId => integer()();

  @override
  Set<Column<Object>> get primaryKey => {slideshowId, position};
}

/// Automatic memories met so far (schema version 7), shown in the
/// *Memories* list until dismissed.
///
/// Only the period is stored; its photos are read again when it plays.
@DataClassName('MemoryRow')
class Memories extends Table {
  /// `Memory.key`, e.g. `thisWeek:2025-11-03`.
  TextColumn get key => text()();

  /// Day or week.
  TextColumn get kind => textEnum<MemoryKind>()();

  /// How many years before it was found.
  IntColumn get yearsAgo => integer()();

  /// First instant of the period.
  DateTimeColumn get start => dateTime()();

  /// Instant after the period.
  DateTimeColumn get end => dateTime()();

  /// Number of good photos when it was found.
  IntColumn get photoCount => integer()();

  /// When the app first found it; the list shows the newest first.
  DateTimeColumn get foundAt => dateTime()();

  /// Whether the user dismissed it (✕): neither the card nor the list
  /// shows it again.
  BoolColumn get dismissed => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Recurring slideshows scheduled by the user (schema version 7).
///
/// Only notifications are scheduled for them; the slideshow is built when
/// the app is opened (ADR 0027).
@DataClassName('RitualRow')
class Rituals extends Table {
  /// Auto-incremented identifier.
  IntColumn get id => integer().autoIncrement()();

  /// What it plays.
  TextColumn get content => textEnum<RitualContent>()();

  /// Saved slideshow or user album id, for those contents. Not a foreign
  /// key: a ritual whose target is gone is shown as such.
  IntColumn get targetId => integer().nullable()();

  /// Weekly or monthly.
  TextColumn get repeat => textEnum<Repeat>()();

  /// Day of the week (1–7) or of the month (1–28).
  IntColumn get day => integer()();

  /// Minutes past midnight.
  IntColumn get minute => integer()();

  /// Whether its notifications are scheduled.
  BoolColumn get enabled => boolean().withDefault(const Constant(true))();

  /// When it was created; rituals are listed in that order.
  DateTimeColumn get createdAt => dateTime()();
}
