import 'dart:async';

import 'package:apna_pos/core/models/menu_item_model.dart';
import 'package:apna_pos/core/services/sound_service.dart';
import 'package:apna_pos/core/utils/responsive_layout_helper.dart';
import 'package:apna_pos/core/widgets/field_tap_focus_wrapper.dart';
import 'package:apna_pos/core/widgets/sound_feedback_wrapper.dart';
import 'package:apna_pos/features/dashboard/main_layout.dart';
import 'package:apna_pos/features/pos/widgets/pos_product_media_box.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

class _FakeVideoPlatform extends VideoPlayerPlatform {
  final streams = <int, StreamController<VideoEvent>>{};
  final played = <int>[];
  final paused = <int>[];
  final disposed = <int>[];

  @override
  Future<void> init() async {}

  @override
  Future<int?> create(DataSource dataSource) async {
    final id = streams.length;
    final stream = StreamController<VideoEvent>();
    streams[id] = stream;
    stream.add(
      VideoEvent(
        eventType: VideoEventType.initialized,
        duration: const Duration(seconds: 20),
        size: const Size(320, 180),
      ),
    );
    return id;
  }

  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => streams[playerId]!.stream;

  @override
  Future<void> dispose(int playerId) async {
    disposed.add(playerId);
  }

  @override
  Future<void> play(int playerId) async {
    played.add(playerId);
  }

  @override
  Future<void> pause(int playerId) async {
    paused.add(playerId);
  }

  @override
  Future<void> setLooping(int playerId, bool looping) async {}

  @override
  Future<void> setVolume(int playerId, double volume) async {}

  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}

  @override
  Future<void> setMixWithOthers(bool mixWithOthers) async {}

  @override
  Future<void> setPreventsDisplaySleepDuringVideoPlayback(
    int playerId,
    bool value,
  ) async {}

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;

  @override
  Widget buildView(int playerId) =>
      ColoredBox(key: ValueKey('fake-video-$playerId'), color: Colors.black12);
}

class _SizeProbeWidget extends StatelessWidget {
  final void Function(BuildContext context) onBuild;

  const _SizeProbeWidget({required this.onBuild});

