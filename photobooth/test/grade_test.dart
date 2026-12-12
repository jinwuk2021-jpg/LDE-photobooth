import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:photobooth/camera/filters.dart';
import 'package:photobooth/camera/grade.dart';

void main() {
  const grey = [0.5, 0.5, 0.5];
  List<double> on(PhotoGrade g, [List<double> c = grey]) => g.apply(c[0], c[1], c[2]);

  test('neutral grade changes nothing, and the LUT stays the filter\'s own', () {
    for (final c in [
      grey,
      const [0.1, 0.4, 0.9],
      const [1.0, 0.0, 0.3],
    ]) {
      final out = on(PhotoGrade.none, c);
      for (var i = 0; i < 3; i++) {
        expect(out[i], closeTo(c[i], 1e-9));
      }
    }
    final f = BoothFilter.values.first;
    expect(buildLut(f, grade: PhotoGrade.none).rgb, buildLut(f).rgb);
    expect(
      buildLut(f, grade: const PhotoGrade(vignette: 0.5, corner: 30)).rgb,
      buildLut(f).rgb,
      reason: 'vignette and corners are not colours',
    );
  });

  test('each slider moves the picture the way its name says', () {
    expect(on(const PhotoGrade(exposure: 0.5))[1], greaterThan(0.6));
    expect(on(const PhotoGrade(exposure: -0.5))[1], lessThan(0.4));
    expect(on(const PhotoGrade(brightness: 0.5))[1], greaterThan(0.55));
    // Brightness keeps black and white.
    expect(on(const PhotoGrade(brightness: 1), const [0, 0, 0]), [0, 0, 0]);
    expect(on(const PhotoGrade(brightness: 1), const [1, 1, 1]), [1, 1, 1]);
    // Contrast: darks darker, lights lighter.
    expect(on(const PhotoGrade(contrast: 0.8), const [0.3, 0.3, 0.3])[0], lessThan(0.3));
    expect(on(const PhotoGrade(contrast: 0.8), const [0.7, 0.7, 0.7])[0], greaterThan(0.7));
    // Highlights move the bright tones, not the dark ones (and shadows the other way round).
    expect(on(const PhotoGrade(highlights: -1), const [0.9, 0.9, 0.9])[0], lessThan(0.85));
    expect(on(const PhotoGrade(highlights: -1), const [0.1, 0.1, 0.1])[0], closeTo(0.1, 0.005));
    expect(on(const PhotoGrade(shadows: 1), const [0.1, 0.1, 0.1])[0], greaterThan(0.2));
    expect(on(const PhotoGrade(shadows: 1), const [0.95, 0.95, 0.95])[0], closeTo(0.95, 0.005));
    // Warm: red above blue; cool: the other way.
    final warm = on(const PhotoGrade(temperature: 0.8));
    expect(warm[0], greaterThan(warm[2] + 0.1));
    final cool = on(const PhotoGrade(temperature: -0.8));
    expect(cool[2], greaterThan(cool[0] + 0.1));
    // Tint +: magenta (green down); −: green.
    final pink = on(const PhotoGrade(tint: 1));
    expect(pink[1], lessThan(pink[0]));
    // Saturation −1: grey.
    final mono = on(const PhotoGrade(saturation: -1), const [0.8, 0.3, 0.2]);
    expect(mono[0], closeTo(mono[2], 1e-6));
    // Vibrance boosts a muted colour more than a strong one.
    double spread(List<double> c) => c.reduce((a, b) => a > b ? a : b) - c.reduce((a, b) => a < b ? a : b);
    const muted = [0.55, 0.5, 0.45], strong = [0.9, 0.2, 0.1];
    final gainMuted = spread(on(const PhotoGrade(vibrance: 1), muted)) / spread(muted);
    final gainStrong = spread(on(const PhotoGrade(vibrance: 1), strong)) / spread(strong);
    expect(gainMuted, greaterThan(gainStrong));
  });

  test('saved as JSON, clamped when read back, vignette reaches the clip look', () {
    const g = PhotoGrade(exposure: 0.2, temperature: -0.4, vignette: 0.3, corner: 40);
    expect(PhotoGrade.decode(g.encode()), g);
    expect(PhotoGrade.decode(null), PhotoGrade.none);
    expect(PhotoGrade.decode('nonsense'), PhotoGrade.none);
    expect(
      PhotoGrade.decode('{"exposure": 9, "corner": 500}'),
      const PhotoGrade(exposure: 1, corner: PhotoGrade.maxCorner),
    );
    final f = BoothFilter.values.first;
    // Hiệu ứng phim off (the default): only the grade's own vignette.
    expect(f.look(grade: g).vignette, closeTo(0.3, 1e-9));
    expect(f.look(grade: g.copyWith(film: 1)).vignette, closeTo(f.recipe.vignette + 0.3, 1e-9));
    // A warm grade warms every filter's LUT (mid grey entry).
    final plain = buildLut(f, size: 3).rgb, warm = buildLut(f, size: 3, grade: const PhotoGrade(temperature: 1)).rgb;
    const mid = (1 + 1 * 3 + 1 * 9) * 3;
    expect(warm[mid] - warm[mid + 2], greaterThan(plain[mid] - plain[mid + 2] + 0.05));
  });

  group('sáng da, hiệu ứng phim, độ nét', () {
    test('skin: a yellowish face gets lighter and less yellow; greys, blues and greens do not move', () {
      const g = PhotoGrade(skin: 1);
      final face = [0.62, 0.45, 0.30];
      final out = g.apply(face[0], face[1], face[2]);
      double luma(List<double> c) => 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2];
      expect(luma(out), greaterThan(luma(face) + 0.04));
      // Less yellow: blue closer to red.
      expect(out[0] - out[2], lessThan(face[0] - face[2]));
      for (final c in [
        [0.5, 0.5, 0.5],
        [0.2, 0.4, 0.8],
        [0.3, 0.6, 0.3],
      ]) {
        final o = g.apply(c[0], c[1], c[2]);
        for (var i = 0; i < 3; i++) {
          expect(o[i], closeTo(c[i], 1e-9));
        }
      }
    });

    test('no red faces: whatever the grade and the filter, skin stays orange-ish; greys / blues / reds of clothes untouched', () {
      double hue(List<double> c) {
        final mx = c.reduce(math.max), mn = c.reduce(math.min), d = mx - mn;
        if (mx == c[0]) return 60 * (c[1] - c[2]) / d;
        if (mx == c[1]) return 60 * (2 + (c[2] - c[0]) / d);
        return 60 * (4 + (c[0] - c[1]) / d) - 360;
      }

      // The settings that turned faces red: white balance pulled cool, Sáng da 100, more saturation.
      const red = PhotoGrade(temperature: -0.6, skin: 1, saturation: 0.2, tint: 0.3);
      for (final f in BoothFilter.values) {
        for (final face in [
          [0.78, 0.60, 0.50],
          [0.55, 0.40, 0.33],
          [0.85, 0.66, 0.62],
        ]) {
          final g = red.apply(face[0], face[1], face[2]);
          final out = PhotoGrade.keepSkin(face, gradeColor(f.recipeFor(red), g[0], g[1], g[2]));
          expect(hue(out), greaterThan(5), reason: '${f.name} $face → $out');
          final mx = out.reduce(math.max), mn = out.reduce(math.min);
          expect((mx - mn) / mx, lessThanOrEqualTo(PhotoGrade.skinMaxSat + 1e-9));
        }
      }
      // A natural face through a plain filter is not touched.
      final plain = gradeColor(BoothFilter.values.first.recipe, 0.78, 0.60, 0.50);
      expect(PhotoGrade.keepSkin(const [0.78, 0.60, 0.50], plain), plain);
      // Not skin: left exactly as the grade / filter made it.
      for (final c in [
        [0.5, 0.5, 0.5],
        [0.2, 0.4, 0.8],
        [0.3, 0.6, 0.3],
        [0.9, 0.1, 0.15], // a red dress
      ]) {
        final made = [c[2], c[0], c[1]];
        expect(PhotoGrade.keepSkin(c, made), made);
      }
    });

    test('Sáng da keeps the hue (no pink added)', () {
      const g = PhotoGrade(skin: 1);
      for (final face in [
        [0.62, 0.45, 0.30],
        [0.45, 0.32, 0.22],
      ]) {
        final out = g.apply(face[0], face[1], face[2]);
        final h0 = 60 * (face[1] - face[2]) / (face[0] - face[2]);
        final h1 = 60 * (out[1] - out[2]) / (out[0] - out[2]);
        expect(h1, closeTo(h0, 1.5));
      }
    });

    test('skin: an already bright face (booth lights) is left alone, no glare', () {
      const g = PhotoGrade(skin: 1);
      double luma(List<double> c) => 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2];
      for (final bright in [
        [0.97, 0.86, 0.76],
        [0.85, 0.68, 0.55], // mid-bright face: also not lifted
      ]) {
        final out = g.apply(bright[0], bright[1], bright[2]);
        // Not brighter (only the yellow cast eased), and nothing clipped to white.
        expect(luma(out) - luma(bright), lessThan(0.01));
        expect(out.every((v) => v < 0.99), isTrue);
      }
    });

    test('skin at 100: a mid face is lifted gently, never more than 0.1', () {
      const g = PhotoGrade(skin: 1);
      double luma(List<double> c) => 0.299 * c[0] + 0.587 * c[1] + 0.114 * c[2];
      for (final face in [
        [0.62, 0.45, 0.30],
        [0.45, 0.32, 0.22],
        [0.75, 0.56, 0.42],
      ]) {
        final out = g.apply(face[0], face[1], face[2]);
        expect(luma(out) - luma(face), lessThan(0.1));
      }
    });

    test('film 0 (default): no grain, leak, halation, fade; colours kept. film 1: the recipe as is', () {
      for (final f in BoothFilter.values) {
        final clean = f.recipeFor(PhotoGrade.none);
        expect(clean.grain, 0);
        expect(clean.leak, 0);
        expect(clean.halation, 0);
        expect(clean.fade, 0);
        expect(clean.vignette, 0);
        expect(clean.contrast, 1);
        expect(clean.temperature, f.recipe.temperature);
        expect(clean.saturation, f.recipe.saturation);
        expect(identical(f.recipeFor(const PhotoGrade(film: 1)), f.recipe), isTrue);
      }
    });

    test('new fields survive save / load, old saves read as 0', () {
      const g = PhotoGrade(skin: 0.4, film: 0.3, sharpen: 0.5);
      expect(PhotoGrade.decode(g.encode()), g);
      expect(PhotoGrade.decode('{"exposure":0.2}').film, 0);
      expect(PhotoGrade.none.isNeutral, isTrue);
      expect(const PhotoGrade(sharpen: 0.3).isNeutral, isFalse);
      expect(const PhotoGrade(skin: 0.3).colourNeutral, isFalse);
    });
  });
}
