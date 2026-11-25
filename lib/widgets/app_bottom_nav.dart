import 'package:flutter/material.dart';
import 'package:tarumt_portal_1/theme/app_theme.dart';

class NavItem {
  final int index;
  final String label;
  final IconData icon;
  final IconData activeIcon;

  const NavItem({
    required this.index,
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

class AppBottomNav extends StatelessWidget {
  final int currentIndex;
  final ValueChanged<int> onSelectIndex;
  final PortalTheme theme;

  const AppBottomNav({
    super.key,
    required this.currentIndex,
    required this.onSelectIndex,
    required this.theme,
  });

  static const List<NavItem> navItems = [
    NavItem(
      index: 0,
      label: 'Home',
      icon: Icons.home_outlined,
      activeIcon: Icons.home,
    ),
    NavItem(
      index: 1,
      label: 'Timetable',
      icon: Icons.calendar_today_outlined,
      activeIcon: Icons.calendar_today,
    ),
    NavItem(
      index: 2,
      label: 'Attendance',
      icon: Icons.assignment_turned_in_outlined,
      activeIcon: Icons.assignment_turned_in,
    ),
    NavItem(
      index: 3,
      label: 'Forum',
      icon: Icons.forum_outlined,
      activeIcon: Icons.forum,
    ),
    NavItem(
      index: 4,
      label: 'Lost & Found',
      icon: Icons.search_outlined,
      activeIcon: Icons.search,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Container(
      color: theme.sidebarBg,
      padding: EdgeInsets.only(
        top: 6,
        bottom: bottomPadding > 0 ? bottomPadding : 8,
        left: 8,
        right: 8,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: navItems.map((item) {
          final isActive = item.index == currentIndex;
          return Expanded(
            child: InkWell(
              onTap: () => onSelectIndex(item.index),
              borderRadius: BorderRadius.circular(8),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                decoration: BoxDecoration(
                  color: isActive ? theme.primary.withValues(alpha: 0.4) : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isActive ? item.activeIcon : item.icon,
                      size: 22,
                      color: isActive ? Colors.white : const Color(0xFFF5F0E8).withValues(alpha: 0.65),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                        color: isActive ? Colors.white : const Color(0xFFF5F0E8).withValues(alpha: 0.65),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
