/// What each platform does itself: keeping the login, and notifications.
library;

export 'native_apps.dart' if (dart.library.js_interop) 'native_web.dart';
