import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'profile_model.dart';

// Loads and saves the profile of the CURRENT signed-in user.
// Remote: Supabase table "zara_profiles" (Row Level Security: own row only).
// Local copy: SharedPreferences, one key per user, so accounts never mix.
class ProfileService {
  static ZaraProfile? _mem;
  static String? _memUser;

  static String? get _uid {
    try {
      return Supabase.instance.client.auth.currentUser?.id;
    } catch (_) {
      return null;
    }
  }

  static String _key(String uid) => 'zara_profile_v1_$uid';

  // The profile already in memory for this user (null when unknown).
  static ZaraProfile? get current {
    final uid = _uid;
    if (uid == null || _memUser != uid) return null;
    return _mem;
  }

  static Future<ZaraProfile?> loadLocal() async {
    final uid = _uid;
    if (uid == null) return null;

    if (_memUser == uid && _mem != null) return _mem;

    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key(uid));
      if (raw == null) return null;

      final profile = ZaraProfile.fromRow(Map<String, dynamic>.from(jsonDecode(raw) as Map));
      _mem = profile;
      _memUser = uid;
      return profile;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _remember(String uid, ZaraProfile profile) async {
    _mem = profile;
    _memUser = uid;

    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key(uid), jsonEncode(profile.toRow(uid)));
    } catch (_) {}
  }

  // Reads the saved profile from Supabase and refreshes the local copy.
  // Returns the local copy when the network or table is not available.
  static Future<ZaraProfile?> refresh() async {
    final uid = _uid;
    if (uid == null) return null;

    try {
      final row = await Supabase.instance.client
          .from('zara_profiles')
          .select()
          .eq('user_id', uid)
          .maybeSingle();

      if (row == null) return await loadLocal();

      final profile = ZaraProfile.fromRow(Map<String, dynamic>.from(row));
      await _remember(uid, profile);
      return profile;
    } catch (_) {
      return await loadLocal();
    }
  }

  // Saves to Supabase first. Throws a readable message when saving did not work,
  // so the screen never reports a success that did not happen.
  static Future<void> save(ZaraProfile profile) async {
    final client = Supabase.instance.client;
    final uid = _uid;

    if (uid == null) throw 'You are signed out. Please sign in again.';

    try {
      await client.from('zara_profiles').upsert(profile.toRow(uid), onConflict: 'user_id');
    } on PostgrestException catch (e) {
      final m = '${e.message} ${e.code ?? ''}'.toLowerCase();
      if (m.contains('zara_profiles') || m.contains('42p01') || m.contains('pgrst205')) {
        throw 'The profile table is not installed yet. Run the profile SQL file in Supabase, then try again.';
      }
      if (m.contains('row-level security') || m.contains('42501')) {
        throw 'Supabase refused to save the profile (security policy). Run the profile SQL file again.';
      }
      throw 'The profile could not be saved: ${e.message}';
    } catch (_) {
      throw 'The profile could not be saved. Check your internet and try again.';
    }

    await _remember(uid, profile);

    // Name and nickname are also kept in the login profile so the app knows setup is done.
    try {
      await client.auth.updateUser(
        UserAttributes(data: {
          'full_name': profile.fullName.trim(),
          'nickname': profile.nickname.trim(),
          'profile_done': true,
          'profile_setup_skipped': false,
          'profile_skipped_v2': false,
        }),
      );
    } catch (_) {
      throw 'Your details were saved, but setup could not be finished. Check your internet and press Save Profile again.';
    }
  }

  static Future<void> skip() async {
    await Supabase.instance.client.auth.updateUser(
      UserAttributes(data: {'profile_skipped_v2': true}),
    );
  }

  // Compact details for the AI request. Empty when nothing was saved.
  static Future<Map<String, dynamic>?> promptMap() async {
    final p = current ?? await loadLocal();
    if (p == null) return null;

    final m = p.toPromptMap();
    return m.isEmpty ? null : m;
  }
}
