import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../services/daily_grace_service.dart';
import '../../preview_mode.dart';
import 'studio_preview.dart';

class WidgetStudioScreen extends StatefulWidget {
  const WidgetStudioScreen({super.key});
  @override
  State<WidgetStudioScreen> createState() => _WidgetStudioScreenState();
}

class _WidgetStudioScreenState extends State<WidgetStudioScreen> {
  static const names = ['Midnight', 'Grove', 'Orbit'];
  StudioDevice device = StudioDevice.android;
  bool edited = false;
  bool initializedDevice = false;
  final canvasKey = GlobalKey();
  late Future<DailyScripture> scripture = DailyGraceService.scripture();
  late Future<DailyScripture> word = loadWord();
  int mode = 0, skin = 0, kind = 0;
  double scale = 1, position = -.28;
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!initializedDevice) {
      initializedDevice = true;
      if (isLocalPreview) {
        device = Uri.base.queryParameters['device'] == 'ipad'
            ? StudioDevice.ipad
            : Uri.base.queryParameters['device'] == 'android'
                ? StudioDevice.android
                : StudioDevice.iphone;
      } else if (apple) {
        device = MediaQuery.sizeOf(context).shortestSide >= 600
            ? StudioDevice.ipad
            : StudioDevice.iphone;
      }
    }
  }

  Future<void> restore() async {
    if (isLocalPreview) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && !edited) {
        setState(() {
          skin = (prefs.getInt('studio.skin') ?? 0).clamp(0, 2).toInt();
          scale = (prefs.getDouble('studio.scale') ?? 1)
              .clamp(.85, 1.25)
              .toDouble();
        });
      }
    } catch (_) {
      // Defaults work without persistent storage.
    }
  }

  Future<DailyScripture> loadWord() async {
    if (isLocalPreview) {
      return const DailyScripture('Reflection · Psalm 46:10',
          'Make room for a quiet moment today. Let peace guide your next step.');
    }
    try {
      final value = await Supabase.instance.client
          .rpc('get_daily_word_widget')
          .timeout(const Duration(seconds: 6));
      if (value is Map &&
          value['message'] is String &&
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
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } on PlatformException catch (error) {
      notice(error.code == 'widget_group'
          ? 'Widget sharing is unavailable on this installation. You can still create wallpapers.'
          : 'This device could not complete the request.');
    } catch (_) {
      notice('Could not complete that action. Please try again.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> apply({bool notify = true}) async {
    await DailyGraceService.channel
        .invokeMethod<void>('style', {'skin': skin, 'scale': scale});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('studio.skin', skin);
    await prefs.setDouble('studio.scale', scale);
    if (notify) notice('Appearance saved. Your widgets will refresh shortly.');
  }

  Future<void> pin() async {
    await apply(notify: false);
    if (!mounted) return;
    bool sent;
    try {
      sent = kind == 2
          ? await DailyGraceService.channel
                  .invokeMethod<bool>('pinShortcuts') ??
              false
          : await DailyGraceService.requestPin(dailyWord: kind == 1);
    } on PlatformException {
      sent = false;
    }
    if (!sent) {
      notice(
          'Touch and hold the Home Screen, then choose Widgets → Grace Connect.');
    }
  }

  Future<void> pick() async {
    final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1800,
        maxHeight: 3200,
        requestFullMetadata: false);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    Object? failed;
    await precacheImage(MemoryImage(bytes), context,
        onError: (error, _) => failed = error);
    if (failed != null) {
      notice('This image could not be read. Try a different photo.');
      return;
    }
    if (mounted) setState(() => photo = bytes);
  }

  Future<void> export({bool lock = false}) async {
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    final box =
        canvasKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    // A scrolled-off canvas is not a valid popover anchor on iPad.
    final viewport = Offset.zero & MediaQuery.sizeOf(context);
    final visible =
        (box.localToGlobal(Offset.zero) & box.size).intersect(viewport);
    final origin = visible.isEmpty
        ? Rect.fromCenter(center: viewport.center, width: 2, height: 2)
        : visible;
    final image = await box.toImage(pixelRatio: 1080 / box.size.width);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw StateError('Unable to encode wallpaper');
      final png =
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      if (lock) {
        final ok = await DailyGraceService.channel
            .invokeMethod<bool>('lockWallpaper', png);
        notice(ok == true
            ? 'Lock Screen wallpaper updated.'
            : 'Save the image and set it in Wallpaper settings.');
      } else {
        await SharePlus.instance.share(ShareParams(
          downloadFallbackEnabled: true,
          files: [
            XFile.fromData(png, mimeType: 'image/png', name: 'Grace.png')
          ],
          fileNameOverrides: ['Grace.png'],
          sharePositionOrigin: origin,
        ));
      }
    } finally {
      image.dispose();
    }
  }

  double get screenRatio {
    if (!isLocalPreview && !kIsWeb) {
      final size = MediaQuery.sizeOf(context);
      return (size.shortestSide / size.longestSide).clamp(.4, .8).toDouble();
    }
    return switch (device) {
      StudioDevice.android => .46,
      StudioDevice.iphone => .462,
      StudioDevice.ipad => .75
    };
  }

  Widget controls(DailyScripture? verse) {
    final theme = Theme.of(context);
    final colors = studioPalettes[skin];
    final preview = AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(28),
          gradient: RadialGradient(
              center: const Alignment(.06, -.2),
              radius: .95,
              colors: [colors.first, const Color(0xff0c1221)])),
      child: Column(children: [
        StudioPreview(
            device: device,
            mode: mode,
            kind: kind,
            skin: skin,
            scale: scale,
            position: position,
            verse: verse,
            canvasKey: canvasKey,
            photo: photo,
            ratio: screenRatio,
            onShortcut: (name) =>
                notice('Preview · Opens $name in Grace Connect.')),
        const SizedBox(height: 14),
        Text(
            wallpaper
                ? '1080 × ${(1080 / screenRatio).round()} px   ·   PNG'
                : '${const [
                    'Android',
                    'iPhone',
                    'iPad'
                  ][device.index]}   ·   ${mode == 0 ? 'Home Screen' : 'Lock Screen'}',
            textAlign: TextAlign.center,
            style: const TextStyle(
                color: Color(0xffd8e4f4), fontSize: 12, letterSpacing: .5)),
      ]),
    );
    final settings =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Appearance',
          style: theme.textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        for (int i = 0; i < names.length; i++)
          ChoiceChip(
              label: Text(names[i]),
              selected: skin == i,
              avatar: CircleAvatar(backgroundColor: studioPalettes[i].first),
              onSelected: (_) => setState(() {
                    edited = true;
                    skin = i;
                  })),
      ]),
      if (kind != 2) ...[
        const SizedBox(height: 12),
        Text('Text size    ${(scale * 100).round()}%'),
        Slider(
            value: scale,
            min: .85,
            max: 1.25,
            divisions: 8,
            onChanged: (v) => setState(() {
                  edited = true;
                  scale = v;
                })),
      ],
      if (wallpaper) ...[
        const Text('Vertical placement'),
        Slider(
            value: position,
            min: -.7,
            max: .8,
            onChanged: (v) => setState(() => position = v)),
        OutlinedButton.icon(
            onPressed: () => run(pick),
            icon: const Icon(Icons.photo_outlined),
            label: const Text('Choose a background photo')),
        if (photo != null)
          TextButton(
              onPressed: () => setState(() => photo = null),
              child: const Text('Remove photo')),
        FilledButton(
            onPressed: () => run(() => export()),
            child: const Text('Save or share wallpaper')),
        if (android && !isLocalPreview)
          OutlinedButton(
              onPressed: () async {
                final confirm = await showDialog<bool>(
                    context: context,
                    builder: (ctx) => AlertDialog(
                            title: const Text(
                                'Replace your Lock Screen wallpaper?'),
                            content: const Text(
                                'This sets a still image. It will stay the same tomorrow.'),
                            actions: [
                              TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancel')),
                              FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Replace')),
                            ]));
                if (confirm == true && mounted) {
                  await run(() => export(lock: true));
                }
              },
              child: const Text('Set Lock Screen wallpaper')),
        const Text(
            'A still image. Save it, then choose it in your device’s wallpaper settings. Photos stay on this device until you share them.'),
      ] else ...[
        if (!isLocalPreview && (android || apple))
          FilledButton(
              onPressed: () => run(apply),
              child: const Text('Apply style to all widgets')),
        if (!isLocalPreview && android && mode == 0)
          OutlinedButton(
              onPressed: () => run(pin),
              child: const Text('Add to Home Screen')),
        const SizedBox(height: 10),
        Text(mode == 0
            ? device == StudioDevice.android
                ? 'Touch and hold your Home Screen. Open the widget gallery and find Grace Connect. Choose a size or drag the handles where supported.'
                : 'Touch and hold the Home Screen. Open the widget gallery, find Grace Connect and choose a size. Tap Add Widget.'
            : device != StudioDevice.android
                ? 'Touch and hold your Lock Screen. Choose Customize → Lock Screen → Add Widgets → Grace Connect. Apple controls colour and space.'
                : 'Look for Grace Connect in your Lock Screen widget picker. If your device has no picker, use Wallpaper instead.'),
        const SizedBox(height: 8),
        if (mode == 1 && device != StudioDevice.android && kind == 2)
          const Text(
              'Tap the Lock Screen widget to pick Bible, Quiz or Events after unlocking.'),
        Text(mode == 1
            ? 'Lock Screen content can be visible to others. Availability depends on the device and OS.'
            : device == StudioDevice.android
                ? 'Your launcher may adapt widget size, spacing and colours.'
                : 'Your Home Screen settings can change the widget’s appearance.'),
        if (isLocalPreview)
          const Text('Sample preview · Device settings stay unchanged.'),
      ],
    ]);
    return LayoutBuilder(builder: (_, constraints) {
      if (constraints.maxWidth >= 650) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: preview),
          const SizedBox(width: 24),
          Expanded(child: settings)
        ]);
      }
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [preview, const SizedBox(height: 20), settings]);
    });
  }

  Widget _surfaces() {
    const labels = ['Home', 'Lock', 'Wallpaper'];
    void select(int item) => setState(() {
          mode = item;
          if (wallpaper && kind == 2) kind = 0;
        });
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < 310 ||
          MediaQuery.textScalerOf(context).scale(14) > 18) {
        return Wrap(spacing: 6, alignment: WrapAlignment.center, children: [
          for (final (i, text) in labels.indexed)
            ChoiceChip(
                showCheckmark: false,
                label: Text(text),
                selected: i == mode,
                onSelected: (_) => select(i)),
        ]);
      }
      return SegmentedButton<int>(
          segments: [
            for (final (i, text) in labels.indexed)
              ButtonSegment(value: i, label: Text(text))
          ],
          showSelectedIcon: false,
          selected: {mode},
          onSelectionChanged: (s) => select(s.first));
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Widget Studio')),
        body: SafeArea(
            child: AbsorbPointer(
                absorbing: busy,
                child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                    child: Center(
                        child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 940),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (busy) const LinearProgressIndicator(),
                                  if (isLocalPreview || kIsWeb) ...[
                                    Wrap(
                                        alignment: WrapAlignment.center,
                                        spacing: 8,
                                        children: [
                                          for (final item
                                              in StudioDevice.values)
                                            ChoiceChip(
                                                showCheckmark: false,
                                                label: Text(const [
                                                  'Android',
                                                  'iPhone',
                                                  'iPad'
                                                ][item.index]),
                                                selected: device == item,
                                                onSelected: (_) => setState(
                                                    () => device = item)),
                                        ]),
                                    const SizedBox(height: 10),
                                  ],
                                  _surfaces(),
                                  const SizedBox(height: 10),
                                  Wrap(
                                      spacing: 8,
                                      alignment: WrapAlignment.center,
                                      children: [
                                        for (int i = 0;
                                            i < (wallpaper ? 2 : 3);
                                            i++)
                                          ChoiceChip(
                                              showCheckmark: false,
                                              label: Text(studioTitles[i]),
                                              selected: kind == i,
                                              onSelected: (_) =>
                                                  setState(() => kind = i)),
                                      ]),
                                  const SizedBox(height: 12),
                                  if (kind == 2)
                                    controls(null)
                                  else
                                    FutureBuilder<DailyScripture>(
                                        key: ValueKey(kind),
                                        future: kind == 0 ? scripture : word,
                                        builder: (_, snap) {
                                          if (snap.hasError) {
                                            return TextButton(
                                                onPressed: () => setState(() {
                                                      if (kind == 1) {
                                                        word = loadWord();
                                                      } else {
                                                        scripture =
                                                            DailyGraceService
                                                                .scripture();
                                                      }
                                                    }),
                                                child: const Text(
                                                    'Unable to load. Tap to retry.'));
                                          }
                                          return snap.hasData
                                              ? controls(snap.data)
                                              : const LinearProgressIndicator();
                                        }),
                                ])))))),
      );
}

class WidgetShortcutsScreen extends StatelessWidget {
  const WidgetShortcutsScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Grace shortcuts')),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(16), children: [
          for (final entry in studioShortcuts)
            Card(
                child: ListTile(
              leading: Icon(entry.$2),
              title: Text(entry.$1),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pushReplacementNamed(context, entry.$3),
            )),
        ])),
      );
}
