import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'export_screen.dart';
import 'glass_ui.dart';
import 'profile_model.dart';
import 'profile_screen.dart';
import 'profile_service.dart';
import 'push_service.dart';

// Account page: profile details, edit, export, clear all, sign out.
// (Moved here from Settings.)
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  String _status = '';
  ZaraProfile? _profile;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    final local = await ProfileService.loadLocal();
    if (mounted && local != null) setState(() => _profile = local);

    final remote = await ProfileService.refresh();
    if (mounted && remote != null) setState(() => _profile = remote);
  }

  Future<void> _editProfile() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ProfileScreen()),
    );
    if (mounted) await _loadProfile();
  }

  Future<void> _openExport() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ChatExportScreen()),
    );
  }

  Future<void> _clearAll() async {
    await confirmAndClearAllChats(context);
  }

  Widget _detail(String label, String value, Color fg) {
    if (value.trim().isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 112,
            child: Text(label, style: TextStyle(fontSize: 12.5, color: fg.withAlpha(210))),
          ),
          Expanded(
            child: Text(value, style: TextStyle(fontSize: 13.5, color: fg, height: 1.25)),
          ),
        ],
      ),
    );
  }

  Future<void> _signOut() async {
    try {
      await PushService.unregister();
      await Supabase.instance.client.auth.signOut();
      // Go straight back to the sign-in page.
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    } on AuthException catch (e) {
      if (mounted) setState(() => _status = e.message);
    } catch (_) {
      if (mounted) setState(() => _status = 'Could not sign out. Please try again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final fg = fgOf(context);
    final user = Supabase.instance.client.auth.currentUser;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Column(
        children: [
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              child: Glass(
                radius: 26,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                child: Row(
                  children: [
                    GlassIconButton(
                      icon: Icons.arrow_back_rounded,
                      tip: 'Back',
                      onTap: () => Navigator.pop(context),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      'Account',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
              children: [
                Glass(
                  radius: 24,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Account', style: TextStyle(fontWeight: FontWeight.w700, color: fg)),
                      const SizedBox(height: 6),
                      Text(
                        (_profile?.fullName.isNotEmpty == true
                                ? _profile!.fullName
                                : user?.userMetadata?['full_name'] ??
                                    user?.userMetadata?['name'] ??
                                    'Zara user')
                            .toString(),
                        style: TextStyle(fontWeight: FontWeight.w600, color: fg),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        user?.email ?? 'Signed in',
                        style: TextStyle(fontSize: 13, color: fg.withAlpha(220)),
                      ),
                      const SizedBox(height: 12),
                      if (_profile == null || !_profile!.isComplete && !_profile!.hasOptional)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            'Your profile is not set up yet. Add a few details so Zara can talk to you more naturally.',
                            style: TextStyle(fontSize: 13, color: fg.withAlpha(220)),
                          ),
                        )
                      else
                        GlassBox(
                          radius: 16,
                          padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _detail('Full Name', _profile!.fullName, fg),
                              _detail('Nickname', _profile!.nickname, fg),
                              _detail(
                                'Date of Birth',
                                _profile!.dob == null ? '' : ZaraProfile.ddmmyyyy(_profile!.dob!),
                                fg,
                              ),
                              _detail('Favorite Game', _profile!.favoriteGame, fg),
                              _detail('Favorite Food', _profile!.favoriteFood, fg),
                              _detail('Hobbies', _profile!.hobbies.join(', '), fg),
                              _detail('Interests', _profile!.interests.join(', '), fg),
                              _detail('Language', _profile!.language, fg),
                              _detail('Conversation', _profile!.style, fg),
                              _detail('Favorite Topics', _profile!.topics.join(', '), fg),
                              _detail('Personal Goals', _profile!.goals, fg),
                            ],
                          ),
                        ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _editProfile,
                          icon: const Icon(Icons.edit_rounded),
                          label: Text(
                            _profile == null || !_profile!.isComplete
                                ? 'Set Up Your Profile'
                                : 'Change Your Details',
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _openExport,
                              icon: const Icon(Icons.download_outlined),
                              label: const Text('Export Chats'),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFFF6B6B),
                                side: const BorderSide(color: Color(0xFFFF6B6B)),
                              ),
                              onPressed: _clearAll,
                              icon: const Icon(Icons.delete_sweep_outlined),
                              label: const Text('Clear All'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _signOut,
                          icon: const Icon(Icons.logout_rounded),
                          label: const Text('Sign out / Switch account'),
                        ),
                      ),
                      if (_status.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(_status, style: TextStyle(fontSize: 13.5, color: fg)),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
