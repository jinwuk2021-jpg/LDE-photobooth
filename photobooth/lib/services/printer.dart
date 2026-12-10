import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'ipp.dart';
import 'settings.dart';

/// Native side: ios/Runner/BoothPrinter.swift (UIPrinterPickerController, UIPrintInteractionController).
abstract final class PrinterChannel {
  static const _ch = MethodChannel('booth/printer');

  /// Shows the system printer picker once; (url, name) of the chosen printer.
  static Future<(String, String)?> pick() async {
    final r = await _ch.invokeMapMethod<String, String>('pick');
    if (r == null) return null;
    return (r['url']!, r['name'] ?? r['url']!);
  }

  /// Prints the image at [path] on [url] without any dialog. Null when done, else the error.
  /// [fill]: cover the whole sheet (borderless) instead of fitting the printable area (only
  /// honoured when the sheet has the card's shape). [paper]: the paper asked of the printer.
  static Future<String?> printFile(
    String url,
    String path, {
    bool fill = true,
    PrintPaper paper = PrintPaper.postcard,
    bool direct = false,
  }) async {
    try {
      return await _ch.invokeMethod<String>('print', {
        'url': url,
        'path': path,
        'fill': fill,
        'paperW': paper.widthMm,
        'paperH': paper.heightMm,
        'direct': direct,
      });
    } on PlatformException catch (e) {
      return e.message ?? e.code;
    }
  }

  /// Whether the printer answers on the network (for the staff badge).
  static Future<bool> reachable(String url) async =>
      await _ch.invokeMethod<bool>('reachable', {'url': url}).catchError((_) => false) ?? false;
}

enum JobStatus { waiting, printing, done, failed }

class PrintJob {
  PrintJob({
    required this.path,
    required this.created,
    this.status = JobStatus.waiting,
    this.error,
    this.attempts = 0,
    DateTime? queuedAt,
  }) : queuedAt = queuedAt ?? created;

  factory PrintJob.fromJson(Map<String, Object?> j) => PrintJob(
    path: j['path']! as String,
    created: DateTime.parse(j['created']! as String),
    // A job cut off by a relaunch while printing is not known to be done: shown as failed.
    status: switch (j['status']) {
      'done' => JobStatus.done,
      'waiting' => JobStatus.waiting,
      _ => JobStatus.failed,
    },
    error: j['error'] as String?,
    attempts: (j['attempts'] as num?)?.toInt() ?? 0,
    queuedAt: DateTime.tryParse(j['queued'] as String? ?? ''),
  );

  /// The print JPEG, relative to the documents directory (`Booth/<day>/<time>/print.jpg`).
  final String path;
  final DateTime created;
  JobStatus status;

  /// Why it failed, or (while waiting) why it has not gone yet.
  String? error;

  /// Times it was handed to the printer.
  int attempts;

  /// When it was last put in the queue (added, or "In lại"): a job left waiting longer than
  /// [PrintQueue.maxWait] is not printed by itself any more.
  DateTime queuedAt;

  /// Handed to iOS / back from it (in memory: "Lịch sử in" shows how long a print took to send).
  DateTime? sentAt;
  DateTime? doneAt;

  /// From handing the file to iOS to the printer taking it (null until it is done).
  Duration? get sendTime => sentAt == null || doneAt == null ? null : doneAt!.difference(sentAt!);

  Map<String, Object?> toJson() => {
    'path': path,
    'created': created.toIso8601String(),
    'status': status.name,
    'error': error,
    'attempts': attempts,
    'queued': queuedAt.toIso8601String(),
  };
}

