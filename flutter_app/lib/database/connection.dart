import 'package:drift/drift.dart';

import 'connection_native.dart'
    if (dart.library.js_interop) 'connection_web.dart' as platform;

/// The app's database, stored where this platform keeps it.
QueryExecutor openConnection(String name) => platform.openConnection(name);
