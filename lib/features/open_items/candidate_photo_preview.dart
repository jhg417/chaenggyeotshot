import 'package:flutter/material.dart';

import '../photos/photo_evidence_box.dart';
import '../photos/photo_models.dart';
import '../photos/photo_zoom_viewer.dart';

const candidateCharcoal = Color(0xff202426);
const candidateMarker = Color(0xffffbd66);

class CandidatePhotoPreview extends StatelessWidget {
  const CandidatePhotoPreview({
    super.key,
    required this.photo,
    required this.number,
    required this.photoCount,
    required this.image,
    required this.validation,
    required this.onOpen,
    required this.onSelect,
    this.box,
    this.name,
  });

  final StagePhoto photo;
  final int number, photoCount;
  final ImageProvider image;
  final Future<void> validation;
  final VoidCallback? onOpen;
  final ValueChanged<int> onSelect;
  final PhotoEvidenceBox? box;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final height = (size.width * 0.56).clamp(
      100.0,
      size.height.clamp(320.0, 760.0) * 0.32,
    );
    final failure = Center(
      child: Text(
        '사진 $number 읽기 실패 · 눌러서 다시 확인',
        style: const TextStyle(color: Colors.white),
      ),
    );
    return Material(
      color: candidateCharcoal,
      child: Column(
        children: [
          Semantics(
            button: true,
            label: '분석 당시 출발 사진 $number 확대',
            child: InkWell(
              onTap: onOpen,
              child: SizedBox(
                width: double.infinity,
                height: height,
                child: FutureBuilder<void>(
                  key: ValueKey(photo.id),
                  future: validation,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) return failure;
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(
                        child: Icon(
                          Icons.photo_outlined,
                          color: Colors.white70,
                        ),
                      );
                    }
                    return Image(
                      image: image,
                      fit: BoxFit.contain,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => failure,
                      frameBuilder: box == null
                          ? null
                          : (_, child, frame, synchronous) {
                              if (frame == null && !synchronous) return child;
                              return PhotoEvidenceOverlay(
                                imageSize: Size(
                                  photo.info.width.toDouble(),
                                  photo.info.height.toDouble(),
                                ),
                                box: box!,
                                color: candidateMarker,
                                labelColor: candidateCharcoal,
                                label: name,
                                child: child,
                              );
                            },
                    );
                  },
                ),
              ),
            ),
          ),
          if (photoCount > 1)
            Padding(
              padding: const EdgeInsets.all(6),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  for (var i = 1; i <= photoCount; i++)
                    ChoiceChip(
                      label: Text('사진 $i'),
                      selected: number == i,
                      onSelected: onOpen == null ? null : (_) => onSelect(i),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