  @override
  Widget build(BuildContext context) {
    onBuild(context);
    return const SizedBox.shrink();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Keyboard Focus & Responsiveness Regression Tests', () {
    testWidgets(
      'ResponsiveLayoutHelper does not rebuild when only MediaQuery.viewInsets changes',
      (tester) async {
        int buildCount = 0;

        // Keep a single stable child instance so only MediaQuery inherited updates can trigger rebuilds.
        final probe = _SizeProbeWidget(
          onBuild: (context) {
            buildCount++;
            ResponsiveLayoutHelper.isMobile(context);
            ResponsiveLayoutHelper.isTablet(context);
            ResponsiveLayoutHelper.isDesktop(context);
            ResponsiveLayoutHelper.isWindowsDesktop(context);
            ResponsiveLayoutHelper.isMobileOrAndroid(context);
          },
        );

        Widget buildHarness(EdgeInsets viewInsets) {
          return MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 844),
                viewInsets: viewInsets,
              ),
              child: probe,
            ),
          );
        }

        await tester.pumpWidget(buildHarness(EdgeInsets.zero));
        expect(buildCount, 1);

        // Simulate soft keyboard opening frames without changing screen width.
        await tester.pumpWidget(buildHarness(const EdgeInsets.only(bottom: 160)));
        await tester.pumpWidget(buildHarness(const EdgeInsets.only(bottom: 320)));
        await tester.pumpWidget(buildHarness(EdgeInsets.zero));

        expect(
          buildCount,
          1,
          reason:
              'ResponsiveLayoutHelper uses sizeOf() so keyboard viewInsets frames do not rebuild widgets',
        );
      },
    );

    testWidgets(
      'FieldTapFocusWrapper focuses inner TextField on edge/prefix tap inside outer unfocus GestureDetector',
      (tester) async {
        final focusNode = FocusNode();
        addTearDown(focusNode.dispose);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => FocusScope.of(tester.element(find.byType(Scaffold))).unfocus(),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: FieldTapFocusWrapper(
                        key: const Key('field_card'),
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: [
                              const Icon(Icons.phone, key: Key('prefix_icon')),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  focusNode: focusNode,
                                  decoration: const InputDecoration(
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    FieldTapFocusWrapper(
                      key: const Key('read_only_card'),
                      child: Container(
                        height: 48,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: const TextField(
                          readOnly: true,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                          ),
                        ),
                      ),
                    ),
                    const Expanded(
                      child: SizedBox.expand(
                        child: ColoredBox(
                          key: Key('outside_area'),
                          color: Colors.transparent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(focusNode.hasFocus, isFalse);

        // Tap near the prefix icon / padding edge inside the card rather than on text glyphs.
        await tester.tap(find.byKey(const Key('prefix_icon')));
        await tester.pump();
        expect(focusNode.hasFocus, isTrue);

        // Tapping outside the card still unfocuses normally.
        await tester.tap(find.byKey(const Key('outside_area')));
        await tester.pump();
        expect(focusNode.hasFocus, isFalse);

        // Tapping top border edge inside the 48px container also focuses the field.
        final cardRect = tester.getRect(find.byKey(const Key('field_card')));
        await tester.tapAt(Offset(cardRect.center.dx, cardRect.top + 2));
        await tester.pump();
        expect(focusNode.hasFocus, isTrue);

        // Tapping a readOnly card clears active focus instead of forcing editable focus.
        await tester.tap(find.byKey(const Key('read_only_card')));
        await tester.pump();
        expect(focusNode.hasFocus, isFalse);
      },
    );

    testWidgets(
      'SoundFeedbackWrapper does not play click sound when tapping padded edges inside a TextField or FieldTapFocusWrapper',
      (tester) async {
        int clickCount = 0;
        SoundService.soundEnabled = true;
        SoundService.onButtonClickForTest = () {
          clickCount++;
        };
        addTearDown(() {
          SoundService.soundEnabled = false;
          SoundService.onButtonClickForTest = null;
          SoundService.resetDebounceForTest();
        });

        final focusNode = FocusNode();
        final cardFocusNode = FocusNode();
        addTearDown(focusNode.dispose);
        addTearDown(cardFocusNode.dispose);

        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) =>
                SoundFeedbackWrapper(child: child ?? const SizedBox.shrink()),
            home: Builder(
              builder: (ctx) => GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => FocusScope.of(ctx).unfocus(),
                child: Scaffold(
                  body: Column(
                    children: [
                      SizedBox(
                        width: 240,
                        child: TextField(
                          key: const Key('padded_text_field'),
                          focusNode: focusNode,
                          decoration: const InputDecoration(
                            hintText: 'Phone',
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 16,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      FieldTapFocusWrapper(
                        key: const Key('sound_card_wrapper'),
                        child: Container(
                          height: 48,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Row(
                            children: [
                              const Icon(Icons.lock_outline),
                              const SizedBox(width: 8),
                              Expanded(
                                child: TextField(
                                  focusNode: cardFocusNode,
                                  decoration: const InputDecoration(
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // Tap far-right padded area inside TextField (outside short text glyphs)
        final rect = tester.getRect(find.byKey(const Key('padded_text_field')));
        await tester.tapAt(Offset(rect.right - 6, rect.center.dy));
        await tester.pumpAndSettle();

        expect(focusNode.hasFocus, isTrue);
        expect(
          clickCount,
          0,
          reason:
              'Tapping TextField padding must not fall through to button click sound',
        );

        // Tap top padding edge of FieldTapFocusWrapper
        final cardRect =
            tester.getRect(find.byKey(const Key('sound_card_wrapper')));
        await tester.tapAt(Offset(cardRect.left + 8, cardRect.top + 3));
        await tester.pumpAndSettle();

        expect(cardFocusNode.hasFocus, isTrue);
        expect(
          clickCount,
          0,
          reason:
              'Tapping FieldTapFocusWrapper edge must focus field without click sound',
        );
      },
    );

    testWidgets(
      'SmoothAnimatedIndexedStack excludes offstage tabs from gaining or keeping focus',
      (tester) async {
        final tab0Focus = FocusNode();
        final tab1Focus = FocusNode();
        addTearDown(() {
          tab0Focus.dispose();
          tab1Focus.dispose();
        });

        int currentTab = 0;
        late StateSetter setHostState;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  setHostState = setState;
                  return SmoothAnimatedIndexedStack(
                    index: currentTab,
                    tabBuilders: [
                      (_) => Center(
                            child: TextField(
                              key: const Key('tab0_input'),
                              focusNode: tab0Focus,
                            ),
                          ),
                      (_) => Center(
                            child: TextField(
                              key: const Key('tab1_input'),
                              focusNode: tab1Focus,
                            ),
                          ),
                    ],
                  );
                },
              ),
            ),
          ),
        );

        tab0Focus.requestFocus();
        await tester.pump();
        expect(tab0Focus.hasFocus, isTrue);

        // Switch to tab 1 (mirroring _selectTab behavior + offstage ExcludeFocus).
        FocusManager.instance.primaryFocus?.unfocus();
        setHostState(() => currentTab = 1);
        await tester.pumpAndSettle();

        expect(tab0Focus.hasFocus, isFalse);

        // Even an explicit focus attempt on offstage tab 0 must be blocked.
        tab0Focus.requestFocus();
        await tester.pump();
        expect(tab0Focus.hasFocus, isFalse);

        // Active tab 1 receives focus cleanly.
        tab1Focus.requestFocus();
        await tester.pump();
        expect(tab1Focus.hasFocus, isTrue);
      },
    );

    testWidgets(
      'PosProductMediaBox pauses background video when a modal dialog covers the POS route and resumes on close',
      (tester) async {
        final previous = VideoPlayerPlatform.instance;
        final platform = _FakeVideoPlatform();
        VideoPlayerPlatform.instance = platform;
        addTearDown(() {
          VideoPlayerPlatform.instance = previous;
        });

        final item = MenuItemModel(
          id: 'p1',
          name: 'Pizza',
          description: '',
          price: 199,
          category: 'Food',
          videoUrl: 'assets/pizza.mp4',
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    SizedBox(
                      width: 180,
                      height: 120,
                      child: PosProductMediaBox(
                        item: item,
                        autoPlayVideo: true,
                      ),
                    ),
                    ElevatedButton(
                      key: const Key('open_modal'),
                      onPressed: () {
                        showDialog<void>(
                          context: context,
                          builder: (dlgCtx) => AlertDialog(
                            content: const TextField(
                              key: Key('dialog_input'),
                            ),
                            actions: [
                              TextButton(
                                key: const Key('close_modal'),
                                onPressed: () => Navigator.pop(dlgCtx),
                                child: const Text('Close'),
                              ),
                            ],
                          ),
                        );
                      },
                      child: const Text('Open'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
        expect(platform.played, isNotEmpty);

        final playsBeforeDialog = platform.played.length;
        platform.paused.clear();

        await tester.tap(find.byKey(const Key('open_modal')));
        await tester.pumpAndSettle();
        expect(platform.paused, isNotEmpty);

        await tester.tap(find.byKey(const Key('close_modal')));
        await tester.pumpAndSettle();
        expect(platform.played.length, greaterThan(playsBeforeDialog));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 20));
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump();
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );
  });
}
