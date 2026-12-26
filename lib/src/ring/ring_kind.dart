/// The rings Vyana works with, and what each of them can do.
///
/// One place, so a name or a capability changes here and nowhere else.
library;

enum RingKind {
  /// Has ECG, and streams heart rate through a practice.
  prana('prana', 'PRANA'),

  /// Has a mic and no ECG, and takes heart rate as repeated readings.
  svara('svara', 'SVARA');

  const RingKind(this.id, this.modelName);

  /// What is stored. Never shown, and never renamed once shipped.
  final String id;

  /// What people are shown.
  final String modelName;

  /// "PRANA ring", the name of a ring nobody has named.
  String get ringName => '$modelName ring';

  /// "PRANA and SVARA", for a screen that is about any of them.
  static final String allNames =
      RingKind.values.map((kind) => kind.modelName).join(' and ');

  /// Reads a stored kind. Rings saved before v1.2.0 have none, and every one
  /// of those is a PRANA.
  static RingKind fromId(Object? id) {
    for (final kind in RingKind.values) {
      if (kind.id == id) return kind;
    }
    return RingKind.prana;
  }

  /// The ring streams heart rate through a practice, so its last value is a
  /// live one. Without this each reading is saved once, with its own time.
  bool get streamsHeartRate => this == RingKind.prana;

  /// The ring can take an ECG.
  bool get hasEcg => this == RingKind.prana;

  /// The ring stores the name it is given. Without this the name is kept in
  /// the app, and what the ring broadcasts is its maker's name for it.
  bool get storesName => this == RingKind.prana;

  /// The ring can be told to erase its history.
  bool get canEraseHistory => this == RingKind.prana;

  /// The shortest interval the ring can measure on its own at, in minutes.
  int get monitoringMinMinutes => this == RingKind.prana ? 1 : 5;
}
