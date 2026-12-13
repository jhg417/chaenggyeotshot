import 'package:flutter/material.dart';

/// One main scroll, including the header/actions when the usable height is low.
/// Owns presentation only; callers retain drafts, validation and save authority.
class ReviewPageLayout extends StatelessWidget {
  const ReviewPageLayout({
    super.key,
    required this.header,
    required this.body,
    required this.actions,
    this.scrollKey,
    this.forceScroll = false,
  });

  final Widget header;
  final Widget body;
  final Widget actions;
  final Key? scrollKey;
  final bool forceScroll;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scrollAll =
          forceScroll ||
          constraints.maxHeight < 520 ||
          (MediaQuery.textScalerOf(context).scale(16) >= 24 &&
              constraints.maxHeight < 720);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          scrollAll ? const SizedBox.shrink() : header,
          Expanded(
            key: const ValueKey('review-scroll-region'),
            child: SingleChildScrollView(
              key: scrollKey,
              primary: true,
              // Stable parent/index for the body: IME/rotation/error changes
              // must not dispose editors or replace the scroll position.
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  scrollAll ? header : const SizedBox.shrink(),
                  KeyedSubtree(key: const ValueKey('review-body'), child: body),
                  scrollAll
                      ? const Divider(height: 1)
                      : const SizedBox.shrink(),
                  scrollAll ? actions : const SizedBox.shrink(),
                ],
              ),
            ),
          ),
          scrollAll ? const SizedBox.shrink() : const Divider(height: 1),
          scrollAll ? const SizedBox.shrink() : actions,
        ],
      );
    },
  );
}
