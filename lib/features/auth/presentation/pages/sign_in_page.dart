import 'package:flutter/material.dart';

import '../../../../core/theme/app_theme.dart';
import '../widgets/auth_buttons.dart';
import '../widgets/auth_divider.dart';
import '../widgets/auth_heading.dart';
import '../widgets/auth_text_field.dart';

class SignInPage extends StatelessWidget {
  const SignInPage({
    super.key,
    required this.passwordVisible,
    required this.onTogglePassword,
    required this.onForgotPassword,
    required this.emailController,
    required this.passwordController,
    required this.onSignIn,
    required this.onGoogleSignIn,
    required this.rememberMe,
    required this.onRememberMeChanged,
    required this.isSubmitting,
  });

  final bool passwordVisible;
  final VoidCallback onTogglePassword;
  final VoidCallback onForgotPassword;
  final TextEditingController emailController;
  final TextEditingController passwordController;
  final VoidCallback onSignIn;
  final VoidCallback onGoogleSignIn;
  final bool rememberMe;
  final ValueChanged<bool> onRememberMeChanged;
  final bool isSubmitting;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AuthHeading(
          title: 'Welcome back',
          subtitle: 'Good to see you again. Let’s get you signed in.',
        ),
        const SizedBox(height: 27),
        AuthTextField(
          label: 'Email address',
          hint: 'you@example.com',
          icon: Icons.mail_outline_rounded,
          keyboardType: TextInputType.emailAddress,
          controller: emailController,
        ),
        const SizedBox(height: 17),
        AuthTextField(
          label: 'Password',
          hint: 'Enter your password',
          icon: Icons.lock_outline_rounded,
          obscureText: !passwordVisible,
          controller: passwordController,
          suffix: IconButton(
            tooltip: passwordVisible ? 'Hide password' : 'Show password',
            onPressed: onTogglePassword,
            icon: Icon(
              passwordVisible
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 20,
              color: AppColors.muted,
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final rememberControl = SizedBox(
              height: 40,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Checkbox(
                    value: rememberMe,
                    onChanged: isSubmitting
                        ? null
                        : (value) => onRememberMeChanged(value ?? false),
                  ),
                  GestureDetector(
                    onTap: isSubmitting
                        ? null
                        : () => onRememberMeChanged(!rememberMe),
                    child: const Text('Remember me'),
                  ),
                ],
              ),
            );
            final forgotPassword = TextButton(
              onPressed: onForgotPassword,
              style: TextButton.styleFrom(
                foregroundColor: AppColors.navy,
                padding: const EdgeInsets.symmetric(vertical: 12),
                textStyle: const TextStyle(fontWeight: FontWeight.w700),
              ),
              child: const Text('Forgot password?'),
            );

            if (constraints.maxWidth >= 380) {
              return Row(
                children: [rememberControl, const Spacer(), forgotPassword],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                rememberControl,
                Align(alignment: Alignment.centerRight, child: forgotPassword),
              ],
            );
          },
        ),
        const SizedBox(height: 9),
        PrimaryAuthButton(
          label: isSubmitting ? 'Signing in...' : 'Sign in',
          onPressed: isSubmitting ? null : onSignIn,
        ),
        const SizedBox(height: 22),
        const AuthDivider(),
        const SizedBox(height: 20),
        GoogleAuthButton(onPressed: isSubmitting ? null : onGoogleSignIn),
      ],
    );
  }
}
