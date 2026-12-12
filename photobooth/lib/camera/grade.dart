import 'dart:convert';
import 'dart:math' as math;

/// The staff's colour grade (Cài đặt → Màu ảnh), set before the event and applied to every
/// photo and Live clip taken afterwards, under the guest's filter. Guests never see it.
///
/// The colour part is baked into the filters' 3D LUTs (still shader and clip export alike), so a
/// grade costs nothing per photo. [vignette] adds to the filter's own; [corner] rounds the photo
/// windows on the print.
class PhotoGrade {
  const PhotoGrade({
    this.exposure = 0,
    this.brightness = 0,
    this.contrast = 0,
    this.highlights = 0,
    this.shadows = 0,
    this.temperature = 0,
    this.tint = 0,
    this.saturation = 0,
    this.vibrance = 0,
    this.vignette = 0,
    this.corner = 0,
    this.skin = 0,
    this.film = 0,
    this.sharpen = 0,
  });

  /// All in −1 … +1 (sliders show −100 … +100), except [vignette] 0 … 1 and [corner] 0 … [maxCorner].
  final double exposure;
  final double brightness;
  final double contrast;
  final double highlights;
  final double shadows;

  /// + warm (amber) / − cool (blue).
  final double temperature;

  /// + magenta (pink) / − green.
  final double tint;
  final double saturation;

  /// Saturation that spares colours already strong (and skin): muted colours gain most.
  final double vibrance;
  final double vignette;

  /// Photo window corner radius on the print, in card pixels (1200 × 1776 card).
  final double corner;

  /// "Sáng da" 0 … 1: skin tones (orange hues) lighter and less yellow (hue kept). Works on the
  /// colours alone (no face detection), so the preview, the print and the Live clip all get it.
  final double skin;

  /// "Hiệu ứng phim" 0 … 1: how much of the filters' film look (grain, light leak, halation,
  /// vignette, faded blacks, soft contrast) is kept. 0, the default: clean and sharp, only the
  /// filters' colours.
  final double film;

  /// "Độ nét" 0 … 1: unsharp mask on the photo (stills and preview).
  final double sharpen;

  static const none = PhotoGrade();
  static const double maxCorner = 80;

  bool get isNeutral => colourNeutral && vignette == 0 && corner == 0 && film == 0 && sharpen == 0;

  /// No change to the colours (the LUTs stay the filters' own).
  bool get colourNeutral =>
      exposure == 0 &&
      brightness == 0 &&
      contrast == 0 &&
      highlights == 0 &&
      shadows == 0 &&
      temperature == 0 &&
      tint == 0 &&
      saturation == 0 &&
      vibrance == 0 &&
      skin == 0;

  PhotoGrade copyWith({
    double? exposure,
    double? brightness,
    double? contrast,
    double? highlights,
    double? shadows,
    double? temperature,
    double? tint,
    double? saturation,
    double? vibrance,
    double? vignette,
    double? corner,
    double? skin,
    double? film,
    double? sharpen,
  }) => PhotoGrade(
    exposure: exposure ?? this.exposure,
    brightness: brightness ?? this.brightness,
    contrast: contrast ?? this.contrast,
    highlights: highlights ?? this.highlights,
    shadows: shadows ?? this.shadows,
    temperature: temperature ?? this.temperature,
    tint: tint ?? this.tint,
    saturation: saturation ?? this.saturation,
    vibrance: vibrance ?? this.vibrance,
    vignette: vignette ?? this.vignette,
    corner: corner ?? this.corner,
    skin: skin ?? this.skin,
    film: film ?? this.film,
    sharpen: sharpen ?? this.sharpen,
  );

  Map<String, double> toJson() => {
    'exposure': exposure,
    'brightness': brightness,
    'contrast': contrast,
    'highlights': highlights,
    'shadows': shadows,
    'temperature': temperature,
    'tint': tint,
    'saturation': saturation,
    'vibrance': vibrance,
    'vignette': vignette,
    'corner': corner,
    'skin': skin,
    'film': film,
    'sharpen': sharpen,
  };

