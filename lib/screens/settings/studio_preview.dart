import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../services/daily_grace_service.dart';

const studioPalettes = [
  [Color(0xff21446b), Color(0xff0c1326), Color(0xff8abff4)],
  [Color(0xff146056), Color(0xff071e29), Color(0xff8ce6cb)],
  [Color(0xff573a82), Color(0xff19172e), Color(0xffcfacf9)],
];
const studioTitles = ['Daily Grace', 'Daily Word', 'Shortcuts'];
const studioShortcuts = [
  ('Bible', Icons.menu_book_rounded, '/bible'),
  ('Quiz', Icons.quiz_outlined, '/daily_bible_quiz'),
  ('Events', Icons.calendar_today_rounded, '/events'),
];
const _gold = Color(0xffffdea2);

enum StudioDevice { android, iphone, ipad }

/// A scaled illustration. Native widget hosts control sizing and lock-screen tint.
class StudioPreview extends StatelessWidget {
  const StudioPreview({
    super.key,
    required this.device,
    required this.mode,
    required this.kind,
    required this.skin,
    required this.scale,
    required this.position,
    required this.verse,
    required this.canvasKey,
    required this.photo,
    required this.onShortcut,
    required this.ratio,
  });

  final StudioDevice device;
  final int mode, kind, skin;
  final double scale, position, ratio;
  final DailyScripture? verse;
  final GlobalKey canvasKey;
  final Uint8List? photo;
  final ValueChanged<String> onShortcut;
  bool get apple => device != StudioDevice.android;
  bool get tablet => device == StudioDevice.ipad;
  bool get lock => mode == 1;
  bool get wallpaper => mode == 2;
  List<Color> get tones => studioPalettes[skin];

