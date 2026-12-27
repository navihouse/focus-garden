import 'dart:convert';
import 'hotkey.dart';
import 'note_link.dart';

typedef Json = Map<String, dynamic>;

DateTime utc(String value) => DateTime.parse(value).toUtc();
Json asJson(Object? value) => Map<String, dynamic>.from(value as Map);

/// Manual order breaks ties within the same importance and deadline.
int comparePendingTaskOrder(TaskItem a, TaskItem b) {
  if (a.important != b.important) return a.important ? -1 : 1;
  final first = a.effectiveDeadline, second = b.effectiveDeadline;
  if (first != second) {
    if (first == null) return 1;
    if (second == null) return -1;
    final time = first.compareTo(second);
    if (time != 0) return time;
  }
  final order = a.sortOrder != null || b.sortOrder != null
      ? a.sortOrder == null
          ? 1
          : b.sortOrder == null
              ? -1
              : a.sortOrder!.compareTo(b.sortOrder!)
      : b.modified.compareTo(a.modified);
  return order != 0 ? order : a.id.compareTo(b.id);
}

class SubtaskItem {
  final String id, name;
  final bool completed;
  const SubtaskItem(
      {required this.id, required this.name, this.completed = false});
  Json toJson() => {'id': id, 'name': name, 'completed': completed};
  factory SubtaskItem.fromJson(Json j) {
    if (j['id'] is! String ||
        j['name'] is! String ||
        j['completed'] is! bool ||
        (j['id'] as String).isEmpty ||
        (j['name'] as String).trim().isEmpty ||
        (j['name'] as String).length > 200) {
      throw const FormatException('子任务字段无效');
    }
    return SubtaskItem(id: j['id'], name: j['name'], completed: j['completed']);
  }
}

/// A user-created bucket for tasks. [color] is a `#RRGGBB` string so it
/// survives JSON storage and backups without platform-specific color types.
class TaskGroup {
  static const defaultColor = '#5B8DEF';
  static const palette = <String>[
    '#5B8DEF', // 蓝
    '#3CAF8B', // 绿
    '#E3A13B', // 橙
    '#D9605E', // 红
    '#9A6BD8', // 紫
    '#3FB5C8', // 青
    '#C4719C', // 粉
    '#78899A', // 灰
  ];
  static final idPattern = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final colorPattern = RegExp(r'^#[0-9A-Fa-f]{6}$');
  final String id, name, color;
  const TaskGroup(
      {required this.id, required this.name, this.color = defaultColor});
  Json toJson() => {'id': id, 'name': name, 'color': color};
  factory TaskGroup.fromJson(Json j) {
    if (j['id'] is! String ||
        j['name'] is! String ||
        j['color'] is! String ||
        !idPattern.hasMatch(j['id'] as String) ||
        (j['name'] as String).trim().isEmpty ||
        (j['name'] as String).trim().length > 40 ||
        !colorPattern.hasMatch(j['color'] as String)) {
      throw const FormatException('任务分组字段无效');
    }
    return TaskGroup(
        id: j['id'] as String,
        name: (j['name'] as String).trim(),
        // Normalize case so equal colors compare equal in backups and dialogs.
        color: (j['color'] as String).toUpperCase());
  }
  bool sameAs(TaskGroup other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());
}

class TaskItem {
  final String id, name, category, status;
  final String groupId;
  final int estimate;
  final bool important;
  final DateTime? due;
  final DateTime? dueAt;
  final DateTime modified;
  final DateTime? completedAt;
  final String notes;
  final List<NoteFileLink> noteLinks;
  final int? sortOrder;
  final List<SubtaskItem> subtasks;
  const TaskItem(
      {required this.id,
      required this.name,
      this.category = '',
      this.status = 'todo',
      this.groupId = '',
      this.estimate = 1,
      this.important = false,
      this.due,
      this.dueAt,
      this.notes = '',
      this.noteLinks = const [],
      this.sortOrder,
      this.subtasks = const [],
      this.completedAt,
      required this.modified});
  DateTime get completionTime => completedAt ?? modified;
  DateTime? get effectiveDeadline {
    if (dueAt != null || due == null) return dueAt;
    // Midnight of the following Beijing day, minus one microsecond.
    return DateTime.utc(due!.year, due!.month, due!.day + 1)
        .subtract(const Duration(hours: 8, microseconds: 1));
  }

