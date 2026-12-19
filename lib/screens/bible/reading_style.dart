import 'package:flutter/material.dart';
import '../../theme/app_colors.dart';

/// The page, toolbar and search surface use the same paper and ink.
class ReadingStyle {
  ReadingStyle(BuildContext context)
      : dark = Theme.of(context).brightness == Brightness.dark;
  final bool dark;
  Color get paper => dark ? const Color(0xff1e1d1b) : AppColors.readerPaper;
  Color get tile => dark ? const Color(0xff2c2b28) : const Color(0xfffffdf9);
  Color get ink => dark ? const Color(0xfff4eee1) : const Color(0xff302e29);
  Color get muted => dark ? const Color(0xffc4bcac) : const Color(0xff686155);
  Color get accent => dark ? const Color(0xffebc68f) : const Color(0xff815728);
  Color get line => muted.withValues(alpha: .16);
}
