/// TerraMag wire protocol (ASCII lines over Bluetooth Classic SPP).
///
/// LEGACY : "<0..1023>\r\n"                        (512 = zero, 1 count = [legacyNtPerCount] nT)
/// V2 live: "$TL,<g_nT>,<dB_nT>*CS\r\n"            (CS = XOR of the characters between $ and *, 2 hex digits)
/// V2 pt  : "$TM,<id>,<g_nT>,<dB_nT>,<quality 0-100>,<tilt x10 deg>,<sigma_nT>,<flags>*CS\r\n"
///          flags: bit0 warm-up, bit1 rotation-calibrated, bit2 noise measured
/// App -> device: "ACK,<id>\r\n" (point received) and "REDO\r\n" (repeat the last point with the same id).
sealed class Packet {
  const Packet();
}

class LivePacket extends Packet {
  final double nt; // gradient in nT
  final double? dbNt; // total-field gradient in nT (V2 only)
  final bool v2;
  const LivePacket(this.nt, this.dbNt, this.v2);
}

class PointPacket extends Packet {
  final int id;
  final double nt, dbNt, quality, tiltDeg, sigmaNt; // quality 0..1
  final int flags;
  const PointPacket(this.id, this.nt, this.dbNt, this.quality, this.tiltDeg, this.sigmaNt, this.flags);
  bool get warmup => (flags & 1) != 0;
  bool get calibrated => (flags & 2) != 0;
  bool get noiseKnown => (flags & 4) != 0;
}

class BadPacket extends Packet {
  final String line;
  const BadPacket(this.line);
}

class ProtocolParser {
  final double Function() legacyNtPerCount;
  ProtocolParser(this.legacyNtPerCount);

  String _buf = '';

  void reset() => _buf = '';

  /// Feed raw text from the link; returns the packets completed by this chunk.
  List<Packet> feed(String chunk) {
    _buf += chunk.replaceAll('\r', '\n');
    if (_buf.length > 1024 && !_buf.contains('\n')) _buf = ''; // garbage protection
    final out = <Packet>[];
    int nl;
    while ((nl = _buf.indexOf('\n')) >= 0) {
      final line = _buf.substring(0, nl).trim();
      _buf = _buf.substring(nl + 1);
      if (line.isEmpty) continue;
      final p = parseLine(line);
      if (p != null) out.add(p);
    }
    return out;
  }

  static int checksum(String body) {
    var x = 0;
    for (final u in body.codeUnits) {
      x ^= u;
    }
    return x & 0xFF;
  }

  Packet? parseLine(String line) {
    if (line.startsWith(r'$')) return _parseV2(line);
    final v = int.tryParse(line);
    if (v != null) {
      if (v < 0 || v > 1023) return BadPacket(line);
      return LivePacket((v - 512) * legacyNtPerCount(), null, false);
    }
    return null; // debug text etc.
  }

  Packet _parseV2(String line) {
    final star = line.lastIndexOf('*');
    if (star < 2 || line.length < star + 3) return BadPacket(line);
    final body = line.substring(1, star);
    final cs = int.tryParse(line.substring(star + 1, star + 3), radix: 16);
    if (cs == null || cs != checksum(body)) return BadPacket(line);
    final f = body.split(',');
    double? d(int i) => i < f.length ? double.tryParse(f[i]) : null;
    int? n(int i) => i < f.length ? int.tryParse(f[i]) : null;
    if (f[0] == 'TL' && f.length >= 3) {
      final g = d(1), db = d(2);
      if (g == null) return BadPacket(line);
      return LivePacket(g, db, true);
    }
    if (f[0] == 'TM' && f.length >= 8) {
      final id = n(1), g = d(2), db = d(3), q = d(4), tilt = d(5), sg = d(6), fl = n(7);
      if (id == null || g == null || db == null || q == null || tilt == null || sg == null || fl == null) {
        return BadPacket(line);
      }
      return PointPacket(id, g, db, (q / 100).clamp(0.0, 1.0).toDouble(), tilt / 10, sg, fl);
    }
    return BadPacket(line);
  }
}
