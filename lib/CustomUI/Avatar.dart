import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

const _palettes = <List<Color>>[
  [Color(0xFFC0EB75), Color(0xFF5C940D)],
  [Color(0xFFD63E6A), Color(0xFF8E2245)],
  [Color(0xFF3E9CD6), Color(0xFF22718E)],
  // dodam wiecej kiedys pzodro
];

int hashOf(String s) {
  var h = 7;
  for (final u in s.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return h;
}


Color tintFor(String id) => _palettes[hashOf(id) % _palettes.length][1];

// awatar
class FireflyAvatar extends StatelessWidget {
  const FireflyAvatar({
    super.key,
    required this.id,
    required this.name,
    this.bytes,
    this.size = 52,
    this.online = false,
    this.group = false,
  });

  final String id;
  final String name;
  final Uint8List? bytes;
  final double size;
  final bool online;
  final bool group;

  String get _initials {
    final t = name.trim();
    if (t.isEmpty) return '?';
    final parts = t.split(RegExp(r'\s+'));
    if (parts.length > 1) return (parts[0][0] + parts[1][0]).toUpperCase();
    return t[0].toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final pal = _palettes[hashOf(id) % _palettes.length];
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final bg = Theme.of(context).scaffoldBackgroundColor;

    final face = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: bytes == null
            ? LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: pal,
        )
            : null,
      ),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.center,
      child: bytes != null
          ? Image.memory(
        bytes!,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        cacheWidth: (size * dpr).round(),
      )
          : group
          ? Icon(Icons.groups_rounded, size: size * 0.5, color: Colors.white)
          : Text(
        _initials,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.38,
          fontWeight: FontWeight.w700,
        ),
      ),
    );

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          face,
          if (online)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: size * 0.27,
                height: size * 0.27,
                decoration: BoxDecoration(
                  color: Colors.green,
                  shape: BoxShape.circle,
                  border: Border.all(color: bg, width: 2.4),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
