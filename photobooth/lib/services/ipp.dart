import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// What a printer says about itself over IPP (Get-Printer-Attributes).
class IppStatus {
  const IppStatus({required this.host, required this.path, this.model, this.state, this.reasons = const []});

  final String host;

  /// The IPP resource that answered, e.g. `/ipp/print`.
  final String path;

  /// printer-make-and-model, e.g. "Canon SELPHY CP1500".
  final String? model;

  /// printer-state: 3 idle, 4 processing, 5 stopped.
  final int? state;

  /// printer-state-reasons, without "none".
  final List<String> reasons;

  String get url => 'ipp://$host$path';

  /// The staff-facing problem, or null when the printer reports nothing wrong.
  String? get problem {
    final texts = <String>[];
    for (final r in reasons) {
      final t = Ipp.reasonText(r);
      if (t != null && !texts.contains(t)) texts.add(t);
    }
    if (texts.isEmpty && state == 5) texts.add('Máy in đang dừng');
    return texts.isEmpty ? null : texts.join(', ');
  }

  /// A problem that stops any sheet from coming out (no paper, no ink, jam, open cover).
  bool get blocking => reasons.any(Ipp.isBlocking);
}

/// A minimal IPP/1.1 client: enough to ask a printer for its state, find its resource path, and
/// find printers on the local /24 network. Printing itself still goes through AirPrint (iOS).
abstract final class Ipp {
  static const port = 631;

  /// Resource paths tried when only an IP is known; SELPHY and most AirPrint printers use the first.
  static const paths = ['/ipp/print', '/ipp', '/'];

  /// True for `ipp://<IPv4>[:port]/…`, the URLs this client can talk to.
  static bool isDirect(String url) {
    final u = Uri.tryParse(url);
    return u != null && (u.scheme == 'ipp' || u.scheme == 'ipps') && isIPv4(u.host);
  }

  static bool isIPv4(String s) {
    final m = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').firstMatch(s);
    return m != null && [1, 2, 3, 4].every((i) => int.parse(m.group(i)!) <= 255);
  }

  /// Status of the printer at [url] (an [isDirect] URL), or null when it does not answer in time.
  static Future<IppStatus?> statusOf(String url, {Duration timeout = const Duration(seconds: 6)}) async {
    final u = Uri.parse(url);
    return query(u.host, u.path.isEmpty ? '/' : u.path, port: u.hasPort ? u.port : port, timeout: timeout);
  }

  /// Tries [paths] on [host]; the first that answers, or null.
  static Future<IppStatus?> find(String host, {Duration timeout = const Duration(seconds: 4)}) async {
    for (final path in paths) {
      final s = await query(host, path, timeout: timeout);
      if (s != null) return s;
    }
    return null;
  }

