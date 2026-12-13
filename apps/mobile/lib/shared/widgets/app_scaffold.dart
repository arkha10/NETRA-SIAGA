import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers.dart';
import 'cards.dart';

/// Default scaffold for NETRA SIAGA screens: stacks the offline banner above
/// the body and keeps a consistent semantic structure.
class NetraScaffold extends ConsumerWidget {
  const NetraScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.padding = const EdgeInsets.all(16),
    this.floatingActionButton,
    this.offlineBanner = true,
    this.onBack,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final EdgeInsets padding;
  final Widget? floatingActionButton;
  final bool offlineBanner;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final onlineState = ref.watch(connectivityProvider);
    final online = onlineState.maybeWhen(
      data: (v) => v,
      orElse: () => true,
    );
    final banner = offlineBanner
        ? OfflineBanner(online: online)
        : const SizedBox.shrink();

    return Scaffold(
      appBar: AppBar(
        title: Text(title, style: const TextStyle(fontSize: 22)),
        centerTitle: true,
        leading: onBack != null
            ? IconButton(
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Kembali',
              )
            : null,
        actions: actions,
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            banner,
            Expanded(
              child: SingleChildScrollView(
                padding: padding,
                child: body,
              ),
            ),
          ],
        ),
      ),
      floatingActionButton: floatingActionButton,
    );
  }
}
