import 'package:drift/drift.dart';
import 'package:drift/wasm.dart';
import 'package:flutter/foundation.dart' show debugPrint;

// The database in the browser: SQLite in OPFS where the page is
// cross-origin isolated, else in IndexedDB.
//
// Until 1.2.0 the page was never isolated for long (Flutter's own service
// worker displaced coi-serviceworker.js), so every web user's data is in
// IndexedDB, and a first visit may have left a near-empty database in OPFS.
// drift opens an existing database where it is, but looks in OPFS first: it
// would open that near-empty one and the real data would seem gone. So an
// existing IndexedDB database is opened wherever one is; new ones go to OPFS.

QueryExecutor openConnection(String name) => DatabaseConnection.delayed(Future(() async {
  final probed = await WasmDatabase.probe(
    sqlite3Uri:     Uri.parse('sqlite3.wasm'),
    driftWorkerUri: Uri.parse('drift_worker.js'),
    databaseName:   name,
  );
  final available = probed.availableStorages.toList()
    ..sort((a, b) => a.index.compareTo(b.index));
  bool exists(WebStorageApi api) =>
      probed.existingDatabases.any((d) => d.$1 == api && d.$2 == name);
  WasmStorageImplementation? on(WebStorageApi api) =>
      available.where((i) => i.storageApi == api).firstOrNull;
  final chosen =
      (exists(WebStorageApi.indexedDb) ? on(WebStorageApi.indexedDb) : null) ??
      (exists(WebStorageApi.opfs)      ? on(WebStorageApi.opfs)      : null) ??
      available.firstOrNull ??
      WasmStorageImplementation.inMemory;
  debugPrint('Database in ${chosen.name}'
      '${probed.missingFeatures.isEmpty ? '' : ', missing ${probed.missingFeatures}'}');
  return probed.open(chosen, name);
}));
