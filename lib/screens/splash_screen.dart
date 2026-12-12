import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_colors.dart';
import '../widgets/grace_brand_mark.dart';

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.onComplete});

  final VoidCallback? onComplete;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final foreground = dark ? AppColors.textPrimaryDark : AppColors.primary;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: dark ? AppColors.backgroundDark : AppColors.background,
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const GraceBrandMark(size: 76),
                      const SizedBox(height: 18),
                      Text(
                        'Grace Connect',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.lora(
                          color: foreground,
                          fontSize: 33,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -1.2,
                          height: 1.1,
                        ),
                      ),
                      const SizedBox(height: 17),
                      Container(
                        width: 27,
                        height: 2,
                        color: AppColors.secondary,
                      ),
                    ],
                  ),
                ),
              ),
              Positioned(
                bottom: 35,
                left: 0,
                right: 0,
                child: Center(
                  child: SizedBox.square(
                    dimension: 19,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: foreground,
                      semanticsLabel: 'Starting Grace Connect',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
