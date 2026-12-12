import 'package:flutter/material.dart';

/// Shows the monogram from the existing Grace Connect logo.
class GraceBrandMark extends StatelessWidget {
  const GraceBrandMark({super.key, this.size = 36});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: const ClipOval(
        child: FittedBox(
          fit: BoxFit.fill,
          child: SizedBox.square(
            dimension: 263,
            child: Stack(
              children: [
                Positioned(
                  left: -130,
                  top: -29,
                  width: 500,
                  height: 500,
                  child: _LogoImage(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LogoImage extends StatelessWidget {
  const _LogoImage();

  @override
  Widget build(BuildContext context) {
    return Image.asset('assets/logo.png', excludeFromSemantics: true);
  }
}
