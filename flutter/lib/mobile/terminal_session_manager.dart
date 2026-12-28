import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Key used by the remote terminal service for persistent session reports.
const String kPersistentTerminalSessionsKey = 'persistent_sessions';

String defaultTerminalSessionLabel(int terminalId) => 'Terminal #$terminalId';

@immutable
class TerminalSession {
  const TerminalSession({
    required this.terminalId,
    required this.label,
  }) : assert(terminalId >= 0);

  final int terminalId;
  final String label;

  TerminalSession copyWith({String? label}) => TerminalSession(
        terminalId: terminalId,
        label: label ?? this.label,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TerminalSession &&
          other.terminalId == terminalId &&
          other.label == label;

  @override
  int get hashCode => Object.hash(terminalId, label);

  @override
  String toString() =>
      'TerminalSession(terminalId: $terminalId, label: $label)';
}

typedef TerminalSessionLabelBuilder = String Function(int terminalId);
typedef TerminalSessionCloseCallback = FutureOr<void> Function(
  TerminalSession session,
  bool closeRemote,
);
typedef TerminalSessionReconnectCallback = FutureOr<void> Function(
  TerminalSession session,
);

/// Parse persistent terminal session ids from the raw event payload.
///
/// Accepts an iterable of ints/numeric strings, a JSON encoded list, or a map
/// containing [kPersistentTerminalSessionsKey]. Results are unique, sorted and
/// limited to non-negative ids.
List<int> parsePersistentTerminalSessionIds(dynamic raw) {
  if (raw == null) return const [];
  dynamic decoded = raw;
  if (raw is String) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return const [];
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return const [];
    }
  }
  if (decoded is Map) {
    decoded = decoded[kPersistentTerminalSessionsKey] ??
        decoded['terminal_ids'] ??
        decoded['ids'];
  }
  if (decoded is! Iterable) return const [];
  final ids = <int>{};
  for (final value in decoded) {
    final id = _parseTerminalSessionId(value);
    if (id != null) ids.add(id);
  }
  final sorted = ids.toList()..sort();
  return sorted;
}

/// Extract persistent session ids from an opened-terminal event map.
List<int> persistentSessionIdsFromEvent(Map<String, dynamic> event) =>
    parsePersistentTerminalSessionIds(event[kPersistentTerminalSessionsKey]);

/// Return persistent session ids that are not already managed locally.
List<int> persistentSessionIdsToRestore({
  required dynamic persistentSessions,
  required Iterable<int> existingTerminalIds,
}) {
  final existing = existingTerminalIds.where((id) => id >= 0).toSet();
  return parsePersistentTerminalSessionIds(persistentSessions)
      .where((id) => !existing.contains(id))
      .toList();
}

int? _parseTerminalSessionId(dynamic value) {
  if (value is int) return value >= 0 ? value : null;
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    final id = value.toInt();
    return id >= 0 ? id : null;
  }
  if (value is String) {
    final id = int.tryParse(value.trim());
    if (id == null || id < 0) return null;
    return id;
  }
  return null;
}

/// Manages metadata and selection for multiple terminal sessions on mobile.
///
/// The manager does not own FFI or [TerminalModel] instances. Host pages wire
/// lifecycle callbacks ([onSessionCreated], [onSessionSelected],
/// [onSessionClose], [onSessionReconnect]) to mount/unmount terminal views and
/// release connections.
class TerminalSessionManager extends ChangeNotifier {
  TerminalSessionManager({
    this.peerId,
    Iterable<int> initialTerminalIds = const [],
    TerminalSessionLabelBuilder? labelBuilder,
    this.onSessionClose,
    this.onSessionSelected,
    this.onSessionCreated,
    this.onSessionReconnect,
  }) : _labelBuilder = labelBuilder ?? defaultTerminalSessionLabel {
    final ids = initialTerminalIds.where((id) => id >= 0).toSet().toList()
      ..sort();
    for (final id in ids) {
      _sessions.add(TerminalSession(
        terminalId: id,
        label: _labelBuilder(id),
      ));
    }
    if (_sessions.isNotEmpty) {
      _selectedTerminalId = _sessions.first.terminalId;
    }
  }

