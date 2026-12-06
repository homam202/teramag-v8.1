import 'dart:convert';
import 'dart:math' as math;
import '../core/processing/grid_math.dart';
import '../core/processing/health.dart';
import '../features/analysis_3d/grid_processor.dart';
import 'findings.dart';

const aiSystemPrompt = '''
You are an expert in near-surface magnetometry and archaeo-geophysics. You help a field operator interpret a hand-held grid survey made with a DIY dual-sensor magnetic gradiometer (two RM3100 sensors, vertical baseline 50 cm).

How to read the data:
- Values are vertical-gradient anomalies in nT, relative to the instrument zero. Positive = more magnetic material near the lower sensor; negative = less (or reversed polarity, e.g. the low side lobe of a dipole).
- A magnetometer responds to ferrous / magnetised material only. It cannot detect gold, silver, copper, brass or other non-magnetic metals, and a void is only seen indirectly (a weak negative anomaly or a disturbed-soil pattern). Never claim a certain identification.
- A compact strong positive peak with a weaker negative neighbour is the classic ferrous dipole. Broad weak anomalies are usually geology, soil moisture or modern debris.
- "local_detector_targets" come from a simple rule-based detector in the app; treat them as hints, confirm or correct them from the matrix.
- The matrix may be down-sampled; row 0 is the first survey line, columns run along each line. Coordinates are metres from the corner of the grid.
- Depth values are rough rules of thumb only.

Write a concise report (max 350 words) in plain text with no markdown symbols (no #, *, or tables; use short lines starting with "- "):
1) Overall picture and data quality.
2) The most interesting targets: position (x, y in m), signal in nT, likely nature, confidence (low / medium / high) and why.
3) Problems that could mislead (tilt, noise, edge cuts, low coverage, striping).
4) Concrete next steps to verify (rescan with 20 cm spacing around the peaks, a second pass at a different heading or height, a metal detector pass, digging safety).
Be honest about uncertainty and never invent data that is not in the input.
''';

/// Builds the JSON payload (kept small: the matrix is block-averaged to at most 20 x 20).
String buildScanPayload({
  required GridProcessor grid,
  required List<List<double>> data, // filled matrix actually analysed (no NaN)
  required List<Finding> findings,
  required HealthReport health,
  required double thresholdNt,
  required String soilName,
  required String protocol,
}) {
  final rows = data.length, cols = data.first.length;
  final flat = [for (final r in data) ...r];
  final sp = grid.spacingCm / 100.0;

  // down-sample
  final k = math.max(1, (math.max(rows, cols) / 20).ceil());
  final outRows = (rows / k).ceil(), outCols = (cols / k).ceil();
  final small = List.generate(outRows, (br) {
    return List.generate(outCols, (bc) {
      var sum = 0.0, n = 0;
      for (var r = br * k; r < math.min(rows, br * k + k); r++) {
        for (var c = bc * k; c < math.min(cols, bc * k + k); c++) {
          sum += data[r][c];
          n++;
        }
      }
      return (sum / n).round();
    });
  });

  final map = <String, dynamic>{
    'instrument': 'dual RM3100 gradiometer, vertical baseline 50 cm, hand-held grid survey',
    'protocol': protocol,
    'units': 'nT',
    'grid': {
      'rows': rows,
      'cols': cols,
      'spacing_cm': grid.spacingCm,
      'size_m': [double.parse((cols * sp).toStringAsFixed(2)), double.parse((rows * sp).toStringAsFixed(2))],
      'coverage': double.parse(health.metrics['coverage']!.toStringAsFixed(2)),
      'matrix_downsample_factor': k,
    },
    'stats': {
      'min': flat.reduce(math.min).round(),
      'max': flat.reduce(math.max).round(),
      'median': median(flat).round(),
      'noise_sigma': robustSigma(flat).round(),
    },
    'detection_threshold_nt': thresholdNt.round(),
    'soil': soilName,
    'data_health': {
      'grade': health.grade,
      'score': double.parse(health.score.toStringAsFixed(2)),
      'issues': health.issues,
      'unscanned_cells': health.unscanned,
      'saturated_cells': health.saturated,
    },
    'low_quality_points': grid.lowQualityCount(),
    'local_detector_targets': [
      for (final f in findings.take(12))
        {
          'kind': f.kind,
          'confidence': double.parse(f.confidence.toStringAsFixed(2)),
          'center_m': [
            double.parse((((f.c0 + f.c1) / 2) * sp).toStringAsFixed(2)),
            double.parse((((f.r0 + f.r1) / 2) * sp).toStringAsFixed(2)),
          ],
          'size_cm': [f.widthCm.round(), f.lengthCm.round()],
          'peak_nt': f.peakDelta.round(),
          'est_depth_m': double.parse(f.depthM.toStringAsFixed(2)),
          'shape': f.shape,
          'cut_by_edge': f.edgeCut,
          'below_resolution': f.lowRes,
        }
    ],
    'matrix_nt': small,
  };
  return jsonEncode(map);
}

String buildUserPrompt(String payload, String question, bool arabic) {
  final lang = arabic ? 'Arabic' : 'English';
  final q = question.trim().isEmpty ? '' : '\nOperator question: ${question.trim()}\n';
  return 'Analyse this survey.$q\nReply in $lang.\n\nSURVEY DATA (JSON):\n$payload';
}
