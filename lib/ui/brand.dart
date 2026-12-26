import 'package:material_ui/material_ui.dart';
import 'package:yf_kit/yf_kit.dart';

/// Your fav video player: black and white, so that the pictures are the only colour there is.
const yfvp = YfBrand(
  name: 'yfvp',
  light: YfPalette(
    brightness: Brightness.light,
    bg: Color(0xFFECEDEE),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFF6F6F7),
    ink: Color(0xFF121416),
    inkSoft: Color(0xFF55595E),
    inkFaint: Color(0xFF8F9499),
    line: Color(0xFFD9DCDF),
    accent: Color(0xFF16181B),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFE2E5E8),
    accentText: Color(0xFF16181B),
    warn: Color(0xFF9A4600),
    warnSoft: Color(0xFFFFE7CE),
  ),
  dark: YfPalette(
    brightness: Brightness.dark,
    bg: Color(0xFF0B0C0D),
    surface: Color(0xFF17191B),
    raised: Color(0xFF232629),
    ink: Color(0xFFF2F4F6),
    inkSoft: Color(0xFFA8AEB4),
    inkFaint: Color(0xFF6A7076),
    line: Color(0xFF30343A),
    accent: Color(0xFFF2F4F6),
    onAccent: Color(0xFF121416),
    accentSoft: Color(0xFF33383D),
    accentText: Color(0xFFF2F4F6),
    warn: Color(0xFFFFB36B),
    warnSoft: Color(0xFF472A12),
  ),
);

/// The family's theme. A switch that is on is white in the dark look, so its knob has to be dark there.
ThemeData lookOf(YfPalette p) {
  final t = yfTheme(p);
  return t.copyWith(
    switchTheme: t.switchTheme.copyWith(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? p.onAccent : const Color(0xFFFFFFFF),
      ),
    ),
  );
}

/// Over a video it is always dark, whatever the pages look like.
final darkLook = lookOf(yfvp.dark);

/// Sponsor parts on the timeline.
const sponsorYellow = Color(0xFFFFC94A);

/// What lies over a picture is the same in light and dark.
const overPicture = Color(0xCC0B0C0D);
