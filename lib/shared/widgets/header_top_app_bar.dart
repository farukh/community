import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/constants/app_assets.dart';
import '../../core/constants/app_colors.dart';
import '../../core/responsive/layout_breakpoints.dart';
import '../../data/repositories/device_notifications_repository.dart';
import '../../features/updates/notification_inbox_screen.dart';

/// Context-aware app bar for Scaffold slots (correct preferred height on website).
PreferredSizeWidget? buildHeaderTopAppBar(
  BuildContext context, {
  bool showBackButton = false,
  VoidCallback? onBackPressed,
  bool showNotificationBell = true,
}) {
  final website = LayoutBreakpoints.useWebsiteLayout(context);
  if (website && !showBackButton) {
    return const PreferredSize(
      preferredSize: Size.zero,
      child: SizedBox.shrink(),
    );
  }
  return HeaderTopAppBar(
    showBackButton: showBackButton,
    onBackPressed: onBackPressed,
    websiteStyle: website,
    showNotificationBell: showNotificationBell && !showBackButton,
  );
}

class HeaderTopAppBar extends StatefulWidget implements PreferredSizeWidget {
  final bool showBackButton;
  final VoidCallback? onBackPressed;
  final bool websiteStyle;
  final bool showNotificationBell;

  const HeaderTopAppBar({
    super.key,
    this.showBackButton = false,
    this.onBackPressed,
    this.websiteStyle = false,
    this.showNotificationBell = false,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(websiteStyle && showBackButton ? 56 : 66);

  @override
  State<HeaderTopAppBar> createState() => _HeaderTopAppBarState();
}

class _HeaderTopAppBarState extends State<HeaderTopAppBar> {
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    if (widget.showNotificationBell) {
      _refreshUnread();
    }
  }

  Future<void> _refreshUnread() async {
    try {
      final count = await DeviceNotificationsRepository().unreadCount();
      if (!mounted) return;
      setState(() => _unread = count);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (widget.websiteStyle && widget.showBackButton) {
      return SafeArea(
        bottom: false,
        child: Container(
          height: 56,
          color: AppColors.backgroundWhite,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed:
                widget.onBackPressed ?? () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded, size: 20),
            label: const Text('Back'),
            style: TextButton.styleFrom(foregroundColor: AppColors.textDark),
          ),
        ),
      );
    }

    // Existing mobile app bar — preserved, with optional unread bell.
    final bar = SafeArea(
      bottom: false,
      child: Container(
        height: 66,
        color: AppColors.backgroundWhite,
        padding: const EdgeInsets.symmetric(horizontal: 20),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (widget.showBackButton)
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  icon: const Icon(
                    Icons.arrow_back_ios_new,
                    size: 20,
                    color: AppColors.textDark,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed:
                      widget.onBackPressed ??
                      () => Navigator.of(context).maybePop(),
                ),
              ),
            Image.asset(
              AppAssets.hubLogo,
              height: 44,
              width: 232,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const Text(
                'NeighborHub',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryPurple,
                ),
              ),
            ),
            if (widget.showNotificationBell)
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: 'Notifications',
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            const NotificationInboxScreen(showBackButton: true),
                      ),
                    );
                    _refreshUnread();
                  },
                  icon: Badge(
                    isLabelVisible: _unread > 0,
                    label: Text(_unread > 99 ? '99+' : '$_unread'),
                    child: const Icon(
                      Icons.notifications_none_rounded,
                      color: AppColors.textDark,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    // The region includes the top inset, so Flutter can sample it over
    // the status bar, but affects only screens that use this light header.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: bar,
    );
  }
}
