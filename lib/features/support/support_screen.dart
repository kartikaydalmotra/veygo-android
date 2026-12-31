import 'create_ticket_screen.dart';
import 'support_history_screen.dart';

import 'package:flutter/material.dart';

import '../../core/design/veygo_responsive.dart';

import '../safety/safety_screen.dart';

class SupportScreen extends StatelessWidget {
  const SupportScreen({super.key});

  static const green = Color(0xFF02CA51);
  static const heading = Color(0xFF111820);
  static const secondary = Color(0xFF64748B);

  Widget _faq(String question, String answer) {
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: green,
        textColor: heading,
        title: Text(
          question,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                answer,
                style: const TextStyle(color: secondary, height: 1.5),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _heading(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 12),
      child: Text(
        title,
        style: const TextStyle(
          color: heading,
          fontSize: 19,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2FAF5),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        title: const Text('Help & Support'),
      ),
      body: VeygoResponsiveSafeArea(
        maxWidth: VeygoResponsive.contentMaxWidth,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF02CA51), Color(0xFF00A943)],
                ),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.support_agent_rounded,
                    color: Colors.white,
                    size: 42,
                  ),
                  SizedBox(height: 16),
                  Text(
                    'How can we help?',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'Find answers to common questions '
                    'about your Veygo experience.',
                    style: TextStyle(color: Colors.white, height: 1.5),
                  ),
                ],
              ),
            ),

            _heading('Ride assistance'),

            _faq(
              'How do I book a ride?',
              'Open the booking screen, select your pickup '
                  'and destination, choose a vehicle and '
                  'payment method, then confirm your booking.',
            ),

            _faq(
              'How do I track my driver?',
              'Open your current ride details. Driver '
                  'tracking becomes available after a driver '
                  'is assigned, subject to GPS availability.',
            ),

            _faq(
              'Can I cancel my ride?',
              'Open your ride details and select Cancel '
                  'Ride if available. Review any cancellation '
                  'fee shown before confirming.',
            ),

            _faq(
              'What if my driver is late?',
              'Check your current ride status and available '
                  'tracking information. Estimated arrival '
                  'times may change.',
            ),

            _heading('Payments & wallet'),

            _faq(
              'Where can I view my payments?',
              'Open your wallet activity or ride details '
                  'to view available payment records.',
            ),

            _faq(
              'My payment appears pending. What should I do?',
              'Check your wallet and booking status before '
                  'attempting another payment. Avoid repeating '
                  'a payment while its result is uncertain.',
            ),

            _faq(
              'Are wallet payments and withdrawals live?',
              'Financial features are currently being '
                  'developed and tested. Simulated settlements '
                  'do not transfer real money to bank accounts.',
            ),

            _heading('Driver assistance'),

            _faq(
              'Where can I view my earnings?',
              'Open the driver earnings screen to view '
                  'available earnings and commission records.',
            ),

            _faq(
              'Why am I not receiving ride requests?',
              'Check your driver approval status, '
                  'availability, internet connection and '
                  'location permissions.',
            ),

            _heading('Safety & emergencies'),

            Card(
              color: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE8FAEF),
                  child: Icon(Icons.shield_outlined, color: green),
                ),
                title: const Text(
                  'Safety Centre',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'SOS, emergency contacts and location sharing',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SafetyScreen()),
                  );
                },
              ),
            ),

            _heading('Contact support'),

            Card(
              color: Colors.white,
              elevation: 0,
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE8FAEF),
                  child: Icon(Icons.edit_note, color: green),
                ),
                title: const Text(
                  'Create support ticket',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Report an issue or request assistance'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const CreateTicketScreen(),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 8),

            Card(
              color: Colors.white,
              elevation: 0,
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFE8FAEF),
                  child: Icon(Icons.confirmation_number_outlined, color: green),
                ),
                title: const Text(
                  'My support tickets',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text('Track requests and view support replies'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const SupportHistoryScreen(),
                    ),
                  );
                },
              ),
            ),

            const SizedBox(height: 12),

            const Text(
              'Support requests require manual review. '
              'For emergencies, call 112.',
              style: TextStyle(color: secondary, fontSize: 12),
            ),

            const SizedBox(height: 24),

            const Center(
              child: Text(
                'VEYGO RIDE',
                style: TextStyle(
                  color: green,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 2,
                ),
              ),
            ),

            const SizedBox(height: 6),

            const Text(
              'Designed for the GNDU campus community.',
              textAlign: TextAlign.center,
              style: TextStyle(color: secondary, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
