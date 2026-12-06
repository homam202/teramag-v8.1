import 'dart:math' as math;
import 'fft.dart';
import 'grid_math.dart';

/// Processing steps (non-destructive stack, like a filter history).
enum ProcStep { despike, destripe, background, smooth, edgePreserve, analytic, secondDeriv, upward }

List<List<double>> applySteps(List<List<double>> m, List<ProcStep> steps) {
  var cur = m;
  for (final s in steps) {
    cur = applyStep(cur, s);
  }
  return cur;
}

List<List<double>> applyStep(List<List<double>> m, ProcStep s) {
  switch (s) {
    case ProcStep.despike:
      return _despike(m);
    case ProcStep.destripe:
      return _destripe(m);
    case ProcStep.background:
      return _background(m);
    case ProcStep.smooth:
      return gaussianBlur(m, 1.0);
    case ProcStep.edgePreserve:
      return _bilateral(m);
    case ProcStep.analytic:
      return _analytic(m);
    case ProcStep.secondDeriv:
      return spectralGain(m, (k) => k * k);
    case ProcStep.upward:
      return upwardContinue(m, 2.0);
  }
}

/// Upward continuation by [h] cells (smooths and emphasises deeper sources).
List<List<double>> upwardContinue(List<List<double>> m, double h) =>
    h <= 0 ? copyMatrix(m) : spectralGain(m, (k) => math.exp(-h * k));

List<double> _flat(List<List<double>> m) => [for (final r in m) ...r];

List<List<double>> gaussianBlur(List<List<double>> m, double sigma) {
  final rows = m.length, cols = m.first.length;
  final rad = math.max(1, (3 * sigma).ceil());
  final k = [for (var i = -rad; i <= rad; i++) math.exp(-(i * i) / (2 * sigma * sigma))];
  final sum = k.reduce((a, b) => a + b);
  for (var i = 0; i < k.length; i++) {
    k[i] /= sum;
  }
  final tmp = List.generate(rows, (r) => List.generate(cols, (c) {
        var acc = 0.0;
        for (var i = -rad; i <= rad; i++) {
          acc += m[r][(c + i).clamp(0, cols - 1)] * k[i + rad];
        }
        return acc;
      }));
  return List.generate(rows, (r) => List.generate(cols, (c) {
        var acc = 0.0;
        for (var i = -rad; i <= rad; i++) {
          acc += tmp[(r + i).clamp(0, rows - 1)][c] * k[i + rad];
        }
        return acc;
      }));
}

List<List<double>> _despike(List<List<double>> m) {
  final med = median3x3(m);
  final rows = m.length, cols = m.first.length;
  final res = [for (var r = 0; r < rows; r++) [for (var c = 0; c < cols; c++) m[r][c] - med[r][c]]];
  final sg = math.max(robustSigma(_flat(res)), 1.0);
  return [
    for (var r = 0; r < rows; r++)
      [for (var c = 0; c < cols; c++) res[r][c].abs() > 3.5 * sg ? med[r][c] : m[r][c]]
  ];
}

/// Levels each line (row) to the common median, ignoring the overall tilt.
List<List<double>> _destripe(List<List<double>> m) {
  final flat = removePlane(m);
  final gm = median(_flat(flat));
  return [
    for (var r = 0; r < m.length; r++)
      () {
        final off = median(flat[r]) - gm;
        return [for (final v in m[r]) v - off];
      }()
  ];
}

/// Subtracts a smooth regional field (heavy blur of the outlier-clipped data).
List<List<double>> _background(List<List<double>> m) {
  final all = _flat(m);
  final med = median(all);
  final sg = math.max(robustSigma(all), 1.0);
  final clip = [for (final r in m) [for (final v in r) v.clamp(med - 2 * sg, med + 2 * sg).toDouble()]];
  final sigma = math.max(2.0, math.min(m.length, m.first.length) / 4);
  final low = gaussianBlur(clip, sigma);
  return [
    for (var r = 0; r < m.length; r++) [for (var c = 0; c < m.first.length; c++) m[r][c] - low[r][c] + med]
  ];
}

List<List<double>> _bilateral(List<List<double>> m) {
  final rows = m.length, cols = m.first.length;
  final sr = math.max(robustSigma(_flat(m)) * 2.0, 1.0);
  const ss = 1.2;
  return List.generate(rows, (r) => List.generate(cols, (c) {
        var acc = 0.0, wsum = 0.0;
        for (var dr = -2; dr <= 2; dr++) {
          for (var dc = -2; dc <= 2; dc++) {
            final rr = r + dr, cc = c + dc;
            if (rr < 0 || rr >= rows || cc < 0 || cc >= cols) continue;
            final dv = m[rr][cc] - m[r][c];
            final w = math.exp(-(dr * dr + dc * dc) / (2 * ss * ss)) * math.exp(-(dv * dv) / (2 * sr * sr));
            acc += w * m[rr][cc];
            wsum += w;
          }
        }
        return acc / wsum;
      }));
}

/// Analytic-signal amplitude: sqrt(gx^2 + gy^2 + gz^2). Peaks sit over the source edges/centre
/// regardless of the polarity of the anomaly.
List<List<double>> _analytic(List<List<double>> m) {
  final rows = m.length, cols = m.first.length;
  final gz = spectralGain(m, (k) => k);
  return List.generate(rows, (r) => List.generate(cols, (c) {
        final gx = (m[r][math.min(c + 1, cols - 1)] - m[r][math.max(c - 1, 0)]) / 2;
        final gy = (m[math.min(r + 1, rows - 1)][c] - m[math.max(r - 1, 0)][c]) / 2;
        return math.sqrt(gx * gx + gy * gy + gz[r][c] * gz[r][c]);
      }));
}
