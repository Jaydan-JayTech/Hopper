import 'package:path/path.dart' as p;

enum MediaKind { video, raw, jpeg, audio, sidecar }

extension MediaKindText on MediaKind {
  String get label => switch (this) {
        MediaKind.video => 'Video',
        MediaKind.raw => 'RAW photo',
        MediaKind.jpeg => 'JPEG photo',
        MediaKind.audio => 'Audio',
        MediaKind.sidecar => 'Sidecar',
      };
}

/// One file found on a card.
class MediaFile {
  MediaFile({
    required this.path,
    required this.relativePath,
    required this.size,
    required this.modified,
    required this.kind,
  });

  final String path; // full path on the card
  final String relativePath; // path relative to the card root
  final int size;
  final DateTime modified;
  final MediaKind kind;

  bool selected = true;
  bool alreadyCopied = false; // same name + size already at the destination
  String? thumbnailPath; // generated preview image, if any
  String? duration; // "01:18" if ffprobe found it
  double? seconds; // length in seconds, if ffprobe found it
  String? details; // "3840×2160 · 25p · hevc"
  final List<MediaFile> sidecars = []; // e.g. Sony XML files that travel with a clip

  String get name => p.basename(path);
  String get baseName => p.basenameWithoutExtension(path).toUpperCase();
  String get extension => p.extension(path).replaceFirst('.', '').toUpperCase();

  /// A stable fingerprint for "card memory".
  String signature(String volumeName) =>
      '$volumeName|$relativePath|$size|${modified.millisecondsSinceEpoch ~/ 1000}';
}

/// A memory card (or any folder the user picked as a source).
class SourceCard {
  SourceCard({required this.path, required this.volumeName, this.isManualFolder = false});

  final String path;
  final String volumeName;
  final bool isManualFolder;

  String brand = 'Camera';
  String cameraName = 'Camera';

  /// Room mode: "Cam A", "Cam B", "Audio"… (or a name staff/students chose).
  String label = '';
  /// What it is, e.g. "Sony FX30" or "Zoom recorder".
  String model = '';
  /// True if this card was named the same way last time.
  bool remembered = false;
  /// The shoot code this card's footage was copied under (from HOPPER-CODE.txt
  /// on the card, or this computer's memory). Only known to whoever has the card.
  String? hopperCode;
  bool get isAudioOnly => files.isNotEmpty && files.every((f) => f.kind == MediaKind.audio);

  /// Stable-ish identity for remembering names: label of the card + its size.
  String get identity => '$volumeName|${totalBytes ?? 0}';

  /// Folder name inside the shoot, e.g. "Cam A - Sony FX30".
  String get folderName {
    final m = model.isEmpty ? brand : model;
    if (label.isEmpty) return m;
    return m.isEmpty || m == 'Camera' ? label : '$label - $m';
  }
  List<MediaFile> files = []; // selectable files (sidecars hang off their clip)
  bool scanning = true;
  String? scanError;
  int? totalBytes;
  int? freeBytes;
  bool safeToFormat = false; // every file was offloaded and checked before
  DateTime? firstShot;
  DateTime? lastShot;

  int get mediaBytes => files.fold(0, (a, f) => a + f.size);
  int countOf(MediaKind k) => files.where((f) => f.kind == k).length;
}

enum ProjectMode { newProject, existing }

enum FileStatus { waiting, copying, copied, verifying, done, skipped, failed }

/// One file in an offload run, with where it will land.
class CopyJob {
  CopyJob({required this.file, required this.relativeTarget, this.sidecarOf});

  final MediaFile file;
  String relativeTarget; // relative to the project folder (changed only when carrying on)
  final CopyJob? sidecarOf;

  FileStatus status = FileStatus.waiting;
  double progress = 0;
  String? error;
  String? checksum;

  int get size => file.size;
}

enum OffloadPhase { copying, checking, proxies, finished }

/// One line of the after-copy health check.
class HealthItem {
  HealthItem(this.ok, this.title, this.detail);
  final bool ok;
  final String title;
  final String detail;
  Map<String, dynamic> toJson() => {'ok': ok, 'title': title, 'detail': detail};
}

/// What happened, shown on the report screen and written to the PDF / CSV.
class OffloadResult {
  OffloadResult({
    required this.cards,
    required this.projectName,
    required this.destinations,
    required this.jobs,
    required this.started,
    required this.finished,
    required this.verified,
    required this.cancelled,
    this.shootCode,
    this.preset,
    this.course,
    this.pdfPath,
    this.csvPath,
    this.layout = 'organised',
  });

  final List<SourceCard> cards;
  final String projectName;
  final List<String> destinations; // project / shoot folders written to
  final List<CopyJob> jobs;
  final DateTime started;
  final DateTime finished;
  final bool verified;
  final bool cancelled;
  final String? shootCode; // room mode only
  final String? preset;
  final String? course;
  final String layout; // folder layout used (room mode)
  String? pdfPath;
  String? csvPath;
  List<HealthItem> health = [];
  bool healthDone = false;
  bool? feedbackEasy;
  String? recordFile; // stats record written for staff mode

  SourceCard get card => cards.first;
  String get label => shootCode ?? '${card.cameraName} (${card.volumeName})';

  Iterable<CopyJob> get mainJobs => jobs.where((j) => j.sidecarOf == null);
  int get copied => mainJobs.where((j) => j.status == FileStatus.done).length;
  int get skipped => mainJobs.where((j) => j.status == FileStatus.skipped).length;
  int get failed => jobs.where((j) => j.status == FileStatus.failed).length;
  int get bytes => jobs.where((j) => j.status == FileStatus.done).fold(0, (a, j) => a + j.size);
  Duration get took => finished.difference(started);
  /// True when it went to the holding folder because the server was down:
  /// the card must be kept until Hopper has moved it to the server.
  bool held = false;
  bool get safeToFormat => !held && !cancelled && failed == 0 && verified && destinations.isNotEmpty;
}