  static PhotoGrade fromJson(Map<String, Object?> j) {
    double v(String k, [double lo = -1, double hi = 1]) => ((j[k] as num?)?.toDouble() ?? 0).clamp(lo, hi);
    return PhotoGrade(
      exposure: v('exposure'),
      brightness: v('brightness'),
      contrast: v('contrast'),
      highlights: v('highlights'),
      shadows: v('shadows'),
      temperature: v('temperature'),
      tint: v('tint'),
      saturation: v('saturation'),
      vibrance: v('vibrance'),
      vignette: v('vignette', 0, 1),
      corner: v('corner', 0, maxCorner),
      skin: v('skin', 0, 1),
      film: v('film', 0, 1),
      sharpen: v('sharpen', 0, 1),
    );
  }

  String encode() => jsonEncode(toJson());

  static PhotoGrade decode(String? s) {
    if (s == null) return none;
    try {
      return fromJson((jsonDecode(s) as Map).cast<String, Object?>());
    } catch (_) {
      return none;
    }
  }

  @override
  bool operator ==(Object other) => other is PhotoGrade && other.encode() == encode();

  @override
  int get hashCode => encode().hashCode;

  /// The grade on one colour (0 … 1 each), before the filter. Pure function.
  List<double> apply(double r, double g, double b) {
    var c = [r, g, b];
    // Exposure: ±1 stop.
    if (exposure != 0) {
      final k = math.pow(2, exposure).toDouble();
      c = [for (final v in c) v * k];
    }
    // White balance (multiplicative: black stays black).
    if (temperature != 0) {
      c[0] *= 1 + temperature * 0.14;
      c[1] *= 1 + temperature * 0.03;
      c[2] *= 1 - temperature * 0.16;
    }
    if (tint != 0) {
      c[0] *= 1 + tint * 0.05;
      c[1] *= 1 - tint * 0.1;
      c[2] *= 1 + tint * 0.05;
    }
    c = [for (final v in c) v.clamp(0.0, 1.0)];
    // Brightness: lifts / lowers the mid-tones, black and white stay put.
    if (brightness != 0) {
      final gamma = math.pow(2, -brightness * 0.9).toDouble();
      c = [for (final v in c) math.pow(v, gamma).toDouble()];
    }
    // Contrast around mid grey.
    if (contrast != 0) {
      final k = 1 + contrast * (contrast > 0 ? 0.6 : 0.5);
      c = [for (final v in c) (v - 0.5) * k + 0.5];
    }
    // Highlights / shadows: shift the bright / dark tones only.
    if (highlights != 0 || shadows != 0) {
      final l = _luma(c).clamp(0.0, 1.0);
      final hw = _smoothstep(0.45, 1.0, l);
      final sw = 1 - _smoothstep(0.0, 0.55, l);
      final d = highlights * 0.22 * hw + shadows * 0.22 * sw;
      c = [for (final v in c) v + d];
    }
    c = [for (final v in c) v.clamp(0.0, 1.0)];
    if (skin != 0) c = _brightenSkin(c, skin);
    // Saturation, then vibrance (weighted by how grey the colour still is).
    if (saturation != 0 || vibrance != 0) {
      final l = _luma(c);
      final mx = c.reduce(math.max), mn = c.reduce(math.min);
      final amount = (1 + saturation) * (1 + vibrance * (1 - (mx - mn)) * (vibrance > 0 ? 0.9 : 1));
      c = [for (final v in c) l + (v - l) * amount];
    }
    return [for (final v in c) v.clamp(0.0, 1.0)];
  }

  /// How much [c] looks like skin (0 … 1): an orange hue (about 5° … 55°), moderately saturated,
  /// not too dark. Soft edges, so a 17³ LUT shows no bands.
  static double skinWeight(List<double> c) {
    final mx = c.reduce(math.max), mn = c.reduce(math.min);
    if (mx <= 0 || c[0] < mx) return 0; // red is not the strongest: not skin
    final d = mx - mn;
    if (d <= 0) return 0;
    final hue = 60 * (c[1] - c[2]) / d; // red max: −60 … 60
    final sat = d / mx;
    final l = _luma(c);
    return _smoothstep(-5, 8, hue) *
        (1 - _smoothstep(45, 62, hue)) *
        _smoothstep(0.06, 0.16, sat) *
        (1 - _smoothstep(0.7, 0.9, sat)) *
        _smoothstep(0.08, 0.22, l);
  }

