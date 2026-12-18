import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/i18n/app_language.dart';
import '../../../core/utils/errors.dart';
import '../../../core/utils/password_policy.dart';
import '../../../core/widgets/empty_state.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/models/app_profile.dart';
import '../data/super_admin_repository.dart';

class SuperAdminHomeScreen extends StatefulWidget {
  const SuperAdminHomeScreen({super.key, required this.profile});

  final AppProfile profile;

  @override
  State<SuperAdminHomeScreen> createState() => _SuperAdminHomeScreenState();
}

class _SuperAdminHomeScreenState extends State<SuperAdminHomeScreen> {
  final _repo = SuperAdminRepository();
  final _authRepo = AuthRepository();
  late Future<List<Map<String, dynamic>>> _future;
  String _search = '';

  @override
  void initState() {
    super.initState();
    _future = _repo.listAllUsers();
  }

  void _reload() {
    setState(() {
      _future = _repo.listAllUsers();
    });
  }

  Future<void> _confirmLogout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.tr('Ka bax', 'Logout')),
        content: Text(context.tr('Ma hubtaa inaad ka baxayso?', 'Are you sure you want to logout?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(context.tr('Jooji', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(context.tr('Ka bax', 'Logout')),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _authRepo.signOut();
    }
  }

  Future<void> _openResetDialog({
    required String targetUserId,
    required String displayName,
    required bool isSelfReset,
  }) async {
    final result = await showDialog<_ResetDialogResult>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ResetPasswordDialog(
        displayName: displayName,
        isSelfReset: isSelfReset,
        onSubmit: (newPassword) => _authRepo.adminResetPassword(
          targetUserId: targetUserId,
          newPassword: newPassword,
        ),
      ),
    );

    if (!mounted || result == null) return;

    if (isSelfReset) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Furahaaga sirta waa la beddelay. Fadlan mar kale ku soo gal furaha cusub.',
                'Your password has been updated. Please sign in again with your new password.',
              ),
            ),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 6),
          ),
        );
      await _authRepo.signOut();
      return;
    }

    final revokedNote = result.sessionsRevoked
        ? context.tr(' Kalfadhiyadii hore waa la joojiyay.', ' Existing sessions were revoked.')
        : '';
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Furaha sirta ee $displayName waa la beddelay.$revokedNote',
              'Password updated for $displayName.$revokedNote',
            ),
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
        ),
      );
  }

  bool _matchesSearch(Map<String, dynamic> user) {
    if (_search.isEmpty) return true;
    final name = (user['full_name'] as String? ?? '').toLowerCase();
    final username = (user['username'] as String? ?? '').toLowerCase();
    final role = (user['role'] as String? ?? '').toLowerCase();
    final storeMap = user['stores'] as Map?;
    final storeName = (storeMap?['name'] as String? ?? '').toLowerCase();
    return name.contains(_search) ||
        username.contains(_search) ||
        role.contains(_search) ||
        storeName.contains(_search);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: AppLanguage.instance,
      builder: (context, _) => Scaffold(
        appBar: AppBar(
          title: Text(context.tr('Maamulka Guud', 'Super Admin')),
          actions: [
            IconButton(
              onPressed: AppLanguage.instance.toggle,
              icon: const Icon(Icons.language_outlined),
              tooltip: AppLanguage.instance.isSomali ? 'English' : 'Soomaali',
            ),
            IconButton(
              onPressed: _reload,
              icon: const Icon(Icons.refresh),
              tooltip: context.tr('Cusboonaysii', 'Refresh'),
            ),
            IconButton(
              onPressed: _confirmLogout,
              icon: const Icon(Icons.logout),
              tooltip: context.tr('Ka bax', 'Logout'),
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              child: Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: cs.primaryContainer,
                    child: Icon(Icons.admin_panel_settings, color: cs.onPrimaryContainer),
                  ),
                  title: Text(
                    widget.profile.fullName,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    widget.profile.username != null
                        ? '@${widget.profile.username} • SUPER ADMIN'
                        : 'SUPER ADMIN',
                  ),
                  trailing: FilledButton.tonalIcon(
                    onPressed: () => _openResetDialog(
                      targetUserId: widget.profile.id,
                      displayName: widget.profile.username ?? widget.profile.fullName,
                      isSelfReset: true,
                    ),
                    icon: const Icon(Icons.lock_reset, size: 18),
                    label: Text(context.tr('Beddel furahaaga', 'Reset My Password')),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: TextField(
                decoration: InputDecoration(
                  hintText: context.tr(
                    'Raadi magac, username, dukaan, ama door…',
                    'Search name, username, store, or role…',
                  ),
                  prefixIcon: const Icon(Icons.search),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
              ),
            ),
            Expanded(
              child: FutureBuilder<List<Map<String, dynamic>>>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline, size: 48, color: Colors.red),
                            const SizedBox(height: 12),
                            Text(
                              friendlyError(
                                snapshot.error!,
                                fallback: context.tr(
                                  'Isticmaalayaasha lama soo gelin karin.',
                                  'Could not load users. Please try again.',
                                ),
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: _reload,
                              icon: const Icon(Icons.refresh),
                              label: Text(context.tr('Mar kale isku day', 'Try Again')),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  final all = snapshot.data!;
                  final users = all.where(_matchesSearch).toList(growable: false);

                  if (all.isEmpty) {
                    return EmptyState(
                      message: context.tr('Weli isticmaalayaal ma jiraan.', 'No users found.'),
                    );
                  }
                  if (users.isEmpty) {
                    return EmptyState(
                      message: context.tr(
                        'Isticmaale ku habboon raadinta lama helin.',
                        'No users match your search.',
                      ),
                    );
                  }

                  return RefreshIndicator(
                    onRefresh: () async => _reload(),
                    child: ListView.builder(
                      padding: const EdgeInsets.all(12),
                      itemCount: users.length,
                      itemBuilder: (context, i) {
                        final user = users[i];
                        final userId = user['id'] as String;
                        final role = user['role'] as String;
                        final isSelf = userId == widget.profile.id;
                        final isPeerSuperAdmin = role == 'super_admin' && !isSelf;
                        final name = user['full_name'] as String? ?? '—';
                        final username = user['username'] as String?;
                        final storeName = (user['stores'] as Map?)?['name'] as String? ?? '—';
                        final isActive = user['is_active'] as bool? ?? true;

                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: _roleColor(context, role).withValues(alpha: 0.14),
                              child: Text(
                                name.isNotEmpty ? name[0].toUpperCase() : '?',
                                style: TextStyle(
                                  color: _roleColor(context, role),
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '$name${isSelf ? context.tr(' (adiga)', ' (you)') : ''}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      color: isActive ? null : Colors.black38,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: _roleColor(context, role).withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    _roleLabel(context, role),
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: _roleColor(context, role),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Text(
                              [
                                if (username != null && username.isNotEmpty) '@$username',
                                storeName,
                                isActive
                                    ? context.tr('Shaqaynaya', 'Active')
                                    : context.tr('Aan shaqayn', 'Inactive'),
                              ].join(' • '),
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: isPeerSuperAdmin
                                ? Tooltip(
                                    message: context.tr(
                                      'Furaha super admin kale lama beddeli karo.',
                                      'Cannot reset another super_admin account.',
                                    ),
                                    child: const Icon(Icons.lock_outline, color: Colors.black26),
                                  )
                                : IconButton(
                                    icon: const Icon(Icons.lock_reset),
                                    tooltip: context.tr('Beddel furaha', 'Reset password'),
                                    onPressed: () => _openResetDialog(
                                      targetUserId: userId,
                                      displayName: username != null && username.isNotEmpty
                                          ? '$name (@$username)'
                                          : name,
                                      isSelfReset: isSelf,
                                    ),
                                  ),
                          ),
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Color _roleColor(BuildContext context, String role) {
    switch (role) {
      case 'super_admin':
        return Colors.deepPurple;
      case 'owner':
        return Theme.of(context).colorScheme.primary;
      case 'manager':
        return Colors.indigo;
      default:
        return Colors.teal;
    }
  }

  String _roleLabel(BuildContext context, String role) {
    switch (role) {
      case 'super_admin':
        return 'SUPER ADMIN';
      case 'owner':
        return context.tr('MILKIILE', 'OWNER');
      case 'manager':
        return context.tr('MAAMULE', 'MANAGER');
      default:
        return context.tr('IIBIYE', 'SELLER');
    }
  }
}

class _ResetDialogResult {
  const _ResetDialogResult({required this.sessionsRevoked});
  final bool sessionsRevoked;
}

class _ResetPasswordDialog extends StatefulWidget {
  const _ResetPasswordDialog({
    required this.displayName,
    required this.isSelfReset,
    required this.onSubmit,
  });

  final String displayName;
  final bool isSelfReset;
  final Future<bool> Function(String newPassword) onSubmit;

  @override
  State<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<_ResetPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passwordCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final revoked = await widget.onSubmit(_passwordCtrl.text);
      if (!mounted) return;
      Navigator.of(context).pop(_ResetDialogResult(sessionsRevoked: revoked));
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submitting = false;
        _error = friendlyError(
          e,
          fallback: context.tr(
            'Furaha sirta lama beddeli karin.',
            'Could not reset password. Please try again.',
          ),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final pwd = _passwordCtrl.text;
    final hasLength = pwd.length >= PasswordPolicy.minimumLength;
    final hasUpper = RegExp(r'[A-Z]').hasMatch(pwd);
    final hasLower = RegExp(r'[a-z]').hasMatch(pwd);
    final hasDigit = RegExp(r'[0-9]').hasMatch(pwd);
    final hasSymbol = RegExp(r'[^A-Za-z0-9]').hasMatch(pwd);

    return AlertDialog(
      title: Text(
        widget.isSelfReset
            ? context.tr('Beddel Furahaaga Sirta', 'Reset Your Password')
            : context.tr('Beddel Furaha Sirta', 'Reset Password'),
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 400,
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  widget.isSelfReset
                      ? context.tr(
                          'Kadib beddelidda furaha, waxaa lagaa codsanayaa inaad mar kale soo gasho.',
                          'After resetting your password, existing sessions are revoked and you will need to sign in again.',
                        )
                      : context.tr(
                          'U deji fure cusub: ${widget.displayName}. Kalfadhiyada jira waa la joojinayaa.',
                          'Set a new password for ${widget.displayName}. Existing sessions will be revoked.',
                        ),
                  style: const TextStyle(fontSize: 13, color: Colors.black54),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _passwordCtrl,
                  obscureText: _obscurePassword,
                  enabled: !_submitting,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: context.tr('Furaha cusub', 'New password'),
                    prefixIcon: const Icon(Icons.lock_outlined),
                    suffixIcon: IconButton(
                      icon: Icon(_obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                    ),
                  ),
                  validator: (v) {
                    if (v == null || v.isEmpty) {
                      return context.tr('Furaha sirta waa loo baahan yahay', 'Password is required');
                    }
                    final issue = PasswordPolicy.validate(v);
                    if (issue != null) {
                      return context.tr(
                        'Ugu yaraan 12 xaraf, xaraf weyn, xaraf yar, lambar, iyo calaamad.',
                        'At least 12 characters with uppercase, lowercase, a number, and a symbol.',
                      );
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _confirmCtrl,
                  obscureText: _obscureConfirm,
                  enabled: !_submitting,
                  decoration: InputDecoration(
                    labelText: context.tr('Xaqiiji furaha cusub', 'Confirm new password'),
                    prefixIcon: const Icon(Icons.lock_outlined),
                    suffixIcon: IconButton(
                      icon: Icon(_obscureConfirm
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      onPressed: () => setState(() => _obscureConfirm = !_obscureConfirm),
                    ),
                  ),
                  validator: (v) {
                    if (v == null || v.isEmpty) {
                      return context.tr('Fadlan xaqiiji furaha sirta', 'Please confirm the password');
                    }
                    if (v != _passwordCtrl.text) {
                      return context.tr('Furayaasha sirta isma waafaqsana', 'Passwords do not match');
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                _RuleCheck(met: hasLength, label: context.tr('Ugu yaraan 12 xaraf', 'At least 12 characters')),
                _RuleCheck(met: hasUpper, label: context.tr('Xaraf weyn (A-Z)', 'Uppercase letter (A-Z)')),
                _RuleCheck(met: hasLower, label: context.tr('Xaraf yar (a-z)', 'Lowercase letter (a-z)')),
                _RuleCheck(met: hasDigit, label: context.tr('Lambar (0-9)', 'Number (0-9)')),
                _RuleCheck(met: hasSymbol, label: context.tr('Calaamad (!@#...)', 'Symbol (!@#...)')),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 13),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: Text(context.tr('Jooji', 'Cancel')),
        ),
        FilledButton(
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Text(context.tr('Beddel Furaha', 'Update Password')),
        ),
      ],
    );
  }
}

class _RuleCheck extends StatelessWidget {
  const _RuleCheck({required this.met, required this.label});

  final bool met;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = met ? Colors.green.shade700 : Colors.black45;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          Icon(
            met ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(fontSize: 12, color: color)),
        ],
      ),
    );
  }
}