  final String? peerId;
  final TerminalSessionLabelBuilder _labelBuilder;

  TerminalSessionCloseCallback? onSessionClose;
  void Function(TerminalSession session)? onSessionSelected;
  void Function(TerminalSession session)? onSessionCreated;
  TerminalSessionReconnectCallback? onSessionReconnect;

  final List<TerminalSession> _sessions = [];
  final Set<int> _closingTerminalIds = {};
  int? _selectedTerminalId;

  List<TerminalSession> get sessions => List.unmodifiable(_sessions);
  int get length => _sessions.length;
  bool get isEmpty => _sessions.isEmpty;
  bool get isNotEmpty => _sessions.isNotEmpty;
  int? get selectedTerminalId => _selectedTerminalId;

  TerminalSession? get selectedSession {
    final id = _selectedTerminalId;
    return id == null ? null : sessionById(id);
  }

  bool contains(int terminalId) => _indexOf(terminalId) >= 0;

  bool _isOccupied(int terminalId) =>
      contains(terminalId) || _closingTerminalIds.contains(terminalId);

  TerminalSession? sessionById(int terminalId) {
    final index = _indexOf(terminalId);
    return index < 0 ? null : _sessions[index];
  }

  int _indexOf(int terminalId) =>
      _sessions.indexWhere((session) => session.terminalId == terminalId);

  /// Returns [preferred] when it is valid and unused, otherwise the first
  /// non-negative id not currently managed.
  int allocateTerminalId({int? preferred}) {
    if (preferred != null) {
      if (preferred < 0) {
        throw ArgumentError.value(preferred, 'preferred', 'must be >= 0');
      }
      if (!_isOccupied(preferred)) return preferred;
    }
    var candidate = 0;
    while (_isOccupied(candidate)) {
      candidate++;
    }
    return candidate;
  }

  /// Creates a new session. If [terminalId] is already managed, the existing
  /// session is returned unchanged (except optional selection).
  TerminalSession createSession({
    int? terminalId,
    String? label,
    bool select = true,
  }) {
    if (terminalId != null && terminalId < 0) {
      throw ArgumentError.value(terminalId, 'terminalId', 'must be >= 0');
    }
    // Never reuse an id while its previous session is still closing.
    if (terminalId != null && _closingTerminalIds.contains(terminalId)) {
      terminalId = null;
    }
    final id = terminalId ?? allocateTerminalId();
    final existing = sessionById(id);
    if (existing != null) {
      if (select) {
        selectSession(id);
      }
      return existing;
    }
    final session = TerminalSession(
      terminalId: id,
      label: label ?? _labelBuilder(id),
    );
    _sessions.add(session);
    final shouldSelect = select || _selectedTerminalId == null;
    if (shouldSelect) {
      _selectedTerminalId = session.terminalId;
    }
    notifyListeners();
    onSessionCreated?.call(session);
    if (shouldSelect) {
      onSessionSelected?.call(session);
    }
    return session;
  }

  /// Adds persistent sessions reported by the remote service, skipping ids
  /// already present. Keeps the current selection if there is one.
  List<TerminalSession> restoreSessions(Iterable<int> terminalIds) {
    final ids = terminalIds.where((id) => id >= 0).toSet().toList()..sort();
    final added = <TerminalSession>[];
    for (final id in ids) {
      if (_isOccupied(id)) continue;
      final session = TerminalSession(
        terminalId: id,
        label: _labelBuilder(id),
      );
      _sessions.add(session);
      added.add(session);
    }
    if (added.isEmpty) return const [];
    TerminalSession? selected;
    if (_selectedTerminalId == null) {
      selected = added.first;
      _selectedTerminalId = selected.terminalId;
    }
    notifyListeners();
    for (final session in added) {
      onSessionCreated?.call(session);
    }
    if (selected != null) {
      onSessionSelected?.call(selected);
    }
    return added;
  }

