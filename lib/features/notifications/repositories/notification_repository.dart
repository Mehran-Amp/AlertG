import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../models/notification_log.dart';

/// Local-First JSON File-based Repository for reading, deduplicating, and managing notification history.
class NotificationRepository {
  final String _storageDirectoryPath;
  final List<NotificationLog> _logs = [];
  final StreamController<List<NotificationLog>> _logsStreamController =
      StreamController<List<NotificationLog>>.broadcast();

  bool _isLoaded = false;

  NotificationRepository(this._storageDirectoryPath);

  File get _file => File('$_storageDirectoryPath/notifications.json');
  File get _tempFile => File('$_storageDirectoryPath/notifications.json.tmp');

  /// Loads notification history from disk into memory.
  Future<void> load() async {
    try {
      final file = _file;
      if (!file.existsSync()) {
        _logs.clear();
      } else {
        final content = file.readAsStringSync();
        if (content.trim().isEmpty) {
          _logs.clear();
        } else {
          final dynamic decoded = jsonDecode(content);
          if (decoded is Map<String, dynamic> && decoded['logs'] is List) {
            final list = decoded['logs'] as List<dynamic>;
            _logs.clear();
            for (final item in list) {
              if (item is Map<String, dynamic>) {
                try {
                  _logs.add(NotificationLog.fromJson(item));
                } catch (_) {}
              }
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error loading notification history: $e');
      _logs.clear();
    } finally {
      _isLoaded = true;
      _notify();
    }
  }

  /// Streams all notification logs sorted chronologically descending.
  Stream<List<NotificationLog>> watchNotificationLogs() async* {
    if (!_isLoaded) await load();
    yield _sortedLogs();
    yield* _logsStreamController.stream.map((_) => _sortedLogs());
  }

  List<NotificationLog> _sortedLogs() {
    final list = List<NotificationLog>.from(_logs);
    list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return list;
  }

  /// Fetches all notification logs from local storage.
  /// Pass [forceReload: true] to pick up entries saved by background isolates (e.g. FCM/FGS).
  Future<List<NotificationLog>> getAllLogs({bool forceReload = false}) async {
    if (!_isLoaded || forceReload) await load();
    return _sortedLogs();
  }

  /// Saves a newly triggered notification log with delivery_id & uuid deduplication.
  Future<void> saveLog(NotificationLog log) async {
    if (!_isLoaded) await load();

    final dId = log.deliveryId?.trim() ?? '';
    final isDuplicate = _logs.any((existing) {
      if (existing.uuid == log.uuid) return true;
      if (dId.isNotEmpty && existing.deliveryId == dId) return true;
      return false;
    });
    if (isDuplicate) return;

    _logs.insert(0, log);
    // Keep max 200 logs
    if (_logs.length > 200) {
      _logs.removeRange(200, _logs.length);
    }
    _notify();
    await _persist();
  }

  /// Removes a single notification log by [uuid].
  Future<void> deleteLog(String uuid) async {
    if (!_isLoaded) await load();
    final before = _logs.length;
    _logs.removeWhere((l) => l.uuid == uuid);
    if (_logs.length != before) {
      _notify();
      await _persist();
    }
  }

  /// Permanently removes all notification logs.
  Future<void> clearAllLogs() async {
    if (!_isLoaded) await load();
    _logs.clear();
    _notify();
    await _persist();
  }

  void _notify() {
    if (!_logsStreamController.isClosed) {
      _logsStreamController.add(List.unmodifiable(_sortedLogs()));
    }
  }

  Future<void> _persist() async {
    try {
      final payload = {
        'version': 1,
        'logs': _logs.map((l) => l.toJson()).toList(),
      };
      final jsonString = jsonEncode(payload);

      final tempFile = _tempFile;
      final targetFile = _file;

      if (!targetFile.parent.existsSync()) {
        targetFile.parent.createSync(recursive: true);
      }

      tempFile.writeAsStringSync(jsonString, flush: true);
      if (tempFile.existsSync()) {
        tempFile.renameSync(targetFile.path);
      }
    } catch (e) {
      debugPrint('Error persisting notifications: $e');
    }
  }

  Future<void> dispose() async {
    await _logsStreamController.close();
  }
}
