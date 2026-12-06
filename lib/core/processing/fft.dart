import 'dart:math' as math;

int nextPow2(int n) {
  var p = 1;
  while (p < n) {
    p <<= 1;
  }
  return p;
}

/// In-place iterative radix-2 FFT. Length must be a power of two.
void fft1d(List<double> re, List<double> im, {bool inverse = false}) {
  final n = re.length;
  // bit reversal
  var j = 0;
  for (var i = 1; i < n; i++) {
    var bit = n >> 1;
    for (; (j & bit) != 0; bit >>= 1) {
      j ^= bit;
    }
    j ^= bit;
    if (i < j) {
      final tr = re[i];
      re[i] = re[j];
      re[j] = tr;
      final ti = im[i];
      im[i] = im[j];
      im[j] = ti;
    }
  }
  for (var len = 2; len <= n; len <<= 1) {
    final ang = 2 * math.pi / len * (inverse ? 1 : -1);
    final wr = math.cos(ang), wi = math.sin(ang);
    for (var i = 0; i < n; i += len) {
      var cr = 1.0, ci = 0.0;
      for (var k = 0; k < len ~/ 2; k++) {
        final a = i + k, b = i + k + len ~/ 2;
        final xr = re[b] * cr - im[b] * ci;
        final xi = re[b] * ci + im[b] * cr;
        re[b] = re[a] - xr;
        im[b] = im[a] - xi;
        re[a] += xr;
        im[a] += xi;
        final ncr = cr * wr - ci * wi;
        ci = cr * wi + ci * wr;
        cr = ncr;
      }
    }
  }
  if (inverse) {
    for (var i = 0; i < n; i++) {
      re[i] /= n;
      im[i] /= n;
    }
  }
}

int _reflect(int i, int n) {
  final p = 2 * n;
  var k = i % p;
  if (k < 0) k += p;
  return k < n ? k : p - 1 - k;
}

/// Applies a radially symmetric gain g(k) (k in rad/cell) in the frequency domain.
/// The grid is mirror-padded to a power of two to limit edge artefacts.
List<List<double>> spectralGain(List<List<double>> m, double Function(double k) gain) {
  final rows = m.length, cols = m.first.length;
  final pr = nextPow2(rows * 2), pc = nextPow2(cols * 2);
  final or = (pr - rows) ~/ 2, oc = (pc - cols) ~/ 2;
  final re = List.generate(pr, (i) => List.generate(pc, (j) => m[_reflect(i - or, rows)][_reflect(j - oc, cols)]));
  final im = List.generate(pr, (_) => List.filled(pc, 0.0));

  for (var i = 0; i < pr; i++) {
    fft1d(re[i], im[i]);
  }
  for (var j = 0; j < pc; j++) {
    final cr = [for (var i = 0; i < pr; i++) re[i][j]];
    final ci = [for (var i = 0; i < pr; i++) im[i][j]];
    fft1d(cr, ci);
    for (var i = 0; i < pr; i++) {
      re[i][j] = cr[i];
      im[i][j] = ci[i];
    }
  }
  for (var i = 0; i < pr; i++) {
    final ky = 2 * math.pi * (i <= pr ~/ 2 ? i : i - pr) / pr;
    for (var j = 0; j < pc; j++) {
      final kx = 2 * math.pi * (j <= pc ~/ 2 ? j : j - pc) / pc;
      final g = gain(math.sqrt(kx * kx + ky * ky));
      re[i][j] *= g;
      im[i][j] *= g;
    }
  }
  for (var j = 0; j < pc; j++) {
    final cr = [for (var i = 0; i < pr; i++) re[i][j]];
    final ci = [for (var i = 0; i < pr; i++) im[i][j]];
    fft1d(cr, ci, inverse: true);
    for (var i = 0; i < pr; i++) {
      re[i][j] = cr[i];
      im[i][j] = ci[i];
    }
  }
  for (var i = 0; i < pr; i++) {
    fft1d(re[i], im[i], inverse: true);
  }
  return List.generate(rows, (r) => List.generate(cols, (c) => re[r + or][c + oc]));
}
