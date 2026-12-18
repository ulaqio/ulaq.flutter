import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:ulaq/ulaq.dart';

void main() {
  runApp(const UlaqExampleApp());
}

/// Minimal example app demonstrating `Ulaq.init`, `identify`, `logout`,
/// `setTestDevice`, `receipt`, and `inbox`.
class UlaqExampleApp extends StatefulWidget {
  /// Creates the example app.
  const UlaqExampleApp({super.key});

  @override
  State<UlaqExampleApp> createState() => _UlaqExampleAppState();
}

class _UlaqExampleAppState extends State<UlaqExampleApp> {
  String _status = 'Not initialized';
  List<UlaqInboxItem> _inbox = const [];

  Future<void> _initialize() async {
    // In a real app, call `await Firebase.initializeApp();` first.
    await Ulaq.init(
      projectId: 'YOUR_PROJECT_ID',
      statsKey: 'YOUR_STATS_KEY',
      isTestDevice: kDebugMode,
    );
    await Ulaq.syncRegistration();
    setState(() {
      _status = 'Initialized · clientId=${Ulaq.clientId ?? "-"}';
    });
  }

  Future<void> _signIn() async {
    await Ulaq.identify('user_42');
    setState(() {
      _status = 'Identified · userId=${Ulaq.userId}';
    });
  }

  Future<void> _signOut() async {
    await Ulaq.logout();
    setState(() {
      _status = 'Logged out · userId=null';
    });
  }

  Future<void> _loadInbox() async {
    final items = await Ulaq.inbox();
    setState(() {
      _inbox = items;
      _status = 'Loaded ${items.length} inbox item(s)';
    });
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        color: const Color(0xFF09090B),
        padding: const EdgeInsets.all(24),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ulaq Flutter SDK Example',
                style: TextStyle(
                  color: Color(0xFFF4F4F5),
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _status,
                style: const TextStyle(color: Color(0xFFA1A1AA), fontSize: 13),
              ),
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _ActionChip(label: '1. Init', onTap: _initialize),
                  _ActionChip(label: '2. Identify (user_42)', onTap: _signIn),
                  _ActionChip(label: '3. Load Inbox', onTap: _loadInbox),
                  _ActionChip(label: '4. Logout', onTap: _signOut),
                ],
              ),
              const SizedBox(height: 20),
              Expanded(
                child: ListView.builder(
                  itemCount: _inbox.length,
                  itemBuilder: (context, index) {
                    final item = _inbox[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        '${item.nid}: ${item.notification?.title ?? "(no title)"}',
                        style: const TextStyle(color: Color(0xFFF4F4F5)),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActionChip extends StatelessWidget {
  const _ActionChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF18181C),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF363640)),
        ),
        child: Text(
          label,
          style: const TextStyle(color: Color(0xFFF4F4F5), fontSize: 13),
        ),
      ),
    );
  }
}