  Json toJson() => {
        'id': id,
        'name': name,
        'category': category,
        'status': status,
        'groupId': groupId,
        'estimate': estimate,
        'important': important,
        'notes': notes,
        'noteLinks': noteLinks.map((link) => link.toJson()).toList(),
        'sortOrder': sortOrder,
        'subtasks': subtasks.map((s) => s.toJson()).toList(),
        'due': due == null
            ? null
            : '${due!.year}-${due!.month.toString().padLeft(2, '0')}-${due!.day.toString().padLeft(2, '0')}',
        if (dueAt != null) 'dueAt': dueAt!.toUtc().toIso8601String(),
        'modified': modified.toIso8601String(),
        'completedAt': completedAt?.toIso8601String()
      };
  factory TaskItem.fromJson(Json j) {
    if ((j.containsKey('important') && j['important'] is! bool) ||
        (j['notes'] != null && j['notes'] is! String) ||
        (j['subtasks'] != null && j['subtasks'] is! List) ||
        (j['noteLinks'] != null && j['noteLinks'] is! List) ||
        (j['sortOrder'] != null && j['sortOrder'] is! int) ||
        (j['groupId'] != null && j['groupId'] is! String) ||
        (j['dueAt'] != null && j['dueAt'] is! String)) {
      throw const FormatException('任务备注或子任务格式无效');
    }
    final t = TaskItem(
        id: j['id'] as String,
        name: j['name'] as String,
        category: j['category'] as String,
        status: j['status'] as String,
        groupId: j['groupId'] as String? ?? '',
        estimate: j['estimate'] as int,
        important: j['important'] as bool? ?? false,
        notes: j['notes'] as String? ?? '',
        noteLinks: ((j['noteLinks'] as List?) ?? [])
            .map((l) => NoteFileLink.fromJson(asJson(l)))
            .toList(),
        sortOrder: j['sortOrder'] as int?,
        subtasks: ((j['subtasks'] as List?) ?? [])
            .map((s) => SubtaskItem.fromJson(asJson(s)))
            .toList(),
        due: j['due'] == null ? null : DateTime.parse(j['due'] as String),
        dueAt: j['dueAt'] == null ? null : utc(j['dueAt'] as String),
        completedAt:
            j['completedAt'] == null ? null : utc(j['completedAt'] as String),
        modified: utc(j['modified'] as String));
    if (t.id.isEmpty ||
        t.name.trim().isEmpty ||
        t.name.length > 200 ||
        t.category.length > 100 ||
        (t.groupId.isNotEmpty && !TaskGroup.idPattern.hasMatch(t.groupId)) ||
        t.notes.length > 10000 ||
        t.noteLinks.length > 200 ||
        (t.sortOrder != null && t.sortOrder!.abs() > 9007199254740991) ||
        t.subtasks.length > 200 ||
        t.subtasks.map((s) => s.id).toSet().length != t.subtasks.length ||
        t.estimate < 1 ||
        t.estimate > 999 ||
        !['todo', 'doing', 'done'].contains(t.status)) {
      throw const FormatException('任务字段无效');
    }
    if (t.dueAt != null) {
      final civil = t.dueAt!.add(const Duration(hours: 8));
      if (t.due == null ||
          civil.year != t.due!.year ||
          civil.month != t.due!.month ||
          civil.day != t.due!.day) {
        throw const FormatException('截止日期与北京时间不一致');
      }
    }
    var previousEnd = 0;
    for (final link in t.noteLinks) {
      if (link.start < previousEnd ||
          link.end <= link.start ||
          link.end > t.notes.length ||
          noteLinkTarget(link.target) != link.target) {
        throw const FormatException('备注链接越界、重叠或地址无效');
      }
      previousEnd = link.end;
    }
    return t;
  }
  bool sameAs(TaskItem other) =>
      jsonEncode(toJson()) == jsonEncode(other.toJson());
}

class TimeSpan {
  final DateTime start, end;
  const TimeSpan(this.start, this.end);
  int get milliseconds => end.difference(start).inMilliseconds;
  Json toJson() =>
      {'start': start.toIso8601String(), 'end': end.toIso8601String()};
  factory TimeSpan.fromJson(Json j) {
    final s = TimeSpan(utc(j['start'] as String), utc(j['end'] as String));
    if (s.milliseconds < 0) throw const FormatException('时间区间倒置');
    return s;
  }
}

