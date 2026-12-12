import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../widgets/auth_layout.dart';
import '../../widgets/app_snackbar.dart';

import '../../models/user_profile.dart';
import '../../providers/user_role_provider.dart';
import '../../services/auth_flow_service.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _rememberMe = false;

  @override
  void initState() {
    super.initState();
    _loadRememberedUser();
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _loadRememberedUser() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;

    setState(() {
      _rememberMe = prefs.getBool('rememberMe') ?? false;
      if (_rememberMe) {
        _emailController.text = prefs.getString('email') ?? '';
      }
    });
  }

  Future<void> _handleLogin() async {
    if (_isLoading) return;
    if (_emailController.text.trim().isEmpty ||
        _passwordController.text.isEmpty) {
      AppSnackbar.show(
        context,
        'Please fill in all fields',
        tone: AppSnackbarTone.warning,
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final AuthResponse res =
          await Supabase.instance.client.auth.signInWithPassword(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );

      final user = res.user;

      // EMAIL VERIFICATION CHECK
      if (user != null && !AuthFlowService.isConfirmedUser(user)) {
        await Supabase.instance.client.auth
            .signOut(); // Block unverified access
        await _showEmailNotConfirmedDialog(_emailController.text.trim());
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      if (_rememberMe) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('rememberMe', true);
        await prefs.setString('email', _emailController.text.trim());
      } else {
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('rememberMe');
        await prefs.remove('email');
      }

      await _fetchUserProfile(user);
    } on AuthException catch (e) {
      await _resetAuthStateAfterFailedAttempt();
      if (mounted) {
        if (AuthFlowService.isEmailNotConfirmed(e)) {
          await _showEmailNotConfirmedDialog(_emailController.text.trim());
        } else {
          AppSnackbar.show(context, e.message, tone: AppSnackbarTone.error);
        }
      }
      if (mounted) setState(() => _isLoading = false);
    } catch (e) {
      if (mounted) {
        AppSnackbar.show(context, 'Error: $e', tone: AppSnackbarTone.error);
      }
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _resetAuthStateAfterFailedAttempt() async {
    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
    } catch (error) {
      debugPrint('Failed-login auth cleanup skipped: $error');
    }
  }

  Future<void> _showEmailNotConfirmedDialog(String email) async {
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Email Not Verified'),
        content: Text(
          'Please verify your email address before signing in.\n\nWe can send another verification link to $email.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () async {
              try {
                await AuthFlowService.resendConfirmationEmail(email);
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                }
                if (!mounted) return;
                AppSnackbar.show(
                  context,
                  'Verification email sent again.',
                  tone: AppSnackbarTone.success,
                );
              } on AuthException catch (error) {
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                }
                if (!mounted) return;
                AppSnackbar.show(
                  context,
                  error.message,
                  tone: AppSnackbarTone.error,
                );
              } catch (error) {
                if (dialogContext.mounted) {
                  Navigator.pop(dialogContext);
                }
                if (!mounted) return;
                AppSnackbar.show(
                  context,
                  'Could not resend verification email: $error',
                  tone: AppSnackbarTone.error,
                );
              }
            },
            child: const Text('Resend Email'),
          ),
        ],
      ),
    );
  }

  /// Fetches the user profile from the Supabase `users` table.
  /// Falls back to complete_profile screen if no profile is found.
  Future<void> _fetchUserProfile(User? user) async {
    if (user == null) return;
    try {
      final roleProvider =
          Provider.of<UserRoleProvider>(context, listen: false);
      final data = await Supabase.instance.client
          .from('users')
          .select()
          .eq('uid', user.id)
          .maybeSingle();

      if (data != null && mounted) {
        final userProfile = UserProfile.fromMap(data);

        roleProvider.setUserProfile(userProfile);

        if (mounted) {
          Navigator.of(context)
              .pushNamedAndRemoveUntil('/dashboard', (route) => false);
        }
      } else {
        // No profile found — redirect to complete profile (e.g. first Google sign-in)
        if (mounted) {
          Navigator.of(context)
              .pushNamedAndRemoveUntil('/complete_profile', (route) => false);
        }
      }
    } catch (e) {
      debugPrint('Error fetching profile: $e');
      await Supabase.instance.client.auth.signOut();
      if (mounted) {
        AppSnackbar.show(
          context,
          'Error fetching profile: $e',
          tone: AppSnackbarTone.error,
        );
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return AuthLayout(
      title: 'Welcome back.',
      subtitle: 'Sign in to Grace Connect.',
      showBack: true,
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _emailController,
              enabled: !_isLoading,
              decoration: const InputDecoration(
                labelText: 'Email address',
                prefixIcon: Icon(Icons.mail_outline),
              ),
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [
                AutofillHints.username,
                AutofillHints.email
              ],
              autocorrect: false,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _passwordController,
              enabled: !_isLoading,
              decoration: InputDecoration(
                labelText: 'Password',
                prefixIcon: const Icon(Icons.lock_outline),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? 'Show password' : 'Hide password',
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                  onPressed: _isLoading
                      ? null
                      : () =>
                          setState(() => _obscurePassword = !_obscurePassword),
                ),
              ),
              obscureText: _obscurePassword,
              autofillHints: const [AutofillHints.password],
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _handleLogin(),
              enableSuggestions: false,
              autocorrect: false,
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _isLoading
                      ? null
                      : () => setState(() => _rememberMe = !_rememberMe),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        value: _rememberMe,
                        onChanged: _isLoading
                            ? null
                            : (value) =>
                                setState(() => _rememberMe = value ?? false),
                      ),
                      const Text('Remember me'),
                      const SizedBox(width: 8),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _isLoading
                      ? null
                      : () => Navigator.pushNamed(context, '/forgot_password'),
                  child: const Text('Forgot password?'),
                ),
              ],
            ),
            const SizedBox(height: 13),
            FilledButton.icon(
              onPressed: _isLoading ? null : _handleLogin,
              icon: _isLoading
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_forward, size: 19),
              label: Text(_isLoading ? 'Signing in…' : 'Sign in'),
              iconAlignment: IconAlignment.end,
            ),
            const SizedBox(height: 13),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('New to Grace Connect?',
                    style: theme.textTheme.bodyMedium),
                TextButton(
                  onPressed: _isLoading
                      ? null
                      : () => Navigator.pushNamed(context, '/signup'),
                  child: const Text('Create an account'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
