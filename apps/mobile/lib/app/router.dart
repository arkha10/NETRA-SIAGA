import 'package:api_contracts/api_contracts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/providers.dart';
import '../features/blind_home/blind_home_screen.dart';
import '../features/community_helper/helper_screens.dart';
import '../features/coordinator/coordinator_screen.dart';
import '../features/onboarding/onboarding_screens.dart';
import '../features/onboarding/voice_onboarding_screen.dart';
import '../features/route_rehearsal/route_screens.dart';
import '../features/settings/settings_screens.dart';
import '../features/sos/sos_screens.dart';
import '../features/training/training_screens.dart';
import '../features/trusted_contacts/contacts_screen.dart';
import '../features/voice_shell/voice_shell_screen.dart';

/// A [ChangeNotifier] that fires when the session changes so GoRouter can
/// re-evaluate its redirect rule.
class _RoutingNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

final routerProvider = Provider<GoRouter>((ref) {
  final notifier = _RoutingNotifier();
  ref.listen<AppSession>(
    sessionProvider,
    (_, __) => notifier.notify(),
    fireImmediately: true,
  );
  ref.onDispose(notifier.dispose);

  final router = GoRouter(
    refreshListenable: notifier,
    initialLocation: '/bootstrap',
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      final loc = state.matchedLocation;

      if (!session.initialized) return null; // splash decides once loaded

      final loggedIn = session.onboarded && session.user.id.isNotEmpty;
      if (!loggedIn) {
        // Not onboarded yet: route to voice onboarding. Do NOT keep the
        // user on /bootstrap (the loading spinner) — that is what caused
        // an infinite loading screen on first run.
        if (loc == '/onboarding/voice' || loc == '/onboarding/role') {
          return null;
        }
        return '/onboarding/voice';
      }

      final home = switch (session.user.role) {
        AppRole.blindUser => '/blind/voice',
        AppRole.helper => '/helper/home',
        AppRole.coordinator => '/coordinator/home',
      };

      if (loc == '/bootstrap' || loc == '/') return home;
      if (loc.startsWith('/onboarding')) return home;

      final expectedPrefix = switch (session.user.role) {
        AppRole.blindUser => '/blind',
        AppRole.helper => '/helper',
        AppRole.coordinator => '/coordinator',
      };
      if (!loc.startsWith(expectedPrefix)) return home;
      return null;
    },
    routes: [
      GoRoute(path: '/bootstrap', builder: (_, __) => const BootstrapScreen()),
      GoRoute(
        path: '/onboarding/role',
        builder: (_, __) => const RoleSelectScreen(),
      ),
      GoRoute(
        path: '/onboarding/voice',
        builder: (_, __) => const VoiceOnboardingScreen(),
      ),
      GoRoute(
        path: '/blind/voice',
        builder: (_, __) => const VoiceShellScreen(),
      ),
      GoRoute(
        path: '/blind/home',
        builder: (_, __) => const BlindHomeScreen(),
      ),
      GoRoute(
        path: '/blind/training',
        builder: (_, __) => const TrainingCatalogueScreen(),
      ),
      GoRoute(
        path: '/blind/training/:moduleId',
        builder: (_, s) =>
            TrainingDetailScreen(moduleId: s.pathParameters['moduleId']!),
      ),
      GoRoute(
        path: '/blind/training/:moduleId/player',
        builder: (_, s) =>
            TrainingPlayerScreen(moduleId: s.pathParameters['moduleId']!),
      ),
      GoRoute(
        path: '/blind/routes',
        builder: (_, __) => const RouteListScreen(),
      ),
      GoRoute(
        path: '/blind/routes/:routeId',
        builder: (_, s) =>
            RoutePlayerScreen(routeId: s.pathParameters['routeId']!),
      ),
      GoRoute(
        path: '/blind/sos/new',
        builder: (_, __) => const SosConfirmScreen(),
      ),
      GoRoute(
        path: '/blind/sos/offline',
        builder: (_, __) => const SosOfflineScreen(),
      ),
      GoRoute(
        path: '/blind/sos/:requestId',
        builder: (_, s) =>
            SosStatusScreen(requestId: s.pathParameters['requestId']!),
      ),
      GoRoute(
        path: '/blind/contacts',
        builder: (_, __) => const TrustedContactsScreen(),
      ),
      GoRoute(
        path: '/blind/settings',
        builder: (_, __) => const SettingsScreen(),
      ),
      GoRoute(
        path: '/helper/home',
        builder: (_, __) => const HelperHomeScreen(),
      ),
      GoRoute(
        path: '/helper/requests',
        builder: (_, __) => const HelperRequestsScreen(),
      ),
      GoRoute(
        path: '/helper/requests/:requestId',
        builder: (_, s) => HelperRequestDetailScreen(
            requestId: s.pathParameters['requestId']!),
      ),
      GoRoute(
        path: '/coordinator/home',
        builder: (_, __) => const CoordinatorHomeScreen(),
      ),
    ],
  );

  return router;
});

/// Splash / bootstrap — the redirect rule routes from here once the session
/// provider finishes loading.
class BootstrapScreen extends ConsumerWidget {
  const BootstrapScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }
}