class FocusSession {
  final String id, device, taskName, category, reason;
  final String? taskId;
  final int plannedSeconds;
  final DateTime started, ended;
  final List<TimeSpan> spans, pauses;
  final bool completed, excluded;
  const FocusSession(
      {required this.id,
      required this.device,
      this.taskId,
      this.taskName = '自由专注',
      this.category = '未分类',
      required this.plannedSeconds,
      required this.started,
      required this.ended,
      required this.spans,
      this.pauses = const [],
      this.completed = false,
      this.excluded = false,
      this.reason = 'interrupted'});
  int get milliseconds => spans.fold(0, (sum, s) => sum + s.milliseconds);

  /// Evaluate the entire session before clipping it to a report period.
  /// Pauses and rests are not present in these focus spans.
  bool get isValidFocus => milliseconds >= 60000;
  bool get includedInStatistics => isValidFocus && !excluded;
  bool get countsAsPomodoro => completed && includedInStatistics;
  FocusSession withExcluded(bool value) =>
      FocusSession.fromJson({...toJson(), 'excluded': value});
  Json toJson() => {
        'id': id,
        'device': device,
        'taskId': taskId,
        'taskName': taskName,
        'category': category,
        'plannedSeconds': plannedSeconds,
        'started': started.toIso8601String(),
        'ended': ended.toIso8601String(),
        'spans': spans.map((s) => s.toJson()).toList(),
        'pauses': pauses.map((s) => s.toJson()).toList(),
        'completed': completed,
        'excluded': excluded,
        'reason': reason
      };
  factory FocusSession.fromJson(Json j) {
    final s = FocusSession(
        id: j['id'] as String,
        device: j['device'] as String,
        taskId: j['taskId'] as String?,
        taskName: j['taskName'] as String,
        category: j['category'] as String,
        plannedSeconds: j['plannedSeconds'] as int,
        started: utc(j['started'] as String),
        ended: utc(j['ended'] as String),
        spans: (j['spans'] as List)
            .map((v) => TimeSpan.fromJson(asJson(v)))
            .toList(),
        pauses: (j['pauses'] as List)
            .map((v) => TimeSpan.fromJson(asJson(v)))
            .toList(),
        completed: j['completed'] as bool,
        excluded: j['excluded'] as bool,
        reason: j['reason'] as String);
    if (s.id.isEmpty ||
        s.plannedSeconds < 1 ||
        s.plannedSeconds > 86400 ||
        s.ended.isBefore(s.started) ||
        s.milliseconds > s.plannedSeconds * 1000 ||
        !['completed', 'early', 'interrupted', 'sleep', 'exit']
            .contains(s.reason) ||
        s.completed != (s.reason == 'completed') ||
        (s.completed && s.milliseconds != s.plannedSeconds * 1000)) {
      throw const FormatException('专注记录无效');
    }
    DateTime previous = s.started;
    for (final span in s.spans) {
      if (span.start.isBefore(previous) || span.end.isAfter(s.ended)) {
        throw const FormatException('专注区间重叠或越界');
      }
      previous = span.end;
    }
    previous = s.started;
    for (final pause in s.pauses) {
      if (pause.start.isBefore(previous) || pause.end.isAfter(s.ended)) {
        throw const FormatException('暂停区间重叠或越界');
      }
      for (final span in s.spans) {
        if (pause.start.isBefore(span.end) && span.start.isBefore(pause.end)) {
          throw const FormatException('暂停与专注重叠');
        }
      }
      previous = pause.end;
    }
    return s;
  }
}

/// Edges in the original local copy, relative to its width and height.
typedef WallpaperCrop = ({
  double left,
  double top,
  double right,
  double bottom,
  bool free
});

WallpaperCrop? _readCrop(Object? value) {
  if (value
      case {'left': num l, 'top': num t, 'right': num r, 'bottom': num b}) {
    if (l >= 0 &&
        t >= 0 &&
        r <= 1 &&
        b <= 1 &&
        r - l >= .000001 &&
        b - t >= .000001) {
      return (
        left: l.toDouble(),
        top: t.toDouble(),
        right: r.toDouble(),
        bottom: b.toDouble(),
        free: value['free'] == true
      );
    }
  }
  return null;
}

