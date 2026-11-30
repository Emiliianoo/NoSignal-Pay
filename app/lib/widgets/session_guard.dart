import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../core/routes.dart';
import '../providers/auth_provider.dart';

/// Opens login whenever the session ends (sign out or expired token), no matter
/// which screen is open. Goes above MaterialApp, so it needs [navigatorKey] to
/// reach the Navigator below it.
class SessionGuard extends StatefulWidget {
  const SessionGuard({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<SessionGuard> createState() => _SessionGuardState();
}

class _SessionGuardState extends State<SessionGuard> {
  late final AuthProvider _auth;
  late AuthStatus _lastStatus;

  @override
  void initState() {
    super.initState();
    _auth = context.read<AuthProvider>();
    _lastStatus = _auth.status;
    _auth.addListener(_onAuthChanged);
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    final previous = _lastStatus;
    _lastStatus = _auth.status;
    // Only signedIn -> signedOut. The splash handles unknown -> signedOut.
    if (previous != AuthStatus.signedIn ||
        _lastStatus != AuthStatus.signedOut) {
      return;
    }
    widget.navigatorKey.currentState?.pushNamedAndRemoveUntil(
      Routes.login,
      (_) => false, // "back" must not return to the old session
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
