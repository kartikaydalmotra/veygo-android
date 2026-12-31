import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';

class PassengerFooter extends StatelessWidget {
  final int index;
  final bool compact;

  const PassengerFooter({super.key, required this.index, this.compact = false});

  static const _routes = [
    '/passenger-home',
    '/passenger-booking',
    '/passenger-rides',
    '/passenger-account',
  ];

  static const _labels = ['Home', 'Book', 'My Rides', 'Account'];

  static const _icons = [
    Icons.home_rounded,
    Icons.local_taxi_outlined,
    Icons.receipt_long_outlined,
    Icons.person_outline_rounded,
  ];

  void _navigate(BuildContext context, int destination) {
    if (destination != index) {
      context.go(_routes[destination]);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!compact) {
      return NavigationBar(
        selectedIndex: index,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.local_taxi_outlined),
            label: 'Book',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            label: 'My Rides',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            label: 'Account',
          ),
        ],
        onDestinationSelected: (destination) {
          _navigate(context, destination);
        },
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: AppTheme.white,
        border: Border(top: BorderSide(color: AppTheme.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
          child: Row(
            children: [
              for (var i = 0; i < 4; i++)
                Expanded(
                  child: Semantics(
                    label: _labels[i],
                    selected: i == index,
                    button: true,
                    container: true,
                    onTap: i == index ? null : () => _navigate(context, i),
                    child: ExcludeSemantics(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: i == index
                              ? null
                              : () => _navigate(context, i),
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(minHeight: 48),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: i == index
                                          ? AppTheme.background
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Icon(
                                      _icons[i],
                                      size: 23,
                                      color: i == index
                                          ? AppTheme.greenDark
                                          : AppTheme.secondaryText,
                                    ),
                                  ),

                                  const SizedBox(height: 4),

                                  Text(
                                    _labels[i],
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: i == index
                                          ? AppTheme.greenDark
                                          : AppTheme.secondaryText,
                                      fontWeight: i == index
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