/// Sends prints one by one: the next job goes only after the previous one's completion handler ran.
///
/// AirPrint keeps no open connection: each job finds the printer again by its saved URL: the
/// Bonjour name when picked from the list (looked up again on every job, flaky on a phone hotspot),
/// or `ipp://<IP>/…` when saved by IP (no lookup; with a fixed IP on a travel router, the steady
/// choice). A printer saved by IP is also asked over IPP ([Ipp]) for paper / ink / jam.
/// What goes wrong is the printer being asleep, off or off the network at that moment, so:
/// - a watchdog asks the printer every [offlineEvery] while it does not answer (every
///   [onlineEvery] while it does), from launch on, and again when the app comes back to the front;
/// - jobs go one at a time, in the order they came; each is sent only if the printer answers;
/// - nothing is ever retried by itself: a job that fails (printer not answering, iOS error,
///   no answer in 3 min) stops as an error with the reason, and the queue goes on with the
///   next job. Staff resend it by hand ("In lại" / "Thử lại lỗi"), after checking the tray:
///   iOS sometimes reports an error for a sheet that still came out;
/// - a job left waiting longer than [maxWait] (e.g. queued before a relaunch) is not sent by
///   itself either.
class PrintQueue extends ChangeNotifier {
  PrintQueue(
    this._prefs,
    this._settings,
    this.docs, {
    Future<bool> Function(String url)? reachable,
    Future<IppStatus?> Function(String url)? status,
    Future<List<IppStatus>> Function()? scan,
    Future<String?> Function(String url, String path, bool fill)? send,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now,
       _reachable = reachable ?? PrinterChannel.reachable,
       // Tests that only fake [reachable] keep away from the network.
       _status = status ?? (reachable == null ? Ipp.statusOf : null),
       _scan = scan ?? (reachable == null ? Ipp.scan : null),
       // A named parameter cannot be a private initializing formal.
       // ignore: prefer_initializing_formals
       _send = send;

  final SharedPreferences _prefs;
  final Directory docs;

  /// The clock (tests move it).
  final DateTime Function() _now;
  final BoothSettings _settings;
  final Future<bool> Function(String url) _reachable;

  /// Asks a printer saved by IP over IPP (state, paper, ink); null = only [_reachable] is used.
  final Future<IppStatus?> Function(String url)? _status;

  /// Looks for printers on the network, to follow a printer saved by IP to its new address;
  /// null = never (tests that only fake [reachable]).
  final Future<List<IppStatus>> Function()? _scan;
  DateTime? _lastScan;

  /// Gap between two network scans while a printer saved by IP stays silent.
  static const scanEvery = Duration(minutes: 1);

  /// Tests send through this; null = the real printer ([_toPrinter]).
  final Future<String?> Function(String url, String path, bool fill)? _send;

  /// A postcard goes straight over IPP with the sheet fixed (100 × 148, borderless, fill):
  /// AirPrint picked the SELPHY's bordered postcard now and then, and the card came out shrunk
  /// with white edges. This holds for a printer saved by IP and for one picked from the AirPrint
  /// list (`ipps://CP1500….local.:443/…`, looked up to its IP). Anything else, or a name that does
  /// not resolve, goes through AirPrint.
  Future<String?> _toPrinter(String url, String path, bool fill) async {
    if (_settings.printPaper == PrintPaper.postcard) {
      final direct = await Ipp.plainUrl(url);
      if (direct != null) return Ipp.printPostcard(direct, await File(path).readAsBytes());
    }
    return PrinterChannel.printFile(
      url,
      path,
      fill: fill,
      paper: _settings.printPaper,
      direct: _settings.printFast && _settings.printPaper == PrintPaper.postcard,
    );
  }

  /// The newest finished job's send time (Settings → Máy in shows it).
  Duration? get lastSendTime => _jobs.reversed.map((j) => j.sendTime).nonNulls.firstOrNull;
  final List<PrintJob> _jobs = [];
  bool _busy = false;
  Timer? _watchdog;
  AppLifecycleListener? _lifecycle;

  static const offlineEvery = Duration(seconds: 15);
  static const onlineEvery = Duration(seconds: 60);

  /// Longest a job waits for an absent printer and still prints by itself.
  static const maxWait = Duration(minutes: 15);
  static const tooLate = 'Chưa in: máy in vắng quá 15 phút. Bấm In lại nếu vẫn cần';
  static const contactTimeout = Duration(seconds: 12);
  static const printTimeout = Duration(minutes: 3);
  static const _timeoutError = 'Máy in không phản hồi sau 3 phút';
  static const notConnected = 'Không kết nối được máy in. Bật máy in rồi bấm In lại';

  /// Last result: null = not asked yet, true = answers / last job ok, false = unreachable or last job failed.
  bool? printerOk;

  /// When the printer last answered (admin shows it).
  DateTime? lastSeen;

  /// How long the printer took to answer the last time it did.
  Duration? lastLatency;

  /// What the printer reports as wrong ("Hết giấy", "Kẹt giấy"…), when saved by IP; null = nothing.
  String? printerNote;

  /// The printer's own name (printer-make-and-model), when saved by IP and it answered.
  String? printerModel;

  /// [printerNote] stops any sheet from coming out: jobs are not sent while it lasts.
  bool printerBlocked = false;

  /// Newest first, the last 50.
  List<PrintJob> get jobs => _jobs.reversed.toList();
  int get failedCount => _jobs.where((j) => j.status == JobStatus.failed).length;
  int get waitingCount => _jobs.where((j) => j.status == JobStatus.waiting).length;

  void load() {
    try {
      final list = jsonDecode(_prefs.getString('printJobs') ?? '[]') as List;
      _jobs.addAll(list.map((e) => PrintJob.fromJson((e as Map).cast<String, Object?>())));
    } catch (_) {}
    dropMissing();
    _pump();
  }

  /// Forgets the jobs whose picture is gone (a deleted session, a cleaned-up test): they can never
  /// print, and they showed as errors in "Lịch sử in" with no session to go with them.
  void dropMissing() {
    final before = _jobs.length;
    _jobs.removeWhere((j) => j.status != JobStatus.printing && !File(p.join(docs.path, j.path)).existsSync());
    if (_jobs.length != before) _save();
  }

  /// Starts the watchdog (and re-checks when the iPad wakes the app). Called once from main().
  void start({bool watchLifecycle = true}) {
    if (watchLifecycle) _lifecycle ??= AppLifecycleListener(onResume: () => check());
    _tick();
  }

  void _tick() {
    _watchdog?.cancel();
    unawaited(
      check().whenComplete(() {
        _watchdog = Timer(printerOk == true ? onlineEvery : offlineEvery, _tick);
      }),
    );
  }

  @override
  void dispose() {
    _watchdog?.cancel();
    _lifecycle?.dispose();
    super.dispose();
  }

  /// Queues [absolutePath]; the job is returned so a screen can follow it ("In thêm 1 tấm").
  PrintJob add(String absolutePath) {
    final job = PrintJob(
      path: p.relative(absolutePath, from: docs.path),
      created: _now(),
    );
    _jobs.add(job);
    _save();
    _pump();
    return job;
  }

  /// Printing was switched on (or a printer picked): send what is waiting.
  void resume() => _pump();

  /// "In lại" in admin: sends it again now.
  void retry(PrintJob job) {
    job
      ..status = JobStatus.waiting
      ..error = null
      ..queuedAt = _now();
    _save();
    _pump();
  }

  /// Asks the printer whether it is there; sends waiting jobs when it is.
  Future<void> check() async {
    if (!_settings.printing) return;
    final url = _settings.printerUrl;
    if (url == null || _busy) return;
    var answers = await _ask(url);
    if (!answers) answers = await _follow(url);
    if (answers) lastSeen = DateTime.now();
    final ok = answers && !printerBlocked;
    if (ok != printerOk) {
      printerOk = ok;
      notifyListeners();
    }
    if (ok) await _pump();
  }

  /// A printer saved by IP that went silent may only have a new address (another Wi-Fi, the router
  /// handed out a new IP). Scans the network (at most every [scanEvery]) and, when the same printer
  /// (same model, or the only printer there) answers elsewhere, saves its new address.
  Future<bool> _follow(String url) async {
    final scan = _scan;
    if (scan == null || !Ipp.isDirect(url)) return false;
    final now = _now();
    if (_lastScan != null && now.difference(_lastScan!) < scanEvery) return false;
    _lastScan = now;
    final found = await scan().catchError((_) => <IppStatus>[]);
    final model = printerModel;
    final same = model == null ? found : found.where((s) => s.model == model).toList();
    if (same.length != 1 || same.single.url == url) return false;
    final st = same.single;
    await _settings.setPrinter(st.url, st.model == null ? 'Máy in ${st.host}' : '${st.model} · ${st.host}');
    _note(st);
    return true;
  }

  /// Whether the printer answers. A printer saved by IP is asked over IPP, which also says whether
  /// it can print right now ([printerNote], [printerBlocked]); one saved by its Bonjour name only
  /// gets a connection test.
  Future<bool> _ask(String url) async {
    final sw = Stopwatch()..start();
    final status = _status;
    bool ok;
    if (status != null && Ipp.isDirect(url)) {
      final st = await status(url)
          .then<IppStatus?>((v) => v)
          .timeout(contactTimeout, onTimeout: () => null)
          .catchError((_) => null);
      // Some printers keep IPP closed while the port answers: the connection test still counts.
      ok = st != null || await _reachable(url).timeout(contactTimeout, onTimeout: () => false).catchError((_) => false);
      _note(st);
    } else {
      ok = await _reachable(url)
          .then<bool>((v) => v)
          .timeout(contactTimeout, onTimeout: () => false)
          .catchError((_) => false);
      _note(null);
    }
    if (ok) lastLatency = sw.elapsed;
    return ok;
  }

  void _note(IppStatus? st) {
    final note = st?.problem;
    final blocked = st?.blocking ?? false;
    final model = st?.model ?? printerModel;
    if (note == printerNote && blocked == printerBlocked && model == printerModel) return;
    printerNote = note;
    printerBlocked = blocked;
    printerModel = model;
    notifyListeners();
  }

  /// Every failed job goes again ("Thử lại lỗi").
  void retryFailed() {
    for (final j in _jobs.where((j) => j.status == JobStatus.failed).toList()) {
      j
        ..status = JobStatus.waiting
        ..error = null
        ..queuedAt = _now();
    }
    _save();
    _pump();
  }

  /// The printer was forgotten: nothing is known about it any more.
  void forget() {
    printerOk = null;
    lastSeen = null;
    lastLatency = null;
    printerNote = null;
    printerModel = null;
    printerBlocked = false;
    notifyListeners();
  }

  void _save() {
    while (_jobs.length > 50) {
      _jobs.removeAt(0);
    }
    _prefs.setString('printJobs', jsonEncode([for (final j in _jobs) j.toJson()]));
    notifyListeners();
  }

  Future<void> _pump() async {
    if (_busy || !_settings.printing) return;
    // Waited too long for the printer: not printed by itself (shown, "In lại" sends it).
    var expired = false;
    for (final j in _jobs.where((j) => j.status == JobStatus.waiting)) {
      if (_now().difference(j.queuedAt) > maxWait) {
        j
          ..status = JobStatus.failed
          ..error = tooLate;
        expired = true;
      }
    }
    if (expired) _save();
    final job = _jobs.where((j) => j.status == JobStatus.waiting).firstOrNull;
    if (job == null) return;
    final url = _settings.printerUrl;
    final file = p.join(docs.path, job.path);
    _busy = true;
    String? error;
    if (url == null) {
      error = 'Chưa chọn máy in';
    } else if (!File(file).existsSync()) {
      // Gone for good: dropped, not shown as an error that no retry can fix.
      _jobs.remove(job);
      _busy = false;
      _save();
      unawaited(_pump());
      return;
    } else if (!await _ask(url)) {
      // Asleep / off / off the hotspot: this job stops here as an error (staff resend it with
      // "In lại" once the printer is back); the queue goes on with the next one.
      error = notConnected;
      printerOk = false;
    } else if (printerBlocked) {
      // Out of paper / ink, jammed, cover open: nothing is sent (it would only hang until the
      // timeout). Nothing has left the iPad either, so the job keeps waiting and the watchdog
      // sends it once the printer is fixed ([maxWait] still applies).
      job.error = 'Đang chờ: ${printerNote ?? 'máy in báo lỗi'}. Xử lý xong sẽ tự in';
      printerOk = false;
      lastSeen = DateTime.now();
      _busy = false;
      _save();
      return;
    } else {
      lastSeen = DateTime.now();
      job
        ..status = JobStatus.printing
        ..error = null
        ..sentAt = _now()
        ..doneAt = null;
      _save();
      // A printer that never answers (out of paper, switched off mid-job) must not stop the queue,
      // and nothing thrown may leave the job stuck on "printing".
      try {
        // Always borderless: the card covers a sheet of its own shape (postcard), else fits inside.
        error = await (_send ?? _toPrinter)(
          url,
          file,
          true,
        ).then<String?>((v) => v).timeout(printTimeout, onTimeout: () => _timeoutError);
      } catch (e) {
        error = '$e';
      }
      job.attempts++;
    }
    // Never resent by itself: a sheet iOS calls failed may still have come out.
    job
      ..status = error == null ? JobStatus.done : JobStatus.failed
      ..error = error
      ..doneAt = job.sentAt == null ? null : _now();
    printerOk = error == null;
    _busy = false;
    _save();
    _pump();
  }
}
