import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'core/constants/app_strings.dart';
import 'core/network/api_config.dart';
import 'core/notifications/notification_bootstrap.dart';
import 'core/theme/app_theme.dart';
import 'core/web/web_app_shell.dart';
import 'features/community_services/community_services_scope.dart';
import 'features/splash/splash_screen.dart';
import 'features/promotions/campaign_features.dart';
import 'features/promotions/sponsor_preview_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Clean URLs for the website build (no-op impact on mobile UX).
  if (kIsWeb) {
    usePathUrlStrategy();
  }

  assert(() {
    debugPrint('NeighborHub API base URL: ${ApiConfig.baseUrl}');
    return true;
  }());

  // System bars only apply on mobile platforms.
  if (!kIsWeb) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
    );
  }

  runApp(const CommunityHubApp());

  // Do not await this. On Android 12+ the system splash (centered app icon)
  // stays up until the first Flutter frame. Waiting here for notifications
  // or the API left the published app on that icon indefinitely.
  unawaited(NotificationBootstrap.instance.initialize());
}

class CommunityHubApp extends StatefulWidget {
  const CommunityHubApp({super.key});

  @override
  State<CommunityHubApp> createState() => _CommunityHubAppState();
}

class _CommunityHubAppState extends State<CommunityHubApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      NotificationBootstrap.instance.onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: NotificationBootstrap.instance.navigatorKey,
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      builder: (context, child) {
        final content = child ?? const SizedBox.shrink();
        return CommunityServicesScope(child: WebAppShell(child: content));
      },
      home: kIsWeb && previewCodeFromFragment(Uri.base.fragment) != null
          ? SponsorPreviewScreen(initialCode: previewCodeFromFragment(Uri.base.fragment))
          : const SplashScreen(),
    );
  }
}
