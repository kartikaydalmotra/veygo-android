import 'package:flutter/material.dart';

import '../../core/design/veygo_responsive.dart';

import 'package:go_router/go_router.dart';

import '../../services/driver_application_service.dart';
import 'widgets/auth_widgets.dart';

class DriverRegisterScreen extends StatefulWidget {
  const DriverRegisterScreen({super.key});

  @override
  State<DriverRegisterScreen> createState() => _DriverRegisterScreenState();
}

class _DriverRegisterScreenState extends State<DriverRegisterScreen> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  final _campusIdController = TextEditingController();
  final _routeController = TextEditingController();
  final _messageController = TextEditingController();

  final _applicationService = DriverApplicationService();

  String? _vehicle;
  String? _ownership;
  String? _licence;

  bool _consent = false;
  bool _loading = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _campusIdController.dispose();
    _routeController.dispose();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _apply() async {
    if (!_formKey.currentState!.validate()) return;

    if (!_consent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please accept the declaration before submitting.'),
        ),
      );
      return;
    }

    setState(() => _loading = true);

    try {
      await _applicationService.submitApplication(
        fullName: _nameController.text,
        email: _emailController.text,
        phone: _phoneController.text,
        campusId: _campusIdController.text,
        vehicle: _vehicle!,
        ownership: _ownership!,
        licence: _licence!,
        route: _routeController.text,
        message: _messageController.text,
        consent: _consent,
      );

      if (!mounted) return;

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Application submitted'),
            content: const Text(
              'Thank you for applying to drive with Veygo. '
              'Our admin team will review your application. '
              'If approved, you will receive your driver login '
              'credentials separately.',
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext);
                },
                child: const Text('Continue'),
              ),
            ],
          );
        },
      );

      if (!mounted) return;
      context.go('/driver-login');
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14, top: 8),
      child: Text(
        title,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: Color(0xFF17212B),
        ),
      ),
    );
  }

  Widget _dropdownField({
    required String label,
    required String hint,
    required String? value,
    required List<DropdownMenuItem<String>> items,
    required ValueChanged<String?> onChanged,
  }) {
    return DropdownButtonFormField<String>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE0E5EA)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF02CA51), width: 1.5),
        ),
      ),
      items: items,
      validator: (selected) {
        if (selected == null || selected.isEmpty) {
          return 'Please select an option.';
        }
        return null;
      },
      onChanged: onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/driver-login'),
        ),
      ),
      body: VeygoResponsiveSafeArea(
        maxWidth: VeygoResponsive.formMaxWidth,
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const AuthHeader(
                  role: 'DRIVER',
                  title: 'Start your journey.',
                  subtitle: 'Apply to become a verified GNDU campus driver.',
                ),

                const SizedBox(height: 28),

                _sectionTitle('Personal information'),

                AuthTextField(
                  label: 'Full name',
                  hint: 'Enter your full name',
                  controller: _nameController,
                  icon: Icons.person_outline,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your full name.';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 18),

                AuthTextField(
                  label: 'Email address',
                  hint: 'Enter your email',
                  controller: _emailController,
                  icon: Icons.email_outlined,
                  keyboardType: TextInputType.emailAddress,
                  validator: (value) {
                    if (value == null ||
                        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$')
                            .hasMatch(value.trim())) {
                      return 'Enter a valid email address.';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 18),

                AuthTextField(
                  label: 'Mobile number',
                  hint: 'Enter your 10-digit number',
                  controller: _phoneController,
                  icon: Icons.phone_outlined,
                  keyboardType: TextInputType.phone,
                  validator: (value) {
                    if (value == null ||
                        !RegExp(r'^[0-9]{10}$').hasMatch(value.trim())) {
                      return 'Enter a valid 10-digit number.';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 18),

                AuthTextField(
                  label: 'GNDU Campus ID',
                  hint: 'Enter your campus ID',
                  controller: _campusIdController,
                  icon: Icons.badge_outlined,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your campus ID.';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 26),

                _sectionTitle('Vehicle information'),

                _dropdownField(
                  label: 'Vehicle type',
                  hint: 'Select your vehicle',
                  value: _vehicle,
                  onChanged: (value) {
                    setState(() => _vehicle = value);
                  },
                  items: const [
                    DropdownMenuItem(
                      value: 'bike',
                      child: Text('Bike / Motorcycle'),
                    ),
                    DropdownMenuItem(
                      value: 'auto',
                      child: Text('Auto Rickshaw'),
                    ),
                    DropdownMenuItem(value: 'car', child: Text('Car')),
                  ],
                ),

                const SizedBox(height: 18),

                _dropdownField(
                  label: 'Vehicle ownership',
                  hint: 'Select ownership type',
                  value: _ownership,
                  onChanged: (value) {
                    setState(() => _ownership = value);
                  },
                  items: const [
                    DropdownMenuItem(
                      value: 'own',
                      child: Text('Personally owned'),
                    ),
                    DropdownMenuItem(
                      value: 'family',
                      child: Text('Family owned'),
                    ),
                    DropdownMenuItem(
                      value: 'rented',
                      child: Text('Rented / Leased'),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                _dropdownField(
                  label: 'Valid driving licence',
                  hint: 'Select an option',
                  value: _licence,
                  onChanged: (value) {
                    setState(() => _licence = value);
                  },
                  items: const [
                    DropdownMenuItem(
                      value: 'yes',
                      child: Text('Yes, I have a valid licence'),
                    ),
                    DropdownMenuItem(value: 'no', child: Text('No')),
                  ],
                ),

                const SizedBox(height: 26),

                _sectionTitle('Campus availability'),

                AuthTextField(
                  label: 'Preferred campus route',
                  hint: 'e.g. Main Gate to Hostel',
                  controller: _routeController,
                  icon: Icons.route_outlined,
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your preferred route.';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 18),

                TextFormField(
                  controller: _messageController,
                  maxLines: 4,
                  decoration: InputDecoration(
                    labelText: 'Additional information (optional)',
                    hintText: 'Tell us about your availability or experience.',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE0E5EA)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(
                        color: Color(0xFF02CA51),
                        width: 1.5,
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                CheckboxListTile(
                  value: _consent,
                  onChanged: (value) {
                    setState(() => _consent = value ?? false);
                  },
                  controlAffinity: ListTileControlAffinity.leading,
                  contentPadding: EdgeInsets.zero,
                  activeColor: const Color(0xFF02CA51),
                  title: const Text(
                    'I confirm that the information provided is '
                    'accurate and agree to Veygo reviewing my '
                    'application for driver verification.',
                    style: TextStyle(fontSize: 13, height: 1.45),
                  ),
                ),

                const SizedBox(height: 12),

                const Text(
                  'Submitting this application does not create a '
                  'driver account or grant access to ride requests. '
                  'You can log in only after admin approval and '
                  'receipt of your credentials.',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: Color(0xFF64748B),
                  ),
                ),

                const SizedBox(height: 26),

                AuthPrimaryButton(
                  text: 'Submit Driver Application',
                  isLoading: _loading,
                  onPressed: _apply,
                ),

                const SizedBox(height: 24),

                Center(
                  child: AuthFooterLink(
                    message: 'Already approved? ',
                    actionText: 'Driver Login',
                    onTap: () => context.go('/driver-login'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
