import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../../data/firebase_data_store.dart';
import '../../../database/firebase_connection.dart';
import '../../casiers/presentation/admin/admin_interface.dart';
import '../../delivery_drivers/presentation/driver_onboarding_page.dart';
import '../../laundry_companies/presentation/company_interface.dart';
import '../../residents/presentation/residents_home_page.dart';
import '../../laundry_companies/presentation/home_page.dart';
import '../data/auth_session_store.dart';
import '../data/google_auth_service.dart';
import '../domain/tunisian_phone.dart';
import 'auth_page.dart';
import 'pages/forgot_password_page.dart';
import 'pages/reset_password_page.dart';
import 'pages/sign_in_page.dart';
import 'pages/sign_up_page.dart';
import 'widgets/auth_footer.dart';
import 'widgets/auth_illustration.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.sessionStore});

  final AuthSessionStore? sessionStore;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  late final _sessionStore = widget.sessionStore ?? AuthSessionStore();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _phoneController = TextEditingController();
  final _verificationCodeController = TextEditingController();
  final _resetPasswordController = TextEditingController();

  AuthPage _page = AuthPage.signIn;
  String? _pendingEmail;
  bool _passwordVisible = false;
  bool _acceptedTerms = false;
  bool _isSubmitting = false;
  bool _isRestoringSession = true;
  bool _rememberMe = false;
  String _selectedRole = 'Résident';

  @override
  void initState() {
    super.initState();
    _restoreRememberedSession();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _phoneController.dispose();
    _verificationCodeController.dispose();
    _resetPasswordController.dispose();
    super.dispose();
  }

  void _showPage(AuthPage page) {
    setState(() {
      _page = page;
      _passwordVisible = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: _isRestoringSession
            ? const Center(child: CircularProgressIndicator())
            : LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 440),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(height: 20),
                              const AuthIllustration(),
                              const SizedBox(height: 30),
                              AnimatedSwitcher(
                                duration: const Duration(milliseconds: 220),
                                child: _buildPage(),
                              ),
                              const SizedBox(height: 28),
                              AuthFooter(
                                page: _page,
                                onSignIn: () => _showPage(AuthPage.signIn),
                                onSignUp: () => _showPage(AuthPage.signUp),
                              ),
                              const SizedBox(height: 24),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _buildPage() {
    switch (_page) {
      case AuthPage.signIn:
        return SignInPage(
          key: const ValueKey('sign-in'),
          passwordVisible: _passwordVisible,
          onTogglePassword: () =>
              setState(() => _passwordVisible = !_passwordVisible),
          onForgotPassword: () => _showPage(AuthPage.forgotPassword),
          emailController: _emailController,
          passwordController: _passwordController,
          onSignIn: _signIn,
          onGoogleSignIn: _continueWithGoogle,
          rememberMe: _rememberMe,
          onRememberMeChanged: (value) => setState(() => _rememberMe = value),
          isSubmitting: _isSubmitting,
        );
      case AuthPage.signUp:
        return SignUpPage(
          key: const ValueKey('sign-up'),
          passwordVisible: _passwordVisible,
          acceptedTerms: _acceptedTerms,
          onTogglePassword: () =>
              setState(() => _passwordVisible = !_passwordVisible),
          onToggleTerms: (value) =>
              setState(() => _acceptedTerms = value ?? false),
          nameController: _nameController,
          emailController: _emailController,
          passwordController: _passwordController,
          phoneController: _phoneController,
          selectedRole: _selectedRole,
          onRoleChanged: (role) => setState(() => _selectedRole = role),
          onSignUp: _signUp,
          onGoogleSignIn: _continueWithGoogle,
          isSubmitting: _isSubmitting,
        );
      case AuthPage.forgotPassword:
        return ForgotPasswordPage(
          key: const ValueKey('forgot-password'),
          emailController: _emailController,
          isSubmitting: _isSubmitting,
          onSendResetCode: _sendPasswordReset,
          onBackToSignIn: () => _showPage(AuthPage.signIn),
        );
      case AuthPage.resetPassword:
        return ResetPasswordPage(
          key: const ValueKey('reset-password'),
          email: _pendingEmail ?? '',
          codeController: _verificationCodeController,
          passwordController: _resetPasswordController,
          passwordVisible: _passwordVisible,
          isSubmitting: _isSubmitting,
          onTogglePassword: () =>
              setState(() => _passwordVisible = !_passwordVisible),
          onResetPassword: _resetPassword,
          onResendCode: _sendPasswordReset,
        );
    }
  }

  Future<void> _signUp() async {
    final name = _nameController.text.trim();
    final email = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text;

    if (name.isEmpty || email.isEmpty || password.isEmpty) {
      _showMessage('Please fill in your name, email, and password.');
      return;
    }
    if (!_isValidEmail(email)) {
      _showMessage('Please enter a valid email address.');
      return;
    }
    if (password.length < 6) {
      _showMessage('Your password must be at least 6 characters.');
      return;
    }
    final phone = _driverPhoneOrNull();
    if (_selectedRole == 'Livreur' && phone == null) return;
    if (!_acceptedTerms) {
      _showMessage('Please accept the terms to create an account.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final credential = await FirebaseConnection.auth
          .createUserWithEmailAndPassword(email: email, password: password);
      final user = credential.user;
      if (user == null) {
        _showMessage('Firebase did not return the new user.');
        return;
      }
      await user.updateDisplayName(name);
      await user.sendEmailVerification();
      await FirebaseDataStore.upsertUserProfile(
        user: user,
        name: name,
        email: email,
        role: _selectedRole,
        phone: phone,
      );
      await _updateRememberedSession(email, _rememberMe);
      if (mounted) {
        _openHome(name, _selectedRole, email: email);
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        _showMessage(error.message ?? 'Could not create the account.');
      }
    } on FirebaseException catch (error) {
      // The account exists in Firebase Auth but its profile (role, phone)
      // could not be saved in Firestore `users`.
      debugPrint('Profile not saved: ${error.code} ${error.message}');
      if (mounted) {
        _showMessage(
          error.code == 'permission-denied'
              ? 'Compte créé, mais Firebase a refusé d’enregistrer le profil '
                    '(règles Firestore de « users »). Contactez l’administrateur.'
              : 'Profil non enregistré (${error.code}). Réessayez.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _signIn() async {
    final email = _emailController.text.trim().toLowerCase();
    final password = _passwordController.text;
    final rememberMe = _rememberMe;

    if (email.isEmpty || password.isEmpty) {
      _showMessage('Please enter your email and password.');
      return;
    }
    if (!_isValidEmail(email)) {
      _showMessage('Please enter a valid email address.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final credential = await FirebaseConnection.auth
          .signInWithEmailAndPassword(email: email, password: password);
      final user = credential.user;
      if (user == null) {
        _showMessage('Could not sign in. Please try again.');
        return;
      }

      if (mounted) {
        await _updateRememberedSession(email, rememberMe);
      }

      if (mounted) {
        final profile = await FirebaseDataStore.getUserProfile(user.uid);
        final name = _userName(user, profile?['username'] as String? ?? email);
        final role = _profileRole(profile);
        await FirebaseDataStore.upsertUserProfile(
          user: user,
          name: name,
          email: email,
          role: role,
        );
        _openHome(name, role, email: email);
      }
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        _showMessage(error.message ?? 'Could not sign in.');
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _sendPasswordReset() async {
    final email = _emailController.text.trim().toLowerCase();
    if (!_isValidEmail(email)) {
      _showMessage('Enter a valid email address.');
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      await FirebaseConnection.auth.sendPasswordResetEmail(email: email);
      _showPage(AuthPage.signIn);
      _showMessage('If an account exists, a password-reset link was sent.');
    } on FirebaseAuthException catch (error) {
      if (mounted) {
        _showMessage(error.message ?? 'Could not send the reset email.');
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _resetPassword() async {
    _showMessage(
      'Use the password-reset link sent by Firebase to choose a new password.',
    );
    _showPage(AuthPage.signIn);
  }

  Future<void> _continueWithGoogle() async {
    if (_page == AuthPage.signUp && !_acceptedTerms) {
      _showMessage('Please accept the terms to create an account.');
      return;
    }
    final signUpPhone = _page == AuthPage.signUp && _selectedRole == 'Livreur'
        ? _driverPhoneOrNull()
        : null;
    if (_page == AuthPage.signUp &&
        _selectedRole == 'Livreur' &&
        signUpPhone == null) {
      return;
    }

    final pageAtStart = _page;
    final roleAtStart = _selectedRole;
    final rememberMeAtStart = _rememberMe;
    setState(() => _isSubmitting = true);
    try {
      final account = await GoogleAuthService.signIn();
      final email = account.email.trim().toLowerCase();
      if (email.isEmpty) {
        _showMessage('Google did not provide an email address.');
        return;
      }

      final idToken = account.authentication.idToken;
      if (idToken == null) {
        _showMessage('Google did not provide an authentication token.');
        return;
      }

      final credential = GoogleAuthProvider.credential(idToken: idToken);
      final response = await FirebaseConnection.auth.signInWithCredential(
        credential,
      );
      final user = response.user;
      if (user == null) {
        _showMessage('Could not sign in with Google. Please try again.');
        return;
      }

      final displayName = account.displayName?.trim();
      final name = _userName(
        user,
        displayName == null || displayName.isEmpty
            ? email.split('@').first
            : displayName,
      );
      final profile = await FirebaseDataStore.getUserProfile(user.uid);
      final role = _profileRole(
        profile,
        fallback: pageAtStart == AuthPage.signUp ? roleAtStart : 'Résident',
      );
      await user.updateDisplayName(name);
      await FirebaseDataStore.upsertUserProfile(
        user: user,
        name: name,
        email: email,
        role: role,
        phone: role == 'Livreur' ? signUpPhone : null,
      );

      await _updateRememberedSession(
        email,
        pageAtStart == AuthPage.signIn && rememberMeAtStart,
      );
      if (mounted) {
        _openHome(name, role);
      }
    } on GoogleSignInException catch (error) {
      if (error.code != GoogleSignInExceptionCode.canceled) {
        _showMessage('Google sign-in failed: ${error.code.name}.');
      }
    } on UnsupportedError catch (error) {
      _showMessage(error.message ?? 'Google sign-in is unavailable.');
    } on FirebaseAuthException catch (error) {
      _showMessage(error.message ?? 'Firebase Google sign-in failed.');
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  Future<void> _restoreRememberedSession() async {
    // Always display the login screen when the app starts.
    if (mounted) {
      setState(() => _isRestoringSession = false);
    }
  }

  Future<void> _rememberEmail(String email) async {
    try {
      await _sessionStore.rememberEmail(email);
    } on PlatformException {
      _showMessage('You are signed in, but Remember me could not be saved.');
    } on MissingPluginException {
      _showMessage(
        'You are signed in, but Remember me storage is unavailable.',
      );
    }
  }

  Future<void> _forgetRememberedSession() async {
    try {
      await _sessionStore.forgetEmail();
    } on PlatformException {
      _showMessage('Could not clear the saved sign-in preference.');
    } on MissingPluginException {
      _showMessage('Saved sign-in storage is unavailable on this device.');
    }
  }

  Future<void> _updateRememberedSession(String email, bool remember) async {
    if (remember) {
      await _rememberEmail(email);
    } else {
      await _forgetRememberedSession();
    }
  }

  void _openHome(String name, String role, {String? email}) {
    final navigator = Navigator.of(context);
    void onLogout() => _signOut(navigator);
    final homePage = role == 'Livreur'
        ? DriverOnboardingPage(userName: name)
        : role == 'Administrateur'
        ? AdminInterface(userName: name, onLogout: onLogout)
        : role == 'Résident'
        ? ResidentsHomePage(
            userName: name,
            userEmail: email,
            onLogout: onLogout,
          )
        : role == 'Société de lavage'
        ? SocieteInterface(userName: name)
        : LaundryCompanyHomePage(
            userName: name,
            userRole: role,
            onLogout: onLogout,
          );

    navigator.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => homePage),
    );
  }

  Future<void> _signOut(NavigatorState navigator) async {
    var signOutMessage = '';
    try {
      await _sessionStore.forgetEmail();
    } on PlatformException {
      signOutMessage = 'Could not clear the saved sign-in preference.';
    } on MissingPluginException {
      signOutMessage = 'Saved sign-in storage is unavailable on this device.';
    }

    try {
      await FirebaseConnection.auth.signOut();
    } on FirebaseAuthException catch (error) {
      signOutMessage = 'Could not sign out: ${error.message}';
    }

    try {
      await GoogleAuthService.signOut();
    } on GoogleSignInException catch (error) {
      signOutMessage = 'Google sign-out failed: ${error.code.name}.';
    }

    navigator.pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const AuthScreen()),
      (_) => false,
    );
    if (signOutMessage.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        ScaffoldMessenger.maybeOf(navigator.context)
            ?.showSnackBar(SnackBar(content: Text(signOutMessage)));
      });
    }
  }

  String _userName(User user, String fallback) {
    final name = user.displayName;
    return name != null && name.trim().isNotEmpty ? name : fallback;
  }

  String _profileRole(
    Map<String, dynamic>? profile, {
    String fallback = 'Résident',
  }) {
    final role = profile?['role'];
    return role is String && role.trim().isNotEmpty ? role : fallback;
  }

  /// The driver's phone in `+216XXXXXXXX` form, or null after showing
  /// why it is not valid.
  String? _driverPhoneOrNull() {
    final error = TunisianPhone.validate(_phoneController.text);
    if (error != null) {
      _showMessage(error);
      return null;
    }
    return TunisianPhone.toE164(_phoneController.text);
  }

  bool _isValidEmail(String email) {
    return RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }
}