  @override
  Widget build(BuildContext context) {
    final width = tablet ? 640.0 : 390.0;
    final height = width / ratio;
    final corner = tablet
        ? 26.0
        : apple
            ? 51.0
            : 37.0;
    final frame = BorderRadius.circular(corner);
    return Semantics(
      label: '${const ['Android', 'iPhone', 'iPad'][device.index]} ${const [
        'Home Screen',
        'Lock Screen',
        'wallpaper'
      ][mode]} preview',
      child: SizedBox(
          height: tablet ? 344 : 372,
          child: FittedBox(
            child: MediaQuery.withNoTextScaling(
                child: DefaultTextStyle(
              style: const TextStyle(
                  fontFamily: 'Outfit', color: Colors.white, fontSize: 16),
              child: IconTheme(
                  data: const IconThemeData(color: Colors.white),
                  child: Container(
                    width: width + 30,
                    height: height + 30,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                        color: const Color(0xff0a0d14),
                        borderRadius: BorderRadius.circular(corner + 12),
                        border: Border.all(
                            width: 3, color: const Color(0xff8995a7))),
                    child: ClipRRect(
                        borderRadius: frame,
                        child: Stack(fit: StackFit.expand, children: [
                          // Only this boundary is exported. System chrome is drawn above it.
                          RepaintBoundary(
                              key: canvasKey,
                              child: Stack(fit: StackFit.expand, children: [
                                CustomPaint(painter: _Horizon(skin)),
                                if (wallpaper && photo != null)
                                  Image.memory(photo!,
                                      fit: BoxFit.cover,
                                      color: const Color(0x90031021),
                                      colorBlendMode: BlendMode.srcOver),
                                if (wallpaper)
                                  Padding(
                                      padding: EdgeInsets.symmetric(
                                          horizontal: width * .09,
                                          vertical: height * .1),
                                      child: Align(
                                          alignment: Alignment(0, position),
                                          child: FittedBox(
                                              fit: BoxFit.scaleDown,
                                              child: SizedBox(
                                                  width: width * .8,
                                                  child: DecoratedBox(
                                                      // Keep the reading legible even over the sun.
                                                      decoration:
                                                          const BoxDecoration(
                                                        boxShadow: [
                                                          BoxShadow(
                                                            color: Color(
                                                                0xb3060d20),
                                                            spreadRadius: 18,
                                                            blurRadius: 40,
                                                          )
                                                        ],
                                                      ),
                                                      child: _reading(
                                                          large: true)))))),
                              ])),
                          if (!wallpaper) ...[
                            Positioned(
                                left: 26,
                                right: 26,
                                top: 15,
                                child: Row(children: [
                                  Text(lock ? '' : '9:41',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700)),
                                  const Spacer(),
                                  if (!tablet)
                                    const Icon(
                                        Icons.signal_cellular_alt_rounded,
                                        size: 19),
                                  const SizedBox(width: 6),
                                  const Icon(Icons.wifi_rounded, size: 19),
                                  const SizedBox(width: 6),
                                  const RotatedBox(
                                      quarterTurns: 1,
                                      child: Icon(Icons.battery_full_rounded,
                                          size: 22)),
                                ])),
                            if (!tablet)
                              Positioned(
                                  top: apple ? 10 : 14,
                                  left: 0,
                                  right: 0,
                                  child: Center(
                                      child: Container(
                                          width: apple ? 112 : 17,
                                          height: apple ? 32 : 17,
                                          decoration: BoxDecoration(
                                              color: Colors.black,
                                              borderRadius:
                                                  BorderRadius.circular(24))))),
                            if (lock) ...[
                              Positioned(
                                  top: height * .08,
                                  left: 20,
                                  right: 20,
                                  child: Column(children: [
                                    const Icon(Icons.lock_rounded, size: 22),
                                    const SizedBox(height: 10),
                                    const Text('Monday, December 21',
                                        style: TextStyle(
                                            fontSize: 18,
                                            fontWeight: FontWeight.w500)),
                                    Text('9:41',
                                        style: TextStyle(
                                            fontSize: apple ? 96 : 86,
                                            letterSpacing: -4,
                                            height: 1.1,
                                            fontWeight: apple
                                                ? FontWeight.w600
                                                : FontWeight.w300)),
                                    const SizedBox(height: 16),
                                    SizedBox(
                                        width: apple ? 262 : 340,
                                        child: _widget()),
                                  ])),
                              Positioned(
                                  bottom: 50,
                                  left: 34,
                                  right: 34,
                                  child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        for (final icon in [
                                          Icons.flashlight_on_rounded,
                                          Icons.photo_camera_rounded
                                        ])
                                          CircleAvatar(
                                              backgroundColor: Colors.white24,
                                              radius: 25,
                                              child: Icon(icon,
                                                  color: Colors.white))
                                      ])),
                            ] else ...[
                              Positioned(
                                  left: 24,
                                  right: 24,
                                  top: height * .105,
                                  child: Column(children: [
                                    if (!apple) ...[
                                      const FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Text('Mon, Dec 21    ·    25°',
                                                    style: TextStyle(
                                                        fontSize: 20,
                                                        fontWeight:
                                                            FontWeight.w500)),
                                                SizedBox(width: 6),
                                                Icon(Icons.wb_sunny_rounded,
                                                    size: 21, color: _gold),
                                              ])),
                                      const SizedBox(height: 22),
                                    ],
                                    SizedBox(
                                        width: tablet ? 412 : 342,
                                        child: _widget()),
                                    if (apple)
                                      const Padding(
                                          padding: EdgeInsets.only(top: 8),
                                          child: Text('Grace Connect',
                                              style: TextStyle(fontSize: 14))),
                                  ])),
                              if (height > 710)
                                Positioned(
                                    left: 20,
                                    right: 20,
                                    bottom: 192,
                                    child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceEvenly,
                                        children: [
                                          for (final tile in const [
                                            (
                                              'Calendar',
                                              Icons.calendar_today_rounded,
                                              0xffda655e
                                            ),
                                            (
                                              'Photos',
                                              Icons.filter_vintage_rounded,
                                              0xffd79638
                                            ),
                                            (
                                              'Weather',
                                              Icons.cloud_rounded,
                                              0xff389cd8
                                            ),
                                            (
                                              'Grace',
                                              Icons.auto_awesome_rounded,
                                              0xff124955
                                            ),
                                          ])
                                            Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                      width: 54,
                                                      height: 54,
                                                      decoration: BoxDecoration(
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(
                                                                      apple
                                                                          ? 15
                                                                          : 30),
                                                          color:
                                                              Color(tile.$3)),
                                                      child: Icon(tile.$2,
                                                          color: Colors.white,
                                                          size: 28)),
                                                  const SizedBox(height: 6),
                                                  Text(tile.$1,
                                                      style: const TextStyle(
                                                          fontSize: 13,
                                                          color: Colors.white,
                                                          shadows: [
                                                            Shadow(
                                                                color: Colors
                                                                    .black,
                                                                blurRadius: 6)
                                                          ])),
                                                ]),
                                        ])),
                              Positioned(
                                  left: 18,
                                  right: 18,
                                  bottom: 48,
                                  child: _dock()),
                            ],
                            Positioned(
                                bottom: 10,
                                left: 0,
                                right: 0,
                                child: Center(
                                    child: Container(
                                        width: 125,
                                        height: 5,
                                        decoration: BoxDecoration(
                                            color: Colors.white,
                                            borderRadius:
                                                BorderRadius.circular(8))))),
                          ],
                        ])),
                  )),
            )),
          )),
    );
  }

  Widget _reading({bool large = false}) {
    final accessory = apple && lock;
    final small = lock && !large;
    final lines = large
        ? null
        : small
            ? 2
            : apple
                ? 4
                : 5;
    final accent = accessory ? Colors.white : _gold;
    final text = verse!;
    return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(
                kind == 0
                    ? Icons.auto_awesome_rounded
                    : Icons.format_quote_rounded,
                color: accent,
                size: large ? 22 : 16),
            const SizedBox(width: 8),
            Expanded(
                child: Text(
                    accessory && text.reference.isNotEmpty
                        ? text.reference
                        : studioTitles[kind].toUpperCase(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: accent,
                        letterSpacing: accessory ? 0 : 1.6,
                        fontSize: large ? 16 : 13))),
          ]),
          SizedBox(
              height: large
                  ? 19
                  : small
                      ? 6
                      : 12),
          Text(text.text,
              maxLines: lines,
              overflow: large ? TextOverflow.visible : TextOverflow.ellipsis,
              style: TextStyle(
                  fontFamily: accessory ? 'Outfit' : 'serif',
                  fontFamilyFallback: const ['Outfit'],
                  height: 1.24,
                  fontSize: (large
                          ? 32
                          : small
                              ? 17
                              : 20) *
                      scale,
                  color: Colors.white,
                  shadows: large
                      ? const [Shadow(color: Colors.black54, blurRadius: 12)]
                      : null)),
          if (!accessory && text.reference.isNotEmpty) ...[
            SizedBox(height: large ? 18 : 10),
            Text(text.reference,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: accent,
                    fontSize: large ? 19 : 14,
                    fontWeight: FontWeight.w600)),
          ],
        ]);
  }

  Widget _widget() {
    final accessory = apple && lock;
    return Container(
        padding: EdgeInsets.all(accessory ? 10 : 17),
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(accessory ? 16 : 24),
            color: accessory ? Colors.white.withValues(alpha: .1) : null,
            gradient: accessory
                ? null
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: tones.take(2).toList()),
            border: Border.all(color: Colors.white24)),
        child: kind != 2
            ? _reading()
            : Row(children: [
                for (final shortcut in studioShortcuts)
                  Expanded(
                      child: Semantics(
                          button: true,
                          child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => onShortcut(shortcut.$1),
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                        backgroundColor: Colors.white12,
                                        radius: accessory ? 19 : 23,
                                        child: Icon(shortcut.$2,
                                            size: 22,
                                            color: accessory
                                                ? Colors.white
                                                : _gold)),
                                    const SizedBox(height: 6),
                                    Text(shortcut.$1,
                                        style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600)),
                                  ])))),
              ]));
  }

  Widget _dock() => Column(children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          for (int i = 0; i < 3; i++)
            Container(
                width: 7,
                height: 7,
                margin: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                    color: i == 0 ? Colors.white : Colors.white38,
                    shape: BoxShape.circle)),
        ]),
        const SizedBox(height: 15),
        Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: BoxDecoration(
                color: apple ? Colors.white.withValues(alpha: .18) : null,
                borderRadius: BorderRadius.circular(30)),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final item in const [
                    (Icons.phone_rounded, 0xff28b782),
                    (Icons.public, 0xff3d93f1),
                    (Icons.chat_bubble_rounded, 0xff6271df),
                    (Icons.camera_alt_rounded, 0xff55677f)
                  ])
                    DecoratedBox(
                        decoration: BoxDecoration(
                            borderRadius:
                                BorderRadius.circular(apple ? 15 : 30),
                            gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Color.lerp(
                                      Color(item.$2), Colors.white, .28)!,
                                  Color(item.$2)
                                ])),
                        child: Padding(
                            padding: const EdgeInsets.all(12),
                            child:
                                Icon(item.$1, size: 30, color: Colors.white))),
                ])),
      ]);
}

