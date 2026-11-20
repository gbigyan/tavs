// Where the saved seat lives. On the web it is per tab (sessionStorage):
// a refresh keeps your seat, while a second tab, such as opening your own
// invite link, joins as a new player instead of taking your seat.
// Elsewhere it is the app's preferences.
export 'session_store_prefs.dart'
    if (dart.library.js_interop) 'session_store_web.dart';