  /// Lighter, less yellow skin, same hue; strength [k] 0 … 1. (It used to add a touch of pink too:
  /// with a cool white balance and the pink filters that turned faces red.)
  static List<double> _brightenSkin(List<double> c, double k) {
    final w = skinWeight(c) * k;
    if (w <= 0) return c;
    // Lift the dark / mid skin only, gently: skin from mid-bright up (under the booth's lights) is
    // left as it is, so faces never wash out or glare even with the slider at 100.
    final lift = 0.14 * w * (1 - _smoothstep(0.4, 0.68, _luma(c)));
    var out = [for (final v in c) v + (1 - v) * lift];
    // Less saturated (the yellow cast), the hue left where it is.
    final l = _luma(out);
    out = [for (final v in out) l + (v - l) * (1 - 0.2 * w)];
    return [for (final v in out) v.clamp(0.0, 1.0)];
  }

  /// Lowest hue skin may end up at (degrees; red 0, natural skin about 15 … 30).
  static const double skinHueFloor = 14;

  /// Highest saturation skin may end up at.
  static const double skinMaxSat = 0.5;

  /// How much a camera colour may be skin, pink-cast skin included (hue −30° … 55°, red the
  /// strongest, moderately saturated, not too dark). Soft edges, so a LUT shows no bands.
  static double skinish(List<double> c) {
    final mx = c.reduce(math.max), mn = c.reduce(math.min);
    if (mx <= 0 || c[0] < mx) return 0;
    final d = mx - mn;
    if (d <= 0) return 0;
    final hue = 60 * (c[1] - c[2]) / d; // red max: −60 … 60
    final sat = d / mx;
    return _smoothstep(-34, -22, hue) *
        (1 - _smoothstep(45, 58, hue)) *
        _smoothstep(0.05, 0.12, sat) *
        (1 - _smoothstep(0.55, 0.72, sat)) *
        _smoothstep(0.06, 0.16, _luma(c));
  }

  /// Skin protection, after the grade AND the filter: [out] is where they sent the camera colour
  /// [input]. White balance pulled cool, "Sáng da" and the pink filters all push faces from orange
  /// towards red / magenta; next to a cool background that reads as red faces. Where [input]
  /// looks like skin, [out]'s hue is held at [skinHueFloor] or above (a little of the push is
  /// kept, so the pink filters still show) and its saturation at [skinMaxSat] or below; its
  /// brightness is kept. Everything else is returned untouched.
  static List<double> keepSkin(List<double> input, List<double> out) {
    final w = skinish(input);
    if (w <= 0) return out;
    final mx = out.reduce(math.max), mn = out.reduce(math.min);
    final d = mx - mn;
    if (mx <= 0 || d <= 0) return out;
    // Hue in degrees, −180 … 180 (red 0, magenta −60).
    double hue;
    if (out[0] >= out[1] && out[0] >= out[2]) {
      hue = 60 * (out[1] - out[2]) / d;
    } else if (out[1] >= out[2]) {
      hue = 60 * (2 + (out[2] - out[0]) / d);
    } else {
      hue = 60 * (4 + (out[0] - out[1]) / d) - 360;
    }
    final sat = d / mx;
    final newHue = hue >= skinHueFloor || hue < -90 ? hue : skinHueFloor - (skinHueFloor - hue) * 0.15;
    final newSat = math.min(sat, skinMaxSat);
    if (newHue == hue && newSat == sat) return out;
    // Rebuild from hue / saturation / value (newHue is −90 … 60 here: red is the strongest).
    final lo = mx * (1 - newSat);
    final span = mx - lo;
    final fixed = newHue >= 0 ? [mx, lo + span * newHue / 60, lo] : [mx, lo, lo + span * -newHue / 60];
    // Same brightness as before.
    final l0 = _luma(out), l1 = _luma(fixed);
    final k = l1 > 0 ? l0 / l1 : 1.0;
    return [for (var i = 0; i < 3; i++) (out[i] + ((fixed[i] * k).clamp(0.0, 1.0) - out[i]) * w).clamp(0.0, 1.0)];
  }

  static double _luma(List<double> c) => 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2];

  static double _smoothstep(double a, double b, double x) {
    final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }
}