/// Layered, resolution-independent artwork for both the sample screen and PNG.
class _Horizon extends CustomPainter {
  const _Horizon(this.skin);
  final int skin;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final colors = studioPalettes[skin];
    final rect = Offset.zero & size;
    canvas.drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [colors[1], colors[0], colors[2], colors[1]],
              stops: const [0, .48, .75, 1]).createShader(rect));
    final light = Offset(w * .73, h * .62);
    canvas.drawCircle(
        light,
        w * .45,
        Paint()
          ..shader = RadialGradient(
                  colors: [_gold.withValues(alpha: .48), Colors.transparent])
              .createShader(Rect.fromCircle(center: light, radius: w * .45)));
    canvas.drawCircle(
        light, w * .088, Paint()..color = const Color(0xffffe4b8));
    final random = math.Random(18);
    for (int i = 0; i < 90; i++) {
      canvas.drawCircle(
          Offset(w * random.nextDouble(), h * .56 * random.nextDouble()),
          random.nextDouble() * 1.25,
          Paint()..color = Colors.white54);
    }
    for (int layer = 0; layer < 5; layer++) {
      final path = Path()..moveTo(0, h);
      for (int i = 0; i <= 100; i++) {
        final x = i / 100;
        final y = .7 +
            layer * .052 +
            .058 * math.sin(x * 6.4 - layer * 1.7) +
            .015 * math.sin(x * 18 + layer) +
            random.nextDouble() * .006;
        path.lineTo(x * w, y * h);
      }
      path.lineTo(w, h);
      path.close();
      canvas.drawPath(
          path, Paint()..color = Color.lerp(colors[0], colors[1], layer / 4)!);
    }
  }

  @override
  bool shouldRepaint(_Horizon oldDelegate) => skin != oldDelegate.skin;
}
