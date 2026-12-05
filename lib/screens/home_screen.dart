// lib/screens/home_screen.dart — v5 (glassmorphism + Android TV D-pad)
// Floating glass bottom nav: Dashboard | Vehicles | Map | Alerts | Settings
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../services/app_state.dart';
import '../utils/theme.dart';
import '../utils/tv.dart';
import '../widgets/glass_widgets.dart';
import 'dashboard_screen.dart';
import 'vehicles_screen.dart';
import 'secondary_screens.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;

  /// The AppState we've subscribed to — kept as a field so dispose() can
  /// unsubscribe, since the provider may not be readable during teardown.
  AppState? _state;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = context.read<AppState>();
    if (identical(state, _state)) return;
    _state?.removeListener(_onPendingTab);
    _state = state..addListener(_onPendingTab);
    // A notification tapped during a cold start can raise its request before
    // this screen is ever built, so no change event will be waiting for us.
    // Look for a stale one on the first build instead.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onPendingTab();
    });
  }

  /// Reacts to AppState changes — specifically the one raised when a push
  /// notification is tapped (AppState.handlePushNavigation asks for the Alerts
  /// tab). Deferred a frame because this listener can fire while the framework
  /// is mid-build, where setState() would assert.
  void _onPendingTab() {
    final pending = _state?.takeRequestedHomeTab();
    if (pending == null || pending == _tab) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _switchTab(pending);
    });
  }

  // One focus scope per tab. IndexedStack keeps all five tabs alive, and
  // Flutter's Visibility.maintain (which it uses for hidden children) only
  // applies Opacity + IgnorePointer — hidden tabs therefore stay *focusable*.
  // On a D-pad that means arrow keys happily walk into a screen the user
  // cannot see. Wrapping each page in its own scope and keeping non-selected
  // ones Offstage fixes that, and lets us move focus into the new tab on
  // switch instead of dropping it.
  late final List<FocusScopeNode> _tabScopes =
      List.generate(5, (i) => FocusScopeNode(debugLabel: 'tab$i'));

  @override
  void dispose() {
    _state?.removeListener(_onPendingTab);
    for (final node in _tabScopes) {
      node.dispose();
    }
    super.dispose();
  }

  void _switchTab(int index) {
    if (index == _tab) return;
    setState(() => _tab = index);
    if (!TvPlatform.isTv) return;
    // Put focus inside the newly shown tab, otherwise the previously focused
    // node is Offstaged and the remote appears dead until the user presses
    // a direction key.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _tabScopes[index].requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final unread = state.unreadEventCount;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isTv = TvPlatform.isTv;

    final pages = [
      DashboardScreen(onSeeAllAlerts: () => _switchTab(3), onSeeMap: () => _switchTab(2)),
      const VehiclesScreen(),
      const MapScreen(),
      const AlertsScreen(),
      const SettingsScreen(),
    ];

    // The map wants the full screen edge to edge, so it skips the ambient
    // background; every other tab keeps it.
    final body = isTv
        ? IndexedStack(
            index: _tab,
            children: [
              for (var i = 0; i < pages.length; i++)
                Offstage(
                  offstage: i != _tab,
                  child: FocusScope(node: _tabScopes[i], child: pages[i]),
                ),
            ],
          )
        : IndexedStack(index: _tab, children: pages);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      // Icon contrast only. Bar *colours* are deliberately left unset:
      // `statusBarColor` and `systemNavigationBarColor` are forwarded to
      // Window.setStatusBarColor / Window.setNavigationBarColor, which are
      // deprecated and no-ops once the app targets Android 15 (SDK 35).
      // Edge-to-edge already makes both bars transparent, so setting them here
      // changed nothing visually — it only tripped Google Play's deprecation
      // check.
      value: SystemUiOverlayStyle(
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarIconBrightness:
            isDark ? Brightness.light : Brightness.dark,
      ),
      child: Scaffold(
        extendBody: true,
        backgroundColor: AppColors.bg(context),
        body: AnimatedThemeSwitcher(child: body),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: GlassCard(
            level: GlassLevel.nav,
            radius: AppRadius.pill,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: SizedBox(
              // Taller bar on TV — the labels need to be readable at 3 m and
              // give the focus ring room to breathe.
              height: isTv ? 68 : 56,
              child: Row(children: [
                _NavItem(icon: Icons.home_rounded,           label: 'Dashboard', selected: _tab == 0, onTap: () => _switchTab(0)),
                _NavItem(icon: Icons.directions_car_rounded, label: 'Vehicles',  selected: _tab == 1, onTap: () => _switchTab(1)),
                _NavItem(icon: Icons.map_rounded,            label: 'Map',       selected: _tab == 2, onTap: () => _switchTab(2)),
                _NavItem(icon: Icons.notifications_rounded,  label: 'Alerts',    selected: _tab == 3,
                  badge: unread > 0 ? (unread > 99 ? '99+' : '$unread') : null,
                  onTap: () => _switchTab(3)),
                _NavItem(icon: Icons.settings_rounded,       label: 'Settings',  selected: _tab == 4, onTap: () => _switchTab(4)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;
  final String? badge;
  final VoidCallback onTap;
  const _NavItem({required this.icon, required this.label, required this.selected, this.badge, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final activeColor = AppColors.electricBlue;
    final inactiveColor = AppColors.text4Of(context);
    final isTv = TvPlatform.isTv;

    return Expanded(
      child: TvFocusable(
        onActivate: onTap,
        ringRadius: AppRadius.pill,
        focusScale: 1.06,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Stack(clipBehavior: Clip.none, children: [
            AnimatedContainer(
              duration: AppMotion.fast,
              curve: AppMotion.easeOut,
              width: isTv ? 52 : 40,
              height: isTv ? 34 : 28,
              decoration: BoxDecoration(
                color: selected ? activeColor.withOpacity(0.14) : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
                boxShadow: selected ? [BoxShadow(color: activeColor.withOpacity(0.35), blurRadius: 12)] : null,
              ),
              child: Icon(icon, size: isTv ? 28 : 22, color: selected ? activeColor : inactiveColor),
            ),
            if (badge != null) Positioned(
              top: -4, right: -4,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: AppColors.criticalRed,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.cardOf(context), width: 1.5),
                ),
                child: Text(badge!, style: const TextStyle(fontSize: 8, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
            ),
          ]),
          const SizedBox(height: 3),
          AnimatedDefaultTextStyle(
            duration: AppMotion.fast,
            style: TextStyle(fontSize: isTv ? 12 : 10, fontWeight: FontWeight.w600,
              color: selected ? activeColor : inactiveColor),
            child: Text(label),
          ),
        ]),
      ),
    );
  }
}