  /// Renames a session while keeping its terminal id and selection state.
  bool renameSession(int terminalId, String label) {
    final index = _indexOf(terminalId);
    if (index < 0) return false;
    final trimmed = label.trim();
    if (trimmed.isEmpty || trimmed == _sessions[index].label) return true;
    _sessions[index] = _sessions[index].copyWith(label: trimmed);
    notifyListeners();
    return true;
  }

  /// Selects an existing session and notifies [onSessionSelected].
  bool selectSession(int terminalId) {
    final session = sessionById(terminalId);
    if (session == null) return false;
    if (_selectedTerminalId == terminalId) return true;
    _selectedTerminalId = terminalId;
    notifyListeners();
    onSessionSelected?.call(session);
    return true;
  }

  bool selectNext() {
    if (_sessions.length < 2) return false;
    final current =
        _selectedTerminalId == null ? -1 : _indexOf(_selectedTerminalId!);
    final nextIndex = (current + 1) % _sessions.length;
    return selectSession(_sessions[nextIndex].terminalId);
  }

  bool selectPrevious() {
    if (_sessions.length < 2) return false;
    final current =
        _selectedTerminalId == null ? 0 : _indexOf(_selectedTerminalId!);
    final previousIndex = (current - 1 + _sessions.length) % _sessions.length;
    return selectSession(_sessions[previousIndex].terminalId);
  }

  /// Closes a session. Removes it locally first, selects an adjacent session
  /// when the current one is closed, then invokes [onSessionClose] with
  /// [closeRemote] to let the host close only this terminal and release its
  /// connection reference.
  Future<void> closeSession(
    int terminalId, {
    bool closeRemote = true,
  }) async {
    final index = _indexOf(terminalId);
    if (index < 0) return;
    if (!_closingTerminalIds.add(terminalId)) return;

    final session = _sessions.removeAt(index);
    TerminalSession? nextSelected;
    if (_selectedTerminalId == terminalId) {
      if (_sessions.isEmpty) {
        _selectedTerminalId = null;
      } else {
        final nextIndex =
            index < _sessions.length ? index : _sessions.length - 1;
        nextSelected = _sessions[nextIndex];
        _selectedTerminalId = nextSelected.terminalId;
      }
    }
    notifyListeners();
    if (nextSelected != null) {
      onSessionSelected?.call(nextSelected);
    }

    try {
      await onSessionClose?.call(session, closeRemote);
    } catch (error, stackTrace) {
      debugPrint(
          '[TerminalSessionManager] Failed to close session $terminalId: $error\n$stackTrace');
    } finally {
      _closingTerminalIds.remove(terminalId);
    }
  }

  /// Closes every managed session without firing intermediate selections.
  Future<void> closeAllSessions({bool closeRemote = true}) async {
    if (_sessions.isEmpty) return;
    final closing = List<TerminalSession>.from(_sessions);
    for (final session in closing) {
      _closingTerminalIds.add(session.terminalId);
    }
    _sessions.clear();
    _selectedTerminalId = null;
    notifyListeners();
    await Future.wait(closing.map((session) async {
      try {
        await onSessionClose?.call(session, closeRemote);
      } catch (error, stackTrace) {
        debugPrint(
            '[TerminalSessionManager] Failed to close session ${session.terminalId}: $error\n$stackTrace');
      } finally {
        _closingTerminalIds.remove(session.terminalId);
      }
    }));
  }

  /// Reconnects/reopens a session while keeping its metadata and buffer.
  FutureOr<void> reconnectSession(int terminalId) {
    final session = sessionById(terminalId);
    if (session == null) return null;
    selectSession(terminalId);
    return onSessionReconnect?.call(session);
  }
}
