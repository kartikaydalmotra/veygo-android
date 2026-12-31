import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../services/campus_location_service.dart';
import 'campus_map_picker.dart';

class CampusLocationPicker extends StatefulWidget {
  final String title;
  final LatLng? initialLocation;
  final bool allowCurrentLocation;
  final Future<LatLng?> Function()? onChooseSavedPlace;

  const CampusLocationPicker({
    super.key,
    required this.title,
    this.initialLocation,
    this.allowCurrentLocation = false,
    this.onChooseSavedPlace,
  });

  @override
  State<CampusLocationPicker> createState() => _CampusLocationPickerState();
}

class _CampusLocationPickerState extends State<CampusLocationPicker> {
  final TextEditingController _searchController = TextEditingController();

  String _query = '';
  String? _selectedCategory;

  LatLng? _selectedLocation;

  bool _openingMap = false;
  bool _openingSavedPlaces = false;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _selectedLocation = widget.initialLocation;
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<String> get _categories => CampusLocationService.locations
      .map((location) => location.category)
      .toSet()
      .toList();

  List<CampusLocation> get _filteredLocations {
    final words = _query
        .trim()
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((word) => word.isNotEmpty);

    return CampusLocationService.locations.where((location) {
      final matchesCategory =
          _selectedCategory == null || location.category == _selectedCategory;

      final searchableText = '${location.name} ${location.category}'
          .toLowerCase();

      return matchesCategory && words.every(searchableText.contains);
    }).toList();
  }

  bool _isSelected(CampusLocation location) {
    final selected = _selectedLocation;

    if (selected == null) return false;

    return selected.latitude == location.point.latitude &&
        selected.longitude == location.point.longitude;
  }

  void _clearSearch() {
    _searchController.clear();

    setState(() {
      _query = '';
    });
  }

