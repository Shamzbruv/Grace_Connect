import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/daily_grace_service.dart';

class WidgetStudioScreen extends StatefulWidget {
  const WidgetStudioScreen({super.key});
  @override
  State<WidgetStudioScreen> createState() => _WidgetStudioScreenState();
}

class _WidgetStudioScreenState extends State<WidgetStudioScreen> {
  static const palettes = [
    [Color(0xff21446b), Color(0xff0c1326)],
    [Color(0xff146056), Color(0xff071e29)],
    [Color(0xff573a82), Color(0xff19172e)],
  ];
  static const names = ['Midnight', 'Grove', 'Orbit'];
  static const titles = ['Daily Grace', 'Daily Word', 'Shortcuts'];
  static const gold = Color(0xffffdea2);
  final canvasKey = GlobalKey();
  late Future<DailyScripture> scripture = DailyGraceService.scripture();
  late Future<DailyScripture> word = loadWord();
  int mode = 0, skin = 0, kind = 0;
  double scale = 1, position = .25;
  Uint8List? photo;
  bool busy = false;
  bool get android => DailyGraceService.supportsPin;
  bool get apple => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  bool get wallpaper => mode == 2;

  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) {
        setState(() {
          skin = (prefs.getInt('studio.skin') ?? 0).clamp(0, 2).toInt();
          scale = (prefs.getDouble('studio.scale') ?? 1).clamp(.85, 1.25).toDouble();
        });
      }
    } catch (_) {
      // Defaults work without persistent storage.
    }
  }

  Future<DailyScripture> loadWord() async {
    try {
      final value = await Supabase.instance.client.rpc('get_daily_word_widget')
          .timeout(const Duration(seconds: 6));
      if (value is Map && value['message'] is String &&
          (value['message'] as String).trim().isNotEmpty) {
        return DailyScripture(value['scripture_reference']?.toString() ?? '',
            value['message'] as String);
      }
    } catch (_) {
      // Never substitute sample content for today's published message.
    }
    throw StateError('Daily Word unavailable');
  }

  void notice(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } catch (_) {
      notice('Could not complete that action. Please try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> apply() async {
    await DailyGraceService.channel.invokeMethod<void>('style', {'skin': skin, 'scale': scale});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('studio.skin', skin);
    await prefs.setDouble('studio.scale', scale);
    notice('Appearance saved. Your widgets will refresh shortly.');
  }

  Future<void> pin() async {
    await apply();
    if (!mounted) return;
    final sent = kind == 2
        ? await DailyGraceService.channel.invokeMethod<bool>('pinShortcuts') ?? false
        : await DailyGraceService.requestPin(dailyWord: kind == 1);
    if (!sent) notice('Touch and hold the Home Screen, then choose Widgets → Grace Connect.');
  }

  Future<void> pick() async {
    final file = await ImagePicker().pickImage(
        source: ImageSource.gallery, maxWidth: 1800, maxHeight: 3200, requestFullMetadata: false);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (mounted) setState(() => photo = bytes);
  }

  Future<void> export({bool lock = false}) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final box = canvasKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    final image = await box.toImage(pixelRatio: 1080 / box.size.width);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final png = data!.buffer.asUint8List();
      if (lock) {
        final ok = await DailyGraceService.channel.invokeMethod<bool>('lockWallpaper', png);
        notice(ok == true ? 'Lock Screen wallpaper updated.' : 'Save the image and set it in Wallpaper settings.');
      } else {
        await SharePlus.instance.share(ShareParams(
          files: [XFile.fromData(png, mimeType: 'image/png', name: 'Grace.png')],
          fileNameOverrides: ['Grace.png'], sharePositionOrigin: origin,
        ));
      }
    } finally {
      image.dispose();
    }
  }

  Widget artwork(DailyScripture? verse) {
    final lock = mode == 1;
    final colors = palettes[skin];
    return Center(child: SizedBox(
      width: wallpaper ? 440 * (MediaQuery.sizeOf(context).shortestSide / MediaQuery.sizeOf(context).longestSide).clamp(.4, .75).toDouble() : 360,
      height: wallpaper ? 440 : kind == 2 ? 78 : lock ? 124 : 206,
      child: RepaintBoundary(key: canvasKey, child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(wallpaper ? 0 : 24),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          image: wallpaper && photo != null ? DecorationImage(image: MemoryImage(photo!),
              fit: BoxFit.cover, colorFilter: const ColorFilter.mode(Color(0x88061023), BlendMode.srcOver)) : null,
          border: Border.all(color: Colors.white24),
        ),
        padding: EdgeInsets.all(lock ? 14 : 18),
        alignment: Alignment(0, wallpaper ? position : 0),
        child: kind == 2
            ? Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [for (final name in ['Bible','Quiz','Events'])
                  Text(name, style: const TextStyle(color: gold, fontWeight: FontWeight.bold))])
            : FittedBox(fit: BoxFit.scaleDown, child: SizedBox(width: wallpaper ? 170 : 310,
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('✦   ' + titles[kind].toUpperCase(), style: const TextStyle(
                    fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.w700, color: gold)),
                  SizedBox(height: lock ? 6 : 14),
                  Text(verse!.text, maxLines: wallpaper ? null : lock ? 2 : 4,
                    overflow: wallpaper ? TextOverflow.visible : TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: 'serif', fontSize: (wallpaper ? 14 : 19) * scale,
                      height: 1.3, color: Colors.white)),
                  if (verse.reference.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 9),
                    child: Text(verse.reference, style: const TextStyle(fontSize: 12, color: gold))),
                ]))),
      )),
    ));
  }

  Widget controls(DailyScripture? verse) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    artwork(verse),
    const SizedBox(height: 20),
    Wrap(spacing: 8, children: [
      for (int i = 0; i < names.length; i++)
        ChoiceChip(label: Text(names[i]), selected: skin == i,
          avatar: CircleAvatar(backgroundColor: palettes[i].first),
          onSelected: (_) => setState(() => skin = i)),
    ]),
    if (kind != 2) ...[
      const SizedBox(height: 12),
      Text('Text size  ' + (scale * 100).round().toString() + '%'),
      Slider(value: scale, min: .85, max: 1.25, divisions: 8,
        onChanged: (v) => setState(() => scale = v)),
    ],
    if (wallpaper) ...[
      const Text('Vertical placement'),
      Slider(value: position, min: -.7, max: .8, onChanged: (v) => setState(() => position = v)),
      OutlinedButton.icon(onPressed: () => run(pick), icon: const Icon(Icons.photo_outlined),
          label: const Text('Choose a background photo')),
      if (photo != null) TextButton(onPressed: () => setState(() => photo = null), child: const Text('Remove photo')),
      FilledButton(onPressed: () => run(() => export()), child: const Text('Save or share wallpaper')),
      if (android) OutlinedButton(onPressed: () => run(() async {
        final confirm = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
          title: const Text('Replace your Lock Screen wallpaper?'),
          content: const Text('This sets a still image. It will stay the same tomorrow.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Replace')),
          ]));
        if (confirm == true && mounted) await export(lock: true);
      }), child: const Text('Set Lock Screen wallpaper')),
      const Text('A still image. Save it to Photos, then choose it in Wallpaper settings.'),
    ] else ...[
      if (android || apple)
        FilledButton(onPressed: () => run(apply), child: const Text('Apply style to all widgets')),
      if (android && mode == 0)
        OutlinedButton(onPressed: () => run(pin), child: const Text('Add to Home Screen')),
      const SizedBox(height: 10),
      Text(mode == 0
        ? 'Touch and hold your Home Screen. Open the widget gallery and find Grace Connect. Choose a size or drag the handles where supported.'
        : apple
          ? 'Touch and hold your Lock Screen. Choose Customize → Lock Screen → Add Widgets → Grace Connect. Apple controls colour and space.'
          : 'Look for Grace Connect in your Lock Screen widget picker. If your device has no picker, use Wallpaper instead.'),
      const SizedBox(height: 8),
      const Text('Preview only. Your system adapts the layout. Lock Screen content may be visible to anyone.'),
    ],
  ]);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Widget Studio')),
    body: SafeArea(child: AbsorbPointer(absorbing: busy, child: ListView(
      padding: const EdgeInsets.all(18), children: [
        if (busy) const LinearProgressIndicator(),
        SegmentedButton<int>(segments: const [
          ButtonSegment(value: 0, label: Text('Home')),
          ButtonSegment(value: 1, label: Text('Lock')),
          ButtonSegment(value: 2, label: Text('Wallpaper')),
        ], showSelectedIcon: false, selected: {mode}, onSelectionChanged: (s) => setState(() {
          mode = s.first;
          if (wallpaper && kind == 2) kind = 0;
        })),
        const SizedBox(height: 12),
        Wrap(spacing: 8, children: [
          for (int i = 0; i < (wallpaper ? 2 : 3); i++)
            ChoiceChip(label: Text(titles[i]), selected: kind == i, onSelected: (_) => setState(() => kind = i)),
        ]),
        const SizedBox(height: 16),
        if (kind == 2) controls(null) else FutureBuilder<DailyScripture>(
          key: ValueKey(kind), future: kind == 0 ? scripture : word,
          builder: (_, snap) {
            if (snap.hasError) {
              return TextButton(onPressed: () => setState(() {
                if (kind == 1) { word = loadWord(); } else { scripture = DailyGraceService.scripture(); }
              }), child: const Text('Unable to load. Tap to retry.'));
            }
            return snap.hasData ? controls(snap.data) : const LinearProgressIndicator();
          }),
      ]))),
  );
}