class Settings {
  static const defaultCardTransparency = .52;
  static const defaultGlassBlur = 15.0;
  static const maxGlassBlur = 30.0;
  static const defaultPinnedTransparency = .20;
  static const maxPinnedTransparency = .70;
  final int focus, shortBreak, longBreak;
  final String theme;
  final String? backgroundPath;
  final WallpaperCrop? backgroundCrop;
  final double backgroundOpacity;
  final double cardTransparency;
  final double glassBlur;
  final double pinnedTransparency;
  final HotkeyBinding musicHotkey, timerHotkey, previousHotkey, nextHotkey;
  Map<String, HotkeyBinding> get hotkeys => {
        'music': musicHotkey,
        'timer': timerHotkey,
        'previous': previousHotkey,
        'next': nextHotkey,
      };
  bool get validHotkeys {
    final bindings = hotkeys.values.toList();
    return bindings.every((b) => b.valid) &&
        {for (final b in bindings) '${b.modifiers}:${b.keyCode}'}.length ==
            bindings.length;
  }

  final Map<String, int> goals;
  const Settings(
      {this.focus = 25,
      this.shortBreak = 5,
      this.longBreak = 15,
      this.theme = 'system',
      this.backgroundPath,
      this.backgroundCrop,
      this.backgroundOpacity = .2,
      this.cardTransparency = defaultCardTransparency,
      this.glassBlur = defaultGlassBlur,
      this.pinnedTransparency = defaultPinnedTransparency,
      this.musicHotkey = HotkeyBinding.musicDefault,
      this.timerHotkey = HotkeyBinding.timerDefault,
      this.previousHotkey = HotkeyBinding.previousDefault,
      this.nextHotkey = HotkeyBinding.nextDefault,
      this.goals = const {}});
  Json toJson() => {
        'focus': focus,
        'shortBreak': shortBreak,
        'longBreak': longBreak,
        'theme': theme,
        'backgroundPath': backgroundPath,
        if (backgroundCrop case final crop? when backgroundPath != null)
          'backgroundCrop': {
            'left': crop.left,
            'top': crop.top,
            'right': crop.right,
            'bottom': crop.bottom,
            'free': crop.free,
          },
        'backgroundOpacity': backgroundOpacity,
        'cardTransparency': cardTransparency,
        'glassBlur': glassBlur,
        'pinnedTransparency': pinnedTransparency,
        'musicHotkey': musicHotkey.toJson(),
        'timerHotkey': timerHotkey.toJson(),
        'previousHotkey': previousHotkey.toJson(),
        'nextHotkey': nextHotkey.toJson(),
        'goals': goals
      };
  factory Settings.fromJson(Json j) => Settings(
      focus: j['focus'] as int,
      shortBreak: j['shortBreak'] as int,
      longBreak: j['longBreak'] as int,
      theme: j['theme'] as String,
      backgroundPath: j['backgroundPath'] as String?,
      backgroundCrop:
          j['backgroundPath'] == null ? null : _readCrop(j['backgroundCrop']),
      backgroundOpacity: ((j['backgroundOpacity'] as num?)?.toDouble() ?? .2)
          .clamp(.05, 1.0)
          .toDouble(),
      // Settings from before the wallpaper slider used 65% transparency.
      cardTransparency: _boundedSetting(j['cardTransparency'], 1, .65),
      glassBlur:
          _boundedSetting(j['glassBlur'], maxGlassBlur, defaultGlassBlur),
      pinnedTransparency: j['pinnedTransparency'] is num &&
              (j['pinnedTransparency'] as num).isFinite
          ? (j['pinnedTransparency'] as num)
              .clamp(0, maxPinnedTransparency)
              .toDouble()
          : defaultPinnedTransparency,
      musicHotkey:
          HotkeyBinding.fromJson(j['musicHotkey'], HotkeyBinding.musicDefault),
      timerHotkey:
          HotkeyBinding.fromJson(j['timerHotkey'], HotkeyBinding.timerDefault),
      previousHotkey: HotkeyBinding.fromJson(
          j['previousHotkey'], HotkeyBinding.previousDefault),
      nextHotkey:
          HotkeyBinding.fromJson(j['nextHotkey'], HotkeyBinding.nextDefault),
      goals: Map<String, int>.from(j['goals'] as Map));

  static double _boundedSetting(Object? value, double max, double fallback) =>
      value is num && value.isFinite
          ? value.clamp(0, max).toDouble()
          : fallback;
}