  void _selectLandmark(CampusLocation location) {
    if (_openingMap || _closing) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _selectedLocation = location.point;
    });
  }

  Future<void> _openMap() async {
    if (_openingMap || _closing) return;

    FocusScope.of(context).unfocus();

    setState(() {
      _openingMap = true;
    });

    try {
      final selected = await Navigator.push<LatLng>(
        context,
        MaterialPageRoute(
          builder: (_) => CampusMapPicker(
            title: widget.title,
            initialLocation: _selectedLocation,
            allowCurrentLocation: widget.allowCurrentLocation,
          ),
        ),
      );

      if (!mounted || selected == null) return;

      setState(() {
        _selectedLocation = selected;
      });
    } finally {
      if (mounted) {
        setState(() {
          _openingMap = false;
        });
      }
    }
  }

  Future<void> _openSavedPlaces() async {
    final choose = widget.onChooseSavedPlace;
    if (choose == null || _openingMap || _closing) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _openingMap = true;
      _openingSavedPlaces = true;
    });

    try {
      final selected = await choose();
      if (!mounted || _closing || selected == null) return;
      setState(() => _selectedLocation = selected);
    } finally {
      if (mounted) {
        setState(() {
          _openingMap = false;
          _openingSavedPlaces = false;
        });
      }
    }
  }

  void _confirmLocation() {
    final selected = _selectedLocation;

    if (selected == null || _openingMap || _closing) {
      return;
    }

    _closing = true;

    FocusScope.of(context).unfocus();

    Navigator.pop(context, selected);
  }

  String _shortCategory(String category) {
    switch (category) {
      case 'Departments & Academic':
        return 'Departments';

      case 'Administration & Facilities':
        return 'Facilities';

      case 'Sports & Recreation':
        return 'Sports';

      default:
        return category;
    }
  }

  IconData _categoryIcon(String category) {
    switch (category) {
      case 'Departments & Academic':
        return Icons.school_outlined;

      case 'Administration & Facilities':
        return Icons.apartment_rounded;

      case 'Sports & Recreation':
        return Icons.sports_basketball_outlined;

      case 'Food':
        return Icons.restaurant_outlined;

      default:
        return Icons.location_on_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final locations = _filteredLocations;

    return Material(
      color: Colors.white,
      child: SafeArea(
        top: false,
        child: Column(
          children: [
            _buildHeader(),

            Expanded(
              child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
                children: [
                  _buildSearchField(),

                  const SizedBox(height: 12),

                  _buildMapOption(),

                  if (widget.onChooseSavedPlace != null) ...[
                    const SizedBox(height: 10),
                    _buildSavedPlacesOption(),
                  ],

                  const SizedBox(height: 14),

                  _buildCategories(),

                  const SizedBox(height: 16),

                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _query.trim().isEmpty
                              ? 'Campus locations'
                              : 'Search results',
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.heading,
                          ),
                        ),
                      ),
                      Text(
                        '${locations.length} places',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.secondaryText,
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 8),

                  if (locations.isEmpty)
                    _buildEmptyState()
                  else
                    for (final location in locations)
                      _buildLocationTile(location),
                ],
              ),
            ),

            _buildConfirmation(),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
      child: Column(
        children: [
          Container(
            width: 38,
            height: 4,
            decoration: BoxDecoration(
              color: AppTheme.border,
              borderRadius: BorderRadius.circular(10),
            ),
          ),

          const SizedBox(height: 8),

          Row(
            children: [
              const SizedBox(width: 48),

              const Expanded(
                child: Center(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 27,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -1.5,
                      ),
                      children: [
                        TextSpan(
                          text: 'VEY',
                          style: TextStyle(color: AppTheme.black),
                        ),
                        TextSpan(
                          text: 'GO',
                          style: TextStyle(color: AppTheme.green),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              IconButton(
                tooltip: 'Close location picker',
                onPressed: _openingMap || _closing
                    ? null
                    : () {
                        _closing = true;
                        Navigator.pop(context);
                      },
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),

          const SizedBox(height: 6),

          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              widget.title,
              style: const TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w900,
                color: AppTheme.heading,
                letterSpacing: -0.5,
              ),
            ),
          ),

          const SizedBox(height: 5),

          const Row(
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 15,
                color: AppTheme.greenDark,
              ),
              SizedBox(width: 4),
              Expanded(
                child: Text(
                  'GNDU Campus, Amritsar',
                  style: TextStyle(fontSize: 12, color: AppTheme.secondaryText),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSearchField() {
    return TextField(
      controller: _searchController,
      textInputAction: TextInputAction.search,
      onChanged: (value) {
        setState(() {
          _query = value;
        });
      },
      decoration: InputDecoration(
        hintText: 'Search campus locations',
        hintStyle: const TextStyle(fontSize: 13),
        prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.greenDark),
        suffixIcon: _query.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear search',
                onPressed: _clearSearch,
                icon: const Icon(Icons.close),
              ),
        filled: true,
        fillColor: AppTheme.background,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppTheme.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppTheme.green, width: 1.5),
        ),
      ),
    );
  }

  Widget _buildMapOption() => _buildLocationOption(
    icon: Icons.map_outlined,
    title: 'Choose on map',
    subtitle: widget.allowCurrentLocation
        ? 'Select a point or use your GPS'
        : 'Select your exact destination',
    onTap: _openMap,
    busy: _openingMap && !_openingSavedPlaces,
  );

  Widget _buildSavedPlacesOption() => _buildLocationOption(
    icon: Icons.bookmark_border,
    title: 'Saved places',
    subtitle: 'Choose a favourite location',
    onTap: _openSavedPlaces,
    busy: _openingSavedPlaces,
  );

  Widget _buildLocationOption({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    required bool busy,
  }) {
    return Material(
      color: AppTheme.background,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: _openingMap || _closing ? null : onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: AppTheme.greenDark, size: 25),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.heading,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.secondaryText,
                      ),
                    ),
                  ],
                ),
              ),

              if (busy)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppTheme.green,
                  ),
                )
              else
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppTheme.greenDark,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategories() {
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _categoryChip('All', null),

          for (final category in _categories)
            _categoryChip(_shortCategory(category), category),
        ],
      ),
    );
  }

  Widget _categoryChip(String label, String? category) {
    final selected = _selectedCategory == category;

    return Padding(
      padding: const EdgeInsets.only(right: 7),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        selectedColor: AppTheme.green,
        backgroundColor: Colors.white,
        side: BorderSide(color: selected ? AppTheme.green : AppTheme.border),
        labelStyle: TextStyle(
          color: selected ? AppTheme.black : AppTheme.secondaryText,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
        onSelected: (_) {
          setState(() {
            _selectedCategory = category;
          });
        },
      ),
    );
  }

  Widget _buildLocationTile(CampusLocation location) {
    final selected = _isSelected(location);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: selected ? AppTheme.background : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: selected ? AppTheme.green : AppTheme.border,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 4,
          ),
          onTap: _openingMap || _closing
              ? null
              : () => _selectLandmark(location),
          leading: Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: selected ? Colors.white : AppTheme.background,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              _categoryIcon(location.category),
              color: AppTheme.greenDark,
              size: 21,
            ),
          ),
          title: Text(
            location.name,
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppTheme.heading,
            ),
          ),
          subtitle: Text(
            location.category,
            style: const TextStyle(fontSize: 11, color: AppTheme.secondaryText),
          ),
          trailing: Icon(
            selected ? Icons.check_circle_rounded : Icons.chevron_right_rounded,
            color: selected ? AppTheme.greenDark : AppTheme.secondaryText,
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          const Icon(
            Icons.search_off_rounded,
            size: 42,
            color: AppTheme.greenDark,
          ),

          const SizedBox(height: 12),

          const Text(
            'No locations found',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),

          const SizedBox(height: 6),

          const Text(
            'Try another search or choose a point on the map.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.secondaryText, fontSize: 13),
          ),

          TextButton(
            onPressed: () {
              _searchController.clear();

              setState(() {
                _query = '';
                _selectedCategory = null;
              });
            },
            child: const Text('Clear filters'),
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmation() {
    final selected = _selectedLocation;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 14),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppTheme.border)),
        boxShadow: [
          BoxShadow(
            color: Color(0x08000000),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.location_on_outlined, color: AppTheme.greenDark),

              const SizedBox(width: 10),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Selected location',
                      style: TextStyle(
                        fontSize: 11,
                        color: AppTheme.secondaryText,
                      ),
                    ),

                    const SizedBox(height: 4),

                    Text(
                      selected == null
                          ? 'No location selected'
                          : CampusLocationService.resolve(selected),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.heading,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.green,
                foregroundColor: AppTheme.black,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              onPressed: selected == null || _openingMap || _closing
                  ? null
                  : _confirmLocation,
              child: Text(
                widget.allowCurrentLocation
                    ? 'Confirm pickup location'
                    : 'Confirm destination',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
