import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// Your fav video player: raspberry.
const yfvp = YfBrand(
  name: 'yfvp',
  light: YfPalette(
    brightness: Brightness.light,
    bg: Color(0xFFF5E8EC),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFFBF2F5),
    ink: Color(0xFF2A0B16),
    inkSoft: Color(0xFF6D4653),
    inkFaint: Color(0xFFA98491),
    line: Color(0xFFE8D2DA),
    accent: Color(0xFFD0184F),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFFCD8E2),
    accentText: Color(0xFFA10F3B),
    warn: Color(0xFF9A4600),
    warnSoft: Color(0xFFFFE7CE),
  ),
  dark: YfPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF16070C),
    surface: Color(0xFF241018),
    raised: Color(0xFF341A24),
    ink: Color(0xFFFBEAEF),
    inkSoft: Color(0xFFD2AAB7),
    inkFaint: Color(0xFF8C6270),
    line: Color(0xFF4D2A37),
    accent: Color(0xFFFF86A5),
    onAccent: Color(0xFF3A0616),
    accentSoft: Color(0xFF5E1A32),
    accentText: Color(0xFFFFB9CB),
    warn: Color(0xFFFFB36B),
    warnSoft: Color(0xFF472A12),
  ),
);

/// Sponsor parts on the timeline.
const sponsorYellow = Color(0xFFFFC94A);

/// What lies over a picture is the same in light and dark.
const overPicture = Color(0xCC14060C);
