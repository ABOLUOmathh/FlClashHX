import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fl_clash/common/app_localizations.dart';
import 'package:fl_clash/common/webdav.dart';
import 'package:fl_clash/core/desktop/helper_client.dart';
import 'package:fl_clash/core/desktop/launch_policy.dart';
import 'package:fl_clash/core/core.dart';
import 'package:fl_clash/l10n/l10n.dart';
import 'package:fl_clash/plugins/ios_tunnel.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppLocalizations appLocalizations;

  setUpAll(() async {
    appLocalizations = loadAppLocalizations(const Locale('en'));
  });

  DioException dioError(
    DioExceptionType type, {
    int? statusCode,
    Object? cause,
  }) {
    final options = RequestOptions(path: '/');
    return DioException(
      requestOptions: options,
      type: type,
      error: cause,
      response: statusCode == null
          ? null
          : Response<void>(requestOptions: options, statusCode: statusCode),
    );
  }

  group('iOS VPN failures read in the user language', () {
    final zh = lookupAppLocalizations(const Locale('zh'));
    String shown(IosTunnelException error) => userFacingErrorMessage(error, zh);

    test('a tunnel that left a reason names it', () {
      expect(
        shown(const IosTunnelException('tunnel_no_snapshot')),
        'VPN 没有启动：还没有可用的配置。请在 App 里点一次启动。',
      );
      expect(
        shown(const IosTunnelException('tunnel_apply')),
        'VPN 没有启动：配置没能加载到扩展里。',
      );
    });

    test(
      'a tunnel that left no reason, or an unknown one, is a plain stop',
      () {
        const stopped = 'VPN 没有启动：扩展启动后立刻退出了。请稍后再试，仍不行时请回传 tunnel.log。';
        expect(shown(const IosTunnelException('tunnel_stopped')), stopped);
        expect(shown(const IosTunnelException('tunnel_later_code')), stopped);
      },
    );

    test('a failed stop is no failed start', () {
      final message = shown(
        const IosTunnelException('stop_failed', 'IPC failed'),
      );
      expect(message, 'VPN 没能停止：IPC failed');
      expect(message, isNot(contains('没有启动')));
    });

    test('a failed save carries the system reason', () {
      expect(
        shown(const IosTunnelException('save_failed', 'IPC failed')),
        'VPN 配置没能保存：IPC failed',
      );
    });
  });

  group('Dio failures name their cause', () {
    final cases = <String, (DioException, String Function(AppLocalizations))>{
      'timeout': (
        dioError(DioExceptionType.receiveTimeout),
        (l) => l.networkTimeoutError,
      ),
      'host lookup': (
        dioError(
          DioExceptionType.connectionError,
          cause: const SocketException("Failed host lookup: 'sub.example'"),
        ),
        (l) => l.networkHostLookupError,
      ),
      'refused connection': (
        dioError(
          DioExceptionType.connectionError,
          cause: const SocketException('Connection refused'),
        ),
        (l) => l.networkConnectionError,
      ),
      'TLS handshake': (
        dioError(
          DioExceptionType.unknown,
          cause: const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
        ),
        (l) => l.networkTlsError,
      ),
      'bad certificate': (
        dioError(DioExceptionType.badCertificate),
        (l) => l.networkTlsError,
      ),
      'HTTP 403': (
        dioError(DioExceptionType.badResponse, statusCode: 403),
        (l) => l.networkAccessDeniedError(403),
      ),
      'HTTP 404': (
        dioError(DioExceptionType.badResponse, statusCode: 404),
        (l) => l.networkNotFoundError(404),
      ),
      'HTTP 429': (
        dioError(DioExceptionType.badResponse, statusCode: 429),
        (l) => l.networkRateLimitedError,
      ),
      'HTTP 502': (
        dioError(DioExceptionType.badResponse, statusCode: 502),
        (l) => l.networkServerError(502),
      ),
      'HTTP 400': (
        dioError(DioExceptionType.badResponse, statusCode: 400),
        (l) => l.networkBadResponseError(400),
      ),
    };
    for (final MapEntry(key: name, value: (error, expected)) in cases.entries) {
      test(name, () {
        expect(
          networkErrorMessage(error, appLocalizations),
          expected(appLocalizations),
        );
      });
    }
  });

  test('keeps the detail of an unclassified Dio failure', () {
    final error = DioException(
      requestOptions: RequestOptions(path: '/'),
      error: const FormatException('bad body'),
      message: 'bad body',
    );
    expect(
      networkErrorMessage(error, appLocalizations),
      appLocalizations.networkRequestFailed('bad body'),
    );
  });

  test('leaves bare socket and timeout errors to the caller', () {
    expect(
      networkErrorMessage(const SocketException('refused'), appLocalizations),
      isNull,
    );
    expect(
      networkErrorMessage(TimeoutException('core'), appLocalizations),
      isNull,
    );
    expect(networkErrorMessage(StateError('boom'), appLocalizations), isNull);
  });

  test('maps WebDAV status failures like any HTTP response', () {
    expect(
      networkErrorMessage(
        const DAVException(method: 'PUT', path: '/a', statusCode: 401),
        appLocalizations,
      ),
      appLocalizations.networkAccessDeniedError(401),
    );
  });

  test('maps Core request failures by their reason and status', () {
    expect(
      networkErrorMessage(
        const CoreMethodException(
          code: 'request_bad_response',
          message: '403 Forbidden',
          details: {'providerName': 'sub', 'statusCode': 403},
        ),
        appLocalizations,
      ),
      appLocalizations.networkAccessDeniedError(403),
    );
    expect(
      networkErrorMessage(
        const CoreMethodException(
          code: 'request_bad_response',
          message: '503 Service Unavailable',
        ),
        appLocalizations,
      ),
      appLocalizations.networkServerError(503),
    );
    expect(
      networkErrorMessage(
        const CoreMethodException(
          code: 'request_error',
          message: 'context deadline exceeded',
          details: {'reason': 'timeout'},
        ),
        appLocalizations,
      ),
      appLocalizations.networkTimeoutError,
    );
    expect(
      networkErrorMessage(
        const CoreMethodException(code: 'request_error', message: 'odd'),
        appLocalizations,
      ),
      appLocalizations.networkRequestFailed('odd'),
    );
  });

  test('uses the Core message for non-request failures', () {
    expect(
      userFacingErrorMessage(
        const CoreMethodException(
          code: 'provider_update_error',
          message: 'proxy 0: unsupported type',
        ),
        appLocalizations,
      ),
      'proxy 0: unsupported type',
    );
  });

  test('says the Core is not running when it cannot be reached', () {
    for (final code in const [
      'core_unavailable',
      'transport_disconnected',
      'transport_error',
    ]) {
      expect(
        userFacingErrorMessage(
          CoreMethodException(code: code, message: 'Core is not connected'),
          appLocalizations,
        ),
        'The core is not running. Try again once it has started.',
        reason: code,
      );
    }
    expect(
      userFacingErrorMessage(
        const CoreMethodException(code: 'core_unavailable', message: ''),
        lookupAppLocalizations(const Locale('zh')),
      ),
      '核心未运行，请在核心启动后重试',
    );
  });

  group('a Core start that fails', () {
    DesktopCoreFailure wrapped(Object cause) => DesktopCoreFailure(
      code: 'start_failed',
      phase: DesktopCorePhase.starting,
      revision: 1,
      cause: cause,
    );

    test('says what its cause would say', () {
      const unavailable = CoreMethodException(
        code: 'core_unavailable',
        message: 'Core is not connected',
      );
      const refused = CoreMethodException(code: 'io', message: 'pipe reset');

      for (final cause in [unavailable, refused]) {
        expect(
          userFacingErrorMessage(wrapped(cause), appLocalizations),
          userFacingErrorMessage(cause, appLocalizations),
        );
      }
    });

    test('calls a Core that never answers unavailable', () {
      final silent = TimeoutException('Core method core.hello timed out');

      expect(
        userFacingErrorMessage(silent, appLocalizations),
        appLocalizations.coreUnavailableTip,
      );
      expect(
        userFacingErrorMessage(wrapped(silent), appLocalizations),
        appLocalizations.coreUnavailableTip,
      );
    });
  });

  group('a lost Core session', () {
    test('says the connection is gone when it has no cause', () {
      expect(
        coreSessionLostMessage(null, appLocalizations),
        'The app lost its connection to the core',
      );
      expect(
        coreSessionLostMessage(
          null,
          lookupAppLocalizations(const Locale('zh')),
        ),
        '应用与核心的连接已断开',
      );
    });

    test('adds the cause in the words used for any error', () {
      expect(
        coreSessionLostMessage(
          const CoreMethodException(code: 'io', message: 'pipe reset'),
          appLocalizations,
        ),
        'The app lost its connection to the core: pipe reset [io]',
      );
    });
  });

  test('classifies wrapped desktop handshake failures', () {
    String reason(Object cause) => coreStopReason(
      DesktopCoreFailure(
        code: 'start_failed',
        phase: DesktopCorePhase.starting,
        revision: 1,
        cause: cause,
      ),
      appLocalizations,
    );

    final tip = appLocalizations.coreUnavailableTip;
    final unsupported = CoreMethodException.fromError({
      'message': 'this core speaks protocol 1, the client 2..2',
      'data': {'kind': 'unsupported', 'capability': 'protocol'},
    });
    for (final (error, expected) in [
      (unsupported, '${unsupported.message} [unsupported]'),
      (TimeoutException('hello'), '$tip [timeout]'),
      (
        const CoreMethodException(code: 'transport_error', message: 'closed'),
        '$tip [transport_error]',
      ),
    ]) {
      expect(reason(error), expected);
      expect(coreStopReason(error, appLocalizations), expected);
    }
  });

  group('policy-blocked Core launch', () {
    const blocked = DesktopCoreFailure(
      code: 'start_failed',
      phase: DesktopCorePhase.starting,
      revision: 1,
      cause: HelperException(
        code: 'processLaunchFailed',
        message: 'spawn failed',
        details: {'osError': 577},
      ),
    );

    tearDown(() {
      smartAppControlStateReader = readSmartAppControlState;
    });

    test('names Smart App Control when it is on', () {
      smartAppControlStateReader = () => SmartAppControlState.on;

      expect(
        coreStopReason(blocked, appLocalizations),
        appLocalizations.coreBlockedBySmartAppControlTip,
      );
    });

    test('names the generic policy with its error code otherwise', () {
      smartAppControlStateReader = () => SmartAppControlState.off;

      expect(
        userFacingErrorMessage(blocked, appLocalizations),
        appLocalizations.coreBlockedByPolicyTip(577),
      );
    });

    test('leaves other start failures on the raw description', () {
      smartAppControlStateReader = () => SmartAppControlState.on;
      const timedOut = DesktopCoreFailure(
        code: 'start_failed',
        phase: DesktopCorePhase.starting,
        revision: 1,
        cause: HelperException(
          code: 'transportError',
          message: 'Helper start request failed',
        ),
      );

      expect(
        userFacingErrorMessage(timedOut, appLocalizations),
        timedOut.toString(),
      );
    });
  });
}
