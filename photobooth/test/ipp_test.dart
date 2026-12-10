import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photobooth/services/ipp.dart';
import 'package:photobooth/services/printer.dart';
import 'package:photobooth/services/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// An IPP response as a printer sends it: version, status, request id, one printer group.
Uint8List response(List<(int tag, String name, Object value)> attrs, {int status = 0}) {
  final b = BytesBuilder();
  void u16(int v) => b.add([v >> 8 & 0xFF, v & 0xFF]);
  b.add([1, 1]);
  u16(status);
  b.add([0, 0, 0, 1]);
  b.addByte(0x01);
  for (final (tag, n, v) in [(0x47, 'attributes-charset', 'utf-8')]) {
    b.addByte(tag);
    u16(n.length);
    b.add(utf8.encode(n));
    u16(v.length);
    b.add(utf8.encode(v));
  }
  b.addByte(0x04); // printer-attributes-tag
  for (final (tag, name, value) in attrs) {
    b.addByte(tag);
    u16(name.length);
    b.add(utf8.encode(name));
    if (value is int) {
      u16(4);
      b.add([value >> 24 & 0xFF, value >> 16 & 0xFF, value >> 8 & 0xFF, value & 0xFF]);
    } else {
      final v = utf8.encode(value as String);
      u16(v.length);
      b.add(v);
    }
  }
  b.addByte(0x03);
  return b.takeBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('wire format', () {
    test('Get-Printer-Attributes request', () {
      final r = Ipp.encodeGetAttributes('ipp://192.168.8.50:631/ipp/print', requestId: 7);
      expect(r.sublist(0, 8), [1, 1, 0, 0x0B, 0, 0, 0, 7]);
      expect(r.last, 0x03);
      final text = latin1.decode(r);
      expect(text, contains('ipp://192.168.8.50:631/ipp/print'));
      expect(text, contains('printer-state-reasons'));
      // What the request asks for reads back as attributes of one operation group.
      final back = Ipp.parse(r)!;
      expect(back.attributes['printer-uri'], ['ipp://192.168.8.50:631/ipp/print']);
      expect(back.attributes['requested-attributes'], hasLength(4));
    });

    test('a printer answer: model, state, every reason', () {
      final parsed = Ipp.parse(
        response([
          (0x41, 'printer-make-and-model', 'Canon SELPHY CP1500'),
          (0x23, 'printer-state', 5),
          (0x44, 'printer-state-reasons', 'media-empty-error'),
          (0x44, '', 'marker-supply-low-warning'),
        ]),
      )!;
      expect(parsed.status, 0);
      expect(parsed.attributes['printer-make-and-model'], ['Canon SELPHY CP1500']);
      expect(parsed.attributes['printer-state'], [5]);
      expect(parsed.attributes['printer-state-reasons'], ['media-empty-error', 'marker-supply-low-warning']);
    });

    test('garbage or a cut-off answer does not throw', () {
      expect(Ipp.parse([1, 2, 3]), isNull);
      final full = response([(0x41, 'printer-make-and-model', 'Canon SELPHY CP1500')]);
      expect(() => Ipp.parse(full.sublist(0, full.length - 6)), returnsNormally);
    });
  });

  test('reasons: text for staff, only errors block', () {
    IppStatus st(List<String> r, {int state = 3}) => IppStatus(host: 'h', path: '/ipp/print', state: state, reasons: r);
    expect(st([]).problem, isNull);
    expect(st(['none']).problem, isNull);
    expect(st(['media-empty-error']).problem, 'Hết giấy');
    expect(st(['media-empty-error']).blocking, isTrue);
    expect(st(['media-needed']).blocking, isTrue);
    expect(st(['marker-supply-low-warning']).problem, 'Sắp hết mực');
    expect(st(['marker-supply-low-warning']).blocking, isFalse);
    expect(st(['media-empty-report']).blocking, isFalse);
    expect(st(['media-empty-report']).problem, isNull);
    expect(st(['media-jam', 'cover-open-error']).problem, 'Kẹt giấy, Nắp máy đang mở');
    expect(st([], state: 5).problem, 'Máy in đang dừng');
  });

  test('which URLs are asked over IPP', () {
    expect(Ipp.isDirect('ipp://192.168.8.50/ipp/print'), isTrue);
    expect(Ipp.isDirect('ipp://192.168.8.50:631/ipp/print'), isTrue);
    expect(Ipp.isDirect('ipps://Canon%20SELPHY._ipps._tcp.local./'), isFalse);
    expect(Ipp.isDirect('ipp://300.1.1.1/ipp/print'), isFalse);
    expect(IppStatus(host: '10.0.0.9', path: '/ipp/print').url, 'ipp://10.0.0.9/ipp/print');
  });

  group('queue with a printer saved by IP', () {
    late Directory docs;
    late SharedPreferences prefs;
    late BoothSettings settings;

    setUp(() async {
      docs = Directory.systemTemp.createTempSync('ipp');
      SharedPreferences.setMockInitialValues({'printerUrl': 'ipp://192.168.8.50/ipp/print', 'printerName': 'SELPHY'});
      prefs = await SharedPreferences.getInstance();
      settings = BoothSettings(prefs);
    });
    tearDown(() => docs.deleteSync(recursive: true));

    String card(String name) => (File('${docs.path}/$name')..writeAsBytesSync([1])).path;

    test('out of paper: nothing is sent, the job waits and prints by itself once paper is in', () {
      fakeAsync((async) {
        var reasons = ['media-empty-error'];
        final sent = <String>[];
        final q = PrintQueue(
          prefs,
          settings,
          docs,
          reachable: (_) async => true,
          status: (url) async => IppStatus(
            host: '192.168.8.50',
            path: '/ipp/print',
            model: 'Canon SELPHY CP1500',
            state: 3,
            reasons: reasons,
          ),
          send: (_, path, _) async {
            sent.add(path.split('/').last);
            return null;
          },
        )..start(watchLifecycle: false);
        async.flushMicrotasks();
        expect(q.printerOk, isFalse);
        expect(q.printerBlocked, isTrue);
        expect(q.printerNote, 'Hết giấy');
        expect(q.printerModel, 'Canon SELPHY CP1500');

        q.add(card('a.jpg'));
        async.flushMicrotasks();
        expect(sent, isEmpty);
        expect(q.jobs.single.status, JobStatus.waiting);
        expect(q.jobs.single.error, contains('Hết giấy'));

        reasons = [];
        async.elapse(PrintQueue.offlineEvery);
        expect(sent, ['a.jpg']);
        expect(q.jobs.single.status, JobStatus.done);
        expect(q.jobs.single.error, isNull);
        expect(q.printerOk, isTrue);
        expect(q.printerNote, isNull);
        q.dispose();
      });
    });

    test('a warning (ink low) is shown but does not stop printing', () {
      fakeAsync((async) {
        final sent = <String>[];
        final q = PrintQueue(
          prefs,
          settings,
          docs,
          reachable: (_) async => true,
          status: (url) async => const IppStatus(
            host: '192.168.8.50',
            path: '/ipp/print',
            state: 3,
            reasons: ['marker-supply-low-warning'],
          ),
          send: (_, path, _) async {
            sent.add(path);
            return null;
          },
        )..start(watchLifecycle: false);
        async.flushMicrotasks();
        q.add(card('a.jpg'));
        async.flushMicrotasks();
        expect(sent, hasLength(1));
        expect(q.printerNote, 'Sắp hết mực');
        expect(q.printerOk, isTrue);
        q.dispose();
      });
    });

    test('IPP silent but the port answers: still counts as reachable', () {
      fakeAsync((async) {
        final sent = <String>[];
        final q = PrintQueue(
          prefs,
          settings,
          docs,
          reachable: (_) async => true,
          status: (url) async => null,
          send: (_, path, _) async {
            sent.add(path);
            return null;
          },
        )..start(watchLifecycle: false);
        async.flushMicrotasks();
        q.add(card('a.jpg'));
        async.flushMicrotasks();
        expect(sent, hasLength(1));
        expect(q.printerOk, isTrue);
        q.dispose();
      });
    });

    test('printer moved to a new IP (another Wi-Fi): found by a scan, saved, the job prints', () {
      fakeAsync((async) {
        final sent = <String>[];
        var scans = 0;
        const moved = IppStatus(host: '192.168.3.15', path: '/ipp/print', model: 'Canon SELPHY CP1500', state: 3);
        final q = PrintQueue(
          prefs,
          settings,
          docs,
          reachable: (url) async => url == moved.url,
          status: (url) async => url == moved.url ? moved : null,
          scan: () async {
            scans++;
            return [moved];
          },
          send: (url, path, _) async {
            sent.add(url);
            return null;
          },
        )..start(watchLifecycle: false);
        async.flushMicrotasks();
        expect(scans, 1);
        expect(settings.printerUrl, moved.url);
        expect(settings.printerName, 'Canon SELPHY CP1500 · 192.168.3.15');
        expect(q.printerOk, isTrue);
        q.add(card('a.jpg'));
        async.flushMicrotasks();
        expect(sent, [moved.url]);
        q.dispose();
      });
    });

    test('printer off: scans at most once a minute, keeps the saved IP; another model is not taken', () {
      fakeAsync((async) {
        var scans = 0;
        final q = PrintQueue(
          prefs,
          settings,
          docs,
          reachable: (_) async => false,
          status: (_) async => null,
          scan: () async {
            scans++;
            return [const IppStatus(host: '192.168.3.20', path: '/ipp/print', model: 'Other Printer')];
          },
          send: (_, _, _) async => null,
          now: () => DateTime(2026, 12, 10).add(async.elapsed),
        )..printerModel = 'Canon SELPHY CP1500';
        q.start(watchLifecycle: false);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 50)); // offline checks every 15 s
        expect(scans, 1);
        async.elapse(const Duration(seconds: 20));
        expect(scans, 2);
        expect(settings.printerUrl, 'ipp://192.168.8.50/ipp/print');
        expect(q.printerOk, isFalse);
        q.dispose();
      });
    });
  });

  test('Print-Job asks for a borderless 100 × 148 postcard, filled', () {
    final b = Ipp.encodePrintJob('ipp://192.168.3.15:631/ipp/print');
    expect(b.sublist(0, 4), [0x02, 0x00, 0x00, 0x02]); // IPP/2.0 Print-Job
    final text = latin1.decode(b);
    for (final s in ['media-col', 'media-size', 'x-dimension', 'y-dimension', 'media-left-margin', 'photographic']) {
      expect(text, contains(s));
    }
    expect(text, contains('print-scaling\x00\x04fill'));
    expect(text, contains('image/jpeg'));
    // x-dimension 10000, y-dimension 14800, then the four margins at 0.
    expect(_ints(b), containsAllInOrder([10000, 14800, 0, 0, 0, 0]));
    expect(b.last, 0x03);
    expect(Ipp.encodePrintJob('ipp://h/ipp/print', validateOnly: true).sublist(2, 4), [0x00, 0x04]);
  });

  test('plainUrl: IP kept, ipps on 443 becomes plain ipp on 631, a Bonjour service name is not looked up', () async {
    expect(await Ipp.plainUrl('ipp://192.168.3.15/ipp/print'), 'ipp://192.168.3.15:631/ipp/print');
    expect(await Ipp.plainUrl('ipps://192.168.3.15:443/ipp/print'), 'ipp://192.168.3.15:631/ipp/print');
    expect(await Ipp.plainUrl('ipps://localhost:443/ipp/print'), 'ipp://127.0.0.1:631/ipp/print');
    expect(await Ipp.plainUrl('ipps://Canon%20SELPHY._ipps._tcp.local./'), isNull);
    expect(await Ipp.plainUrl('http://192.168.3.15/'), isNull);
  });

  group('printPostcard against a local fake printer', () {
    Future<(String?, List<int>, int)> run(List<int> statuses) async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      var calls = 0;
      final first = <int>[];
      server.listen((c) async {
        final got = BytesBuilder();
        await for (final d in c) {
          got.add(d);
          final all = got.toBytes();
          final text = latin1.decode(all);
          final at = text.indexOf('\r\n\r\n');
          if (at < 0) continue;
          final len = int.parse(RegExp(r'Content-Length: (\d+)').firstMatch(text)!.group(1)!);
          if (all.length < at + 4 + len) continue;
          if (calls == 0) first.addAll(all);
          final st = statuses[calls.clamp(0, statuses.length - 1)];
          calls++;
          final body = [0x02, 0x00, st >> 8, st & 0xFF, 0, 0, 0, 1, 0x01, 0x03];
          c.add(
            latin1.encode('HTTP/1.1 200 OK\r\nContent-Type: application/ipp\r\nContent-Length: ${body.length}\r\n\r\n'),
          );
          c.add(body);
          await c.close();
          break;
        }
      });
      final r = await Ipp.printPostcard(
        'ipp://127.0.0.1:${server.port}/ipp/print',
        [0xFF, 0xD8, 0xFF, 0xD9],
        busyRetry: const Duration(milliseconds: 10),
        timeout: const Duration(seconds: 5),
      );
      await server.close();
      return (r, first, calls);
    }

    test('sent in one piece with the JPEG after the IPP header; ok', () async {
      final (r, first, calls) = await run([0x0000]);
      expect(r, isNull);
      expect(calls, 1);
      expect(latin1.decode(first), startsWith('POST /ipp/print HTTP/1.1'));
      expect(first.sublist(first.length - 4), [0xFF, 0xD8, 0xFF, 0xD9]);
    });

    test('printer busy with the sheet before: sent again until it takes it', () async {
      final (r, _, calls) = await run([0x0507, 0x0507, 0x0000]);
      expect(r, isNull);
      expect(calls, 3);
    });

    test('a refusal is reported', () async {
      final (r, _, _) = await run([0x040A]);
      expect(r, contains('0x040a'));
    });

    test('nobody there', () async {
      final r = await Ipp.printPostcard('ipp://127.0.0.1:1/ipp/print', [1], timeout: const Duration(seconds: 2));
      expect(r, isNotNull);
    });
  });

  // The test binding fakes every HttpClient (status 400): this one talks to a real local server.
  test(
    'query against a local fake printer',
    () => HttpOverrides.runWithHttpOverrides(() async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;
      server.listen((req) async {
        final body = await req.fold<BytesBuilder>(BytesBuilder(), (b, d) => b..add(d)).then((b) => b.takeBytes());
        final ok = req.uri.path == '/ipp/print' && body.length > 8 && body[3] == 0x0B;
        req.response
          ..statusCode = ok ? 200 : 404
          ..headers.contentType = ContentType('application', 'ipp');
        if (ok) {
          req.response.add(
            response([
              (0x41, 'printer-make-and-model', 'Canon SELPHY CP1500'),
              (0x23, 'printer-state', 3),
              (0x44, 'printer-state-reasons', 'none'),
            ]),
          );
        }
        await req.response.close();
      });
      final st = await Ipp.query('127.0.0.1', '/ipp/print', port: port);
      expect(st?.model, 'Canon SELPHY CP1500');
      expect(st?.reasons, isEmpty);
      expect(st?.problem, isNull);
      expect(await Ipp.query('127.0.0.1', '/nope', port: port), isNull);
      await server.close(force: true);
      expect(await Ipp.query('127.0.0.1', '/ipp/print', port: port, timeout: const Duration(seconds: 1)), isNull);
    }, _RealHttp()),
  );
}

class _RealHttp extends HttpOverrides {}

/// Every 4-byte integer value (tag 0x21) in an IPP request, in order.
List<int> _ints(List<int> b) {
  final out = <int>[];
  for (var i = 0; i + 9 <= b.length; i++) {
    if (b[i] == 0x21 && b[i + 1] == 0 && b[i + 2] == 0 && b[i + 3] == 0 && b[i + 4] == 4) {
      out.add(b[i + 5] << 24 | b[i + 6] << 16 | b[i + 7] << 8 | b[i + 8]);
      i += 8;
    }
  }
  return out;
}
