import 'package:sembast/sembast.dart';

/// Configuration for the Account-scoped local Database cache and write queue.
///
/// [accountScope] must be the composite `ProjectId:AccountId` scope. Use
/// [DatabaseOfflineOptions.forProjectAccount] to construct it safely.
/// [codec] can provide encryption when persisting sensitive data locally.
class DatabaseOfflineOptions {
  final String accountScope;
  final String? databaseName;
  final SembastCodec? codec;
  final bool autoSync;
  final int maximumPendingWrites;

  const DatabaseOfflineOptions({
    required this.accountScope,
    this.databaseName,
    this.codec,
    this.autoSync = true,
    this.maximumPendingWrites = 10000,
  });

  factory DatabaseOfflineOptions.forProjectAccount({
    required String projectId,
    required String accountId,
    String? databaseName,
    SembastCodec? codec,
    bool autoSync = true,
    int maximumPendingWrites = 10000,
  }) {
    final project = projectId.trim().toLowerCase();
    final account = accountId.trim().toLowerCase();
    final guid = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    if (!guid.hasMatch(project)) {
      throw ArgumentError.value(
        projectId,
        'projectId',
        'Must be a valid GUID.',
      );
    }
    if (!guid.hasMatch(account)) {
      throw ArgumentError.value(
        accountId,
        'accountId',
        'Must be a valid GUID.',
      );
    }
    return DatabaseOfflineOptions(
      accountScope: '$project:$account',
      databaseName: databaseName,
      codec: codec,
      autoSync: autoSync,
      maximumPendingWrites: maximumPendingWrites,
    );
  }

  void validate() {
    final scope = accountScope.trim();
    final scopeParts = scope.split(':');
    final guid = RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-8][0-9a-fA-F]{3}-[89aAbB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}$',
    );
    if (scope.length > 256 ||
        scopeParts.length != 2 ||
        !guid.hasMatch(scopeParts[0]) ||
        !guid.hasMatch(scopeParts[1])) {
      throw ArgumentError.value(
        accountScope,
        'accountScope',
        'Must use the composite ProjectId:AccountId format with two valid GUIDs.',
      );
    }
    final name = databaseName;
    if (name != null) {
      final normalized = name.trim();
      if (normalized.isEmpty ||
          normalized.length > 120 ||
          normalized.contains('/') ||
          normalized.contains('\\') ||
          normalized == '.' ||
          normalized == '..') {
        throw ArgumentError.value(
          databaseName,
          'databaseName',
          'Must be a simple database filename without path separators.',
        );
      }
    }
    if (maximumPendingWrites < 1 || maximumPendingWrites > 100000) {
      throw ArgumentError.value(
        maximumPendingWrites,
        'maximumPendingWrites',
        'Must be between 1 and 100000.',
      );
    }
  }
}