  /// Get-Printer-Attributes on http://[host]:[port][path]; null on no answer or an IPP error.
  static Future<IppStatus?> query(
    String host,
    String path, {
    int port = Ipp.port,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      return await () async {
        final req = await client.post(host, port, path);
        req.headers.contentType = ContentType('application', 'ipp');
        final body = encodeGetAttributes('ipp://$host:$port$path');
        req.contentLength = body.length;
        req.add(body);
        final res = await req.close();
        final bytes = await res.fold<BytesBuilder>(BytesBuilder(), (b, d) => b..add(d)).then((b) => b.takeBytes());
        if (res.statusCode != 200) return null;
        final parsed = parse(bytes);
        if (parsed == null || parsed.status > 0xFF) return null;
        final a = parsed.attributes;
        return IppStatus(
          host: host,
          path: path,
          model: (a['printer-make-and-model']?.firstOrNull ?? a['printer-info']?.firstOrNull) as String?,
          state: a['printer-state']?.firstOrNull as int?,
          reasons: [
            for (final r in a['printer-state-reasons'] ?? const [])
              if (r is String && r != 'none') r,
          ],
        );
      }().timeout(timeout);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// IPP printers (port 631 open and answering IPP) on the iPad's local /24 networks.
  static Future<List<IppStatus>> scan({
    Duration connectTimeout = const Duration(milliseconds: 900),
    int parallel = 48,
  }) async {
    final own = <String>{};
    final hosts = <String>[];
    for (final iface in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
      for (final a in iface.addresses) {
        final ip = a.address;
        // Loopback, link-local and the cellular / VPN tunnels have no printers.
        if (a.isLoopback || ip.startsWith('169.254.') || !_isPrivate(ip)) continue;
        if (iface.name.startsWith('pdp_ip') || iface.name.startsWith('utun')) continue;
        own.add(ip);
        final prefix = ip.substring(0, ip.lastIndexOf('.') + 1);
        for (var i = 1; i < 255; i++) {
          final h = '$prefix$i';
          if (!hosts.contains(h)) hosts.add(h);
        }
      }
    }
    hosts.removeWhere(own.contains);

    final open = <String>[];
    var next = 0;
    Future<void> worker() async {
      while (next < hosts.length) {
        final h = hosts[next++];
        try {
          final s = await Socket.connect(h, port, timeout: connectTimeout);
          s.destroy();
          open.add(h);
        } catch (_) {}
      }
    }

    await Future.wait([for (var i = 0; i < parallel; i++) worker()]);
    final found = await Future.wait(open.map((h) => find(h)));
    final list = found.nonNulls.toList()..sort((a, b) => _ipKey(a.host).compareTo(_ipKey(b.host)));
    return list;
  }

  static bool _isPrivate(String ip) {
    final p = ip.split('.').map(int.parse).toList();
    return p[0] == 10 || (p[0] == 172 && p[1] >= 16 && p[1] <= 31) || (p[0] == 192 && p[1] == 168);
  }

  static int _ipKey(String ip) => ip.split('.').fold(0, (v, p) => v * 256 + int.parse(p));

  // ---- printer-state-reasons ----

  static String _base(String reason) => reason.replaceFirst(RegExp(r'-(error|warning|report)$'), '');

  static bool _isError(String reason) => !reason.endsWith('-warning') && !reason.endsWith('-report');

  static const _blocking = {
    'media-empty',
    'media-needed',
    'marker-supply-empty',
    'media-jam',
    'cover-open',
    'door-open',
    'input-tray-missing',
    'marker-supply-missing',
  };

  /// Whether [reason] stops printing (an error-level reason from [_blocking]).
  static bool isBlocking(String reason) => _isError(reason) && _blocking.contains(_base(reason));

  /// Vietnamese text for a printer-state-reasons keyword; null for ones staff need not see.
  static String? reasonText(String reason) {
    if (reason.endsWith('-report')) return null;
    return switch (_base(reason)) {
      'none' => null,
      'media-empty' || 'media-needed' => 'Hết giấy',
      'media-low' => 'Sắp hết giấy',
      'marker-supply-empty' => 'Hết mực',
      'marker-supply-low' => 'Sắp hết mực',
      'marker-supply-missing' => 'Chưa lắp hộp mực',
      'media-jam' => 'Kẹt giấy',
      'cover-open' || 'door-open' => 'Nắp máy đang mở',
      'input-tray-missing' => 'Chưa lắp khay giấy',
      'paused' => 'Máy in đang tạm dừng',
      'offline' => 'Máy in offline',
      'moving-to-paused' || 'other' || 'cups-waiting-for-job-completed' => null,
      final other => other,
    };
  }

  // ---- wire format (RFC 8010) ----

  static Uint8List encodeGetAttributes(String printerUri, {int requestId = 1}) {
    final b = BytesBuilder();
    void u16(int v) => b.add([v >> 8 & 0xFF, v & 0xFF]);
    void attr(int tag, String name, String value) {
      final n = utf8.encode(name);
      final v = utf8.encode(value);
      b.addByte(tag);
      u16(n.length);
      b.add(n);
      u16(v.length);
      b.add(v);
    }

    b.add([0x01, 0x01]); // IPP/1.1: every AirPrint printer takes it
    u16(0x000B); // Get-Printer-Attributes
    b.add([requestId >> 24 & 0xFF, requestId >> 16 & 0xFF, requestId >> 8 & 0xFF, requestId & 0xFF]);
    b.addByte(0x01); // operation-attributes-tag
    attr(0x47, 'attributes-charset', 'utf-8');
    attr(0x48, 'attributes-natural-language', 'en');
    attr(0x45, 'printer-uri', printerUri);
    const wanted = ['printer-make-and-model', 'printer-info', 'printer-state', 'printer-state-reasons'];
    for (var i = 0; i < wanted.length; i++) {
      attr(0x44, i == 0 ? 'requested-attributes' : '', wanted[i]);
    }
    b.addByte(0x03); // end-of-attributes-tag
    return b.takeBytes();
  }

  /// (status-code, attributes) of an IPP response; null when it is not one.
  static ({int status, Map<String, List<Object>> attributes})? parse(List<int> data) {
    if (data.length < 9) return null;
    final bd = ByteData.sublistView(Uint8List.fromList(data));
    final status = bd.getUint16(2);
    final attrs = <String, List<Object>>{};
    var i = 8;
    String? last;
    try {
      while (i < data.length) {
        final tag = data[i++];
        if (tag == 0x03) break;
        if (tag < 0x10) continue; // a group delimiter
        final nl = bd.getUint16(i);
        i += 2;
        final name = utf8.decode(data.sublist(i, i + nl), allowMalformed: true);
        i += nl;
        final vl = bd.getUint16(i);
        i += 2;
        final raw = data.sublist(i, i + vl);
        i += vl;
        final Object value = switch (tag) {
          0x21 || 0x23 when vl == 4 => ByteData.sublistView(Uint8List.fromList(raw)).getInt32(0),
          0x22 when vl == 1 => raw[0] != 0,
          >= 0x30 && <= 0x4F => utf8.decode(raw, allowMalformed: true),
          _ => raw,
        };
        if (name.isNotEmpty) last = name;
        if (last == null) continue;
        // Only the first group's value of a name is kept for printers listing it twice.
        if (name.isNotEmpty && attrs.containsKey(name)) {
          last = null;
          continue;
        }
        (attrs[last] ??= []).add(value);
      }
    } on RangeError {
      return attrs.isEmpty ? null : (status: status, attributes: attrs);
    }
    return (status: status, attributes: attrs);
  }
}
