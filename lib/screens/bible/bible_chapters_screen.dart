import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../services/haptic_service.dart';
import '../../models/bible_data.dart';
import '../../theme/app_motion.dart';
import 'bible_reader_screen.dart';
import 'reading_style.dart';

class BibleChaptersScreen extends StatelessWidget {
  final BibleBook book;
  const BibleChaptersScreen({super.key, required this.book});

  @override
  Widget build(BuildContext context) {
    final style = ReadingStyle(context);
    return Scaffold(
      backgroundColor: style.paper,
      appBar: AppBar(
        backgroundColor: style.paper,
        foregroundColor: style.ink,
        surfaceTintColor: Colors.transparent,
        title: Text(book.name,
            style: GoogleFonts.lora(
                color: style.ink, fontWeight: FontWeight.w600)),
      ),
      body: SafeArea(
          child: Center(
              child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Text('Choose a chapter',
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(color: style.muted))),
          Expanded(
              child: ChapterGrid(
                  book: book,
                  onSelected: (number) {
                    HapticService.selection();
                    Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => BibleReaderScreen(
                                book: book, chapter: number)));
                  })),
        ]),
      ))),
    );
  }
}

class ChapterGrid extends StatelessWidget {
  const ChapterGrid(
      {super.key, required this.book, required this.onSelected, this.current});
  final BibleBook book;
  final ValueChanged<int> onSelected;
  final int? current;

  @override
  Widget build(BuildContext context) {
    final style = ReadingStyle(context);
    return LayoutBuilder(builder: (context, constraints) {
      final size = MediaQuery.textScalerOf(context).scale(18);
      final columns = ((constraints.maxWidth - 30) / (42 + size * 1.3))
          .floor()
          .clamp(1, 10);
      return GridView.builder(
          padding: const EdgeInsets.all(20),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: 10,
              mainAxisSpacing: 10),
          itemCount: book.chapters,
          itemBuilder: (_, i) {
            final selected = i + 1 == current;
            return Semantics(
                selected: selected,
                label: 'Chapter',
                child: PressFeedback(
                    child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                            padding: EdgeInsets.zero,
                            side: BorderSide(color: style.line),
                            foregroundColor: selected ? style.paper : style.ink,
                            backgroundColor:
                                selected ? style.accent : style.tile,
                            textStyle: GoogleFonts.lora(
                                fontSize: 18, fontWeight: FontWeight.w600)),
                        onPressed: () => onSelected(i + 1),
                        child: Text('${i + 1}'))));
          });
    });
  }
}
