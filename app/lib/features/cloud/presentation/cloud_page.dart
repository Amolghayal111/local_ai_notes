import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/widgets/status_pill.dart';
import '../application/cloud_controller.dart';
import '../application/cloud_providers.dart';
import '../application/cloud_state.dart';
import '../domain/cloud_gateway.dart';

/// Settings → Cloud AI page (Phase 5).
///
/// Shown only when `FEATURE_CLOUD_AI` is on; without a configured gateway
/// URL the page explains that cloud is not set up in this build and nothing
/// can be sent. Sign-in is email OTP; consent is a separate, easy-to-withdraw
/// switch; the usage section lists metadata-only credit movements. The email
/// and any note text are never logged from here.
class CloudPage extends ConsumerStatefulWidget {
  const CloudPage({super.key});

  @override
  ConsumerState<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends ConsumerState<CloudPage> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _codeController = TextEditingController();

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    super.dispose();
  }

  CloudController get _controller => ref.read(cloudControllerProvider.notifier);

  void _requestOtp() {
    FocusScope.of(context).unfocus();
    _controller.requestOtp(_emailController.text);
  }

  void _verifyOtp() {
    FocusScope.of(context).unfocus();
    _controller.verifyOtp(_emailController.text, _codeController.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final config = ref.watch(appConfigProvider);
    final state = ref.watch(cloudControllerProvider);
    final flagOn = config.features.cloudAi;

    if (!flagOn) {
      return _gatedScaffold(
        context,
        'Cloud AI is off in this build. Your notes never leave this '
        'device. On-device AI and smart search still work offline.',
      );
    }
    if (!config.cloudConfigured) {
      return _gatedScaffold(
        context,
        'Cloud AI is not configured in this build (no gateway URL was set '
        'at build time). Nothing can be sent to the cloud. Your notes stay '
        'on this device.',
      );
    }

    final muted = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
      height: 1.4,
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cloud AI'),
        actions: [
          if (state.isSignedIn)
            TextButton(
              key: const ValueKey('cloud_signout_button'),
              onPressed: state.busy ? null : _controller.signOut,
              child: const Text('Sign out'),
            ),
          if (state.busy)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Text(
            'Optional. When you turn cloud consent on and sign in, only the '
            'text you choose to send leaves this device, and personal details '
            '(emails, phone numbers, PAN/Aadhaar/card numbers) are redacted '
            'before any AI provider sees them. On-device features keep '
            'working without it.',
            style: muted,
          ),
          const SizedBox(height: 16),
          if (state.error != null) ...[
            Card(
              key: const ValueKey('cloud_error_card'),
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.error_outline, color: scheme.onErrorContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        state.error!,
                        style: TextStyle(color: scheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
          if (!state.isSignedIn) ..._signInSection(state, muted),
          if (state.isSignedIn)
            ..._signedInSection(state, theme, scheme, muted),
        ],
      ),
    );
  }

  Widget _gatedScaffold(BuildContext context, String message) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Cloud AI')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _signInSection(CloudState state, TextStyle? muted) {
    if (state.status != CloudAuthStatus.awaitingCode) {
      return [
        TextField(
          key: const ValueKey('cloud_email_field'),
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(
            labelText: 'Email',
            hintText: 'you@example.com',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          key: const ValueKey('cloud_request_otp_button'),
          onPressed: state.busy ? null : _requestOtp,
          child: const Text('Email me a sign-in code'),
        ),
        const SizedBox(height: 12),
        Text(
          'We email a short-lived 6-digit code. No password is stored or '
          'created. Signing in is only needed for cloud AI — the rest of '
          'the app works without an account.',
          style: muted,
        ),
      ];
    }

    return [
      Text(
        'Enter the 6-digit code sent to ${state.email}.',
        key: const ValueKey('cloud_code_hint'),
        style: muted,
      ),
      const SizedBox(height: 12),
      TextField(
        key: const ValueKey('cloud_code_field'),
        controller: _codeController,
        keyboardType: TextInputType.number,
        maxLength: 6,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(
          labelText: 'Sign-in code',
          border: OutlineInputBorder(),
          counterText: '',
        ),
      ),
      const SizedBox(height: 12),
      FilledButton(
        key: const ValueKey('cloud_verify_otp_button'),
        onPressed: state.busy ? null : _verifyOtp,
        child: const Text('Verify and sign in'),
      ),
      TextButton(
        key: const ValueKey('cloud_back_to_email_button'),
        onPressed: state.busy ? null : _controller.backToEmail,
        child: const Text('Use a different email'),
      ),
    ];
  }

  List<Widget> _signedInSection(
    CloudState state,
    ThemeData theme,
    ColorScheme scheme,
    TextStyle? muted,
  ) {
    final account = state.account;
    final usage = state.usage;
    return [
      Card(
        child: Column(
          children: [
            ListTile(
              key: const ValueKey('cloud_account_tile'),
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(account?.email ?? ''),
              subtitle: Text(
                account == null
                    ? ''
                    : '${account.balanceCredits} credits · ${account.plan}'
                          '${account.trialActive ? ' · trial: ${account.trialDaysRemaining} days left' : ''}',
              ),
              trailing: account?.cloudConsentGranted ?? false
                  ? const StatusPill(
                      label: 'Consent on',
                      tone: StatusTone.accent,
                    )
                  : const StatusPill(label: 'Consent off'),
            ),
            const Divider(),
            SwitchListTile(
              key: const ValueKey('cloud_consent_switch'),
              secondary: const Icon(Icons.cloud_outlined),
              title: const Text('Allow cloud AI for selected text'),
              subtitle: Text(
                'Only text you choose to send is uploaded, with personal '
                'details redacted first. Turning this off stops all cloud '
                'sends immediately.',
                style: muted,
              ),
              value: account?.cloudConsentGranted ?? false,
              onChanged: state.busy ? null : _controller.setConsent,
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Row(
        children: [
          Expanded(
            child: Text(
              'Usage & credits',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton.icon(
            key: const ValueKey('cloud_refresh_usage_button'),
            onPressed: state.busy ? null : _controller.refreshUsage,
            icon: const Icon(Icons.refresh),
            label: const Text('Refresh'),
          ),
        ],
      ),
      const SizedBox(height: 4),
      Text(
        'On-device actions cost 0 credits. Cloud summaries cost 2–10 '
        'credits by length. Failed cloud calls are not charged.',
        style: muted,
      ),
      const SizedBox(height: 8),
      if (usage == null || usage.entries.isEmpty)
        Text('No cloud usage yet on this account.', style: muted)
      else
        Card(
          child: Column(
            children: [
              for (var i = 0; i < usage.entries.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _usageTile(usage.entries[i]),
              ],
            ],
          ),
        ),
      if (state.lastResult != null) ...[
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Last cloud result',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  state.lastResult!.text,
                  key: const ValueKey('cloud_last_result_text'),
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.4),
                ),
                const SizedBox(height: 8),
                Text(
                  '${state.lastResult!.creditsCharged} credits charged · '
                  'balance ${state.lastResult!.balanceCredits}',
                  style: muted,
                ),
              ],
            ),
          ),
        ),
      ],
    ];
  }

  Widget _usageTile(CloudUsageEntry entry) {
    final signed = entry.delta >= 0 ? '+${entry.delta}' : '${entry.delta}';
    final when =
        '${entry.createdAt.year}-${entry.createdAt.month.toString().padLeft(2, '0')}-${entry.createdAt.day.toString().padLeft(2, '0')}';
    return ListTile(
      key: ValueKey('cloud_usage_entry_${entry.reason}'),
      title: Text(entry.reason),
      subtitle: Text('$when · balance ${entry.balanceAfter}'),
      trailing: Text(
        signed,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}
