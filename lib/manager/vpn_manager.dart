import 'dart:async';

import 'package:fl_clash/common/common.dart';
import 'package:fl_clash/common/ios_identity.dart';
import 'package:fl_clash/common/step_log.dart';
import 'package:fl_clash/common/ios_system.dart';
import 'package:fl_clash/common/script_notification_ask.dart';
import 'package:fl_clash/core/ios/ios_core_instance.dart';
import 'package:fl_clash/models/models.dart';
import 'package:fl_clash/enum/enum.dart';
import 'package:fl_clash/providers/action.dart';
import 'package:fl_clash/providers/app.dart';
import 'package:fl_clash/providers/database.dart';
import 'package:fl_clash/providers/state.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:prism_ui/banner.dart';

final _vpnRestartTargetProvider = Provider.autoDispose<VpnRestartTarget?>((
  ref,
) {
  final view = ref.watch(androidServiceViewProvider);
  final observed = view.last;
  if (observed == null || !view.known || !observed.settled || observed.paused) {
    return null;
  }
  final id = observed.run;
  if (id == null || ref.watch(coreStatusProvider) != CoreStatus.connected) {
    return null;
  }
  final requested = ref.watch(
    vpnOptionsProvider.select((state) => state.value?.effective),
  );
  final running = observed.actual?.options.effective;
  if (requested != null && running != null && running != requested) {
    return (options: requested, id: id);
  }
  return null;
});

class VpnManager extends ConsumerStatefulWidget {
  final Widget child;

  const VpnManager({super.key, required this.child});

  @override
  ConsumerState<VpnManager> createState() => _VpnContainerState();
}

class _VpnContainerState extends ConsumerState<VpnManager> {
  final _notificationAsk = ScriptNotificationAsk(
    () async => iosSystem?.requestNotifications(),
  );

  @override
  void initState() {
    super.initState();
    ref.listenManual(_vpnRestartTargetProvider, (prev, next) {
      if (next != null && prev != next) {
        _showRestartTip(next);
      }
    });
    if (system.isIOS) {
      ref.listenManual(
        vpnOptionsProvider.select(
          (state) => switch (state.value) {
            final options? => (mtu: options.mtu, ipv6: options.ipv6),
            null => null,
          },
        ),
        (prev, next) {
          if (prev != null && next != null && prev != next) {
            unawaited(_tipIfTunnelChanged(next.mtu, next.ipv6));
          }
        },
      );
      ref.listenManual(
        mitmModulesProvider,
        (_, next) => _notificationAsk.take(next.value ?? const []),
        fireImmediately: true,
      );
      iosSystem?.watchScriptLinks((url) => unawaited(dialogs.openUrl(url)));
      unawaited(_warnIfResignLostTheGroup());
    }
  }

  Future<void> _warnIfResignLostTheGroup() async {
    final identity = await checkIosIdentity(noteIosStart);
    if (identity != null && mounted) {
      dialogs.showBanner(
        iosResignText(currentAppLocalizations, identity),
        level: BannerLevel.warning,
      );
    }
  }

  Future<void> _tipIfTunnelChanged(int mtu, bool ipv6) async {
    if (await keepTunnelSettings(mtu: mtu, ipv6: ipv6) && mounted) {
      dialogs.showBanner(
        currentAppLocalizations.iosTunnelRestartTip,
        level: BannerLevel.warning,
      );
    }
  }

  void _showRestartTip(VpnRestartTarget target) {
    dialogs.showBanner(
      currentAppLocalizations.vpnConfigChangeDetected,
      level: BannerLevel.warning,
      onTap: () {
        if (!mounted || ref.read(_vpnRestartTargetProvider) != target) return;
        unawaited(ref.read(setupActionProvider.notifier).restartVpn(target));
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}
