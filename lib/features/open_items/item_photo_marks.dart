import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../analysis/analysis_models.dart';
import '../photos/photo_evidence_box.dart';
import '../photos/photo_models.dart';
import '../trips/trip_models.dart';
import 'open_models.dart';

class ItemPhotoMark {
  const ItemPhotoMark(
    this.item,
    this.name,
    this.box,
    this.reason,
    this.color, {
    this.previous = false,
  });
  final bool previous;
  final PackingItem item;
  final String name, reason;
  final PhotoEvidenceBox? box;
  final Color color;
}

class MarkedItemPhoto {
  MarkedItemPhoto(this.photo, this.number);
  final StagePhoto photo;
  final int number;
  final marks = <int, ItemPhotoMark>{};
}

List<MarkedItemPhoto> markedItemPhotos({
  required OpenOverview? overview,
  required String owner,
  required int tripId,
  required ChecklistStage stage,
  required List<PackingItem> items,
  required Map<int, String> qualifiers,
}) {
  final set = overview?.set;
  if (overview == null ||
      set == null ||
      set.ownerId != owner ||
      set.tripId != tripId ||
      set.stage != stage) {
    return [];
  }
  final albums = [
    for (final (i, photo) in set.photos.indexed) MarkedItemPhoto(photo, i + 1),
  ];
  final contextKey = set.contextKey;
  final profiles = {for (final p in overview.profiles) p.itemId: p};
  for (final item in items) {
    final current = overview.results[item.id];
    final result = current ?? overview.staleResults[item.id];
    if (result == null ||
        item.tripId != tripId ||
        result.itemId != item.id ||
        result.indistinguishable ||
        result.effective != AnalysisVerdict.seen) {
      continue;
    }
    final previous = current == null;
    if (previous) {
      final profile = profiles[item.id];
      // Only a changed photo set may reuse evidence on a surviving original.
      if (!result.stale ||
          result.photoContextKey == contextKey ||
          profile == null ||
          profile.revision != result.profileRevision ||
          profile.contextRevisionFor(stage) != result.contextRevision ||
          profile.comparisonName != result.comparisonName ||
          profile.hint != result.hint) {
        continue;
      }
    } else if (result.stale || result.photoContextKey != contextKey) {
      continue;
    }
    for (final entry in result.findings) {
      final box = entry.finding.box;
      if (entry.finding.verdict != AnalysisVerdict.seen) {
        continue;
      }
      final index = previous
          ? set.photos.indexWhere((photo) => photo.id == entry.photoId)
          : set.slots.indexOf(entry.slot);
      if (index < 0) continue;
      final album = albums[index], photo = album.photo;
      if (entry.photoId != photo.id ||
          photo.ownerId != owner ||
          photo.tripId != tripId ||
          photo.stage != stage) {
        continue;
      }
      album.marks[item.id] = ItemPhotoMark(
        item,
        [item.name, ?qualifiers[item.id]].join(' · '),
        box,
        entry.finding.reason,
        itemMarkerColor(item.id),
        previous: previous,
      );
    }
  }
  return albums.where((album) => album.marks.isNotEmpty).toList();
}

Color itemMarkerColor(int index) {
  const palette = [
    Color(0xff1955a5),
    Color(0xff096864),
    Color(0xff864276),
    Color(0xff995015),
    Color(0xff514393),
  ];
  if (index < palette.length) return palette[index];
  return HSLColor.fromAHSL(1, (index * 137.508) % 360, .64, .31).toColor();
}

/// An object crop shares the decoded source image with other rows in this photo.
Rect itemPhotoCropRect(StagePhoto photo, PhotoEvidenceBox? box, double side) {
  final info = photo.info;
  final crop = box == null
      ? math.max(info.height, info.width).toDouble()
      : math.max(
              (box.right - box.left) * info.width,
              (box.bottom - box.top) * info.height,
            ) /
            1000 *
            1.18;
  final w = info.width * side / crop, h = info.height * side / crop;
  double origin(double total, double center) => total < side
      ? (side - total) / 2
      : (side / 2 - total * center).clamp(side - total, 0.0);
  return Rect.fromLTWH(
    origin(w, box == null ? .5 : (box.left + box.right) / 2000),
    origin(h, box == null ? .5 : (box.top + box.bottom) / 2000),
    w,
    h,
  );
}

class ItemPhotoCrop extends StatelessWidget {
  const ItemPhotoCrop({
    super.key,
    required this.photo,
    required this.number,
    required this.name,
    required this.box,
    required this.color,
    required this.image,
    required this.validation,
    required this.onTap,
    this.compact = false,
  });
  final bool compact;
  final StagePhoto photo;
  final int number;
  final String name;
  final PhotoEvidenceBox? box;
  final Color color;
  final ImageProvider image;
  final Future<void> validation;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final side = compact ? 34.0 : 48.0;
    return Semantics(
      button: true,
      label: '$name, 사진 $number 보기',
      child: Tooltip(
        message: '$name 사진 $number 보기',
        excludeFromSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: side,
                height: side,
                clipBehavior: Clip.antiAlias,
                foregroundDecoration: BoxDecoration(
                  border: compact ? null : Border.all(color: color, width: 2),
                  borderRadius: BorderRadius.circular(9),
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainer,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: ItemPhotoRegion(
                  photo: photo,
                  box: box,
                  image: image,
                  side: side,
                  validation: validation,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws an evidence crop without adding a check or selection gesture.
class ItemPhotoRegion extends StatelessWidget {
  const ItemPhotoRegion({
    super.key,
    required this.photo,
    required this.box,
    required this.image,
    required this.validation,
    required this.side,
  });
  final StagePhoto photo;
  final PhotoEvidenceBox? box;
  final ImageProvider image;
  final Future<void> validation;
  final double side;
  @override
  Widget build(BuildContext context) {
    final imageRect = itemPhotoCropRect(photo, box, side);
    return SizedBox.square(
      dimension: side,
      child: ClipRect(
        child: FutureBuilder<void>(
          future: validation,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Icon(Icons.broken_image_outlined, size: 20);
            }
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: Icon(Icons.image_outlined, size: 20));
            }
            return Stack(
              children: [
                Positioned(
                  left: imageRect.left,
                  top: imageRect.top,
                  width: imageRect.width,
                  height: imageRect.height,
                  child: Image(
                    image: image,
                    fit: BoxFit.fill,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) =>
                        const Icon(Icons.broken_image_outlined),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
