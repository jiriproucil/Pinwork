import 'backend.dart';
import 'backend_factory_web.dart' if (dart.library.io) 'backend_factory_io.dart' as impl;

/// SQLite na zařízeních, paměť ve webovém náhledu.
Backend createBackend() => impl.createBackend();
