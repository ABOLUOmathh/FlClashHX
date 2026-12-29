import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/core/desktop/ipc_auth.dart';
import 'package:fl_clash/core/ios/unix_frame_channel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart';

const _token = '0123456789abcdef0123456789abcdef';

Uint8List _framed(List<int> body) {
  final header = ByteData(4)..setUint32(0, body.length, Endian.little);
  return Uint8List.fromList([...header.buffer.asUint8List(), ...body]);
}

/// Plays the tunnel's core: listens, answers the handshake, then hands every
/// frame it reads to [onFrame].
final class _Listener {
  final ServerSocket server;
  final String token;
  final void Function(Socket socket, List<int> frame)? onFrame;
  final List<Socket> sockets = [];

  _Listener(this.server, this.token, this.onFrame) {
    server.listen(_serve);
  }

  static Future<_Listener> bind(
    String path, {
    String token = _token,
    void Function(Socket socket, List<int> frame)? onFrame,
  }) async {
    final server = await ServerSocket.bind(
      InternetAddress(path, type: InternetAddressType.unix),
      0,
    );
    return _Listener(server, token, onFrame);
  }

  void _serve(Socket socket) {
    sockets.add(socket);
    final handshake = IpcHandshake(token);
    var buffer = <int>[];
    socket.listen((bytes) {
      buffer.addAll(bytes);
      while (buffer.length >= 4) {
        final length = ByteData.sublistView(
          Uint8List.fromList(buffer.sublist(0, 4)),
        ).getUint32(0, Endian.little);
        if (buffer.length < 4 + length) {
          return;
        }
        final frame = buffer.sublist(4, 4 + length);
        buffer = buffer.sublist(4 + length);
        if (!handshake.isComplete) {
          try {
            final reply = handshake.receive(frame);
            if (reply != null) {
              socket.add(_framed(reply));
            }
          } on IpcAuthException {
            socket.destroy();
          }
          continue;
        }
        onFrame?.call(socket, frame);
      }
    }, onError: (_) {});
  }

  Future<void> close() async {
    for (final socket in sockets) {
      socket.destroy();
    }
    await server.close();
  }
}

void main() {
  late Directory root;
  late String path;

  setUp(() {
    root = Directory.systemTemp.createTempSync('unix_channel_');
    path = join(root.path, 's');
  });

  tearDown(() => root.deleteSync(recursive: true));

  UnixFrameChannel channel({int maxFrame = 64 << 20}) => UnixFrameChannel(
    access: () async => (socket: path, token: _token),
    maxFrame: maxFrame,
  );

  test(
    'a unix channel proves the token and carries frames both ways',
    () async {
      final listener = await _Listener.bind(
        path,
        onFrame: (socket, frame) => socket.add(_framed(frame)),
      );
      addTearDown(listener.close);
      final unix = channel();
      addTearDown(unix.close);

      unix.connect();
      final generation = await unix.waitUntilConnected(
        const Duration(seconds: 5),
      );
      final echoed = unix.frames.first;
      unix.send(utf8.encode('{"method":"core.hello"}'));

      expect(generation, 1);
      expect(unix.generation, 1);
      expect(utf8.decode(await echoed), '{"method":"core.hello"}');
    },
  );

  test('a frame split into many chunks reads once', () async {
    final big = Uint8List.fromList(
      List.generate(4 << 20, (index) => index % 251),
    );
    final tail = _framed(utf8.encode('tail'));
    final listener = await _Listener.bind(
      path,
      onFrame: (socket, _) async {
        final framed = _framed(big);
        for (var at = 0; at < framed.length; at += 64 << 10) {
          socket.add(
            Uint8List.sublistView(
              framed,
              at,
              min(at + (64 << 10), framed.length),
            ),
          );
          await socket.flush();
        }
        socket.add(tail.sublist(0, 2));
        await socket.flush();
        socket.add(tail.sublist(2));
      },
    );
    addTearDown(listener.close);
    final unix = channel();
    addTearDown(unix.close);
    unix.connect();
    await unix.waitUntilConnected(const Duration(seconds: 5));
    final frames = unix.frames.take(2).toList();

    unix.send([1]);

    final [first, second] = await frames;
    expect(first.length, big.length);
    expect(first, big);
    expect(utf8.decode(second), 'tail');
  });

  test('a listener that does not know the token is never connected', () async {
    final listener = await _Listener.bind(
      path,
      token: 'fedcba9876543210fedcba9876543210',
    );
    addTearDown(listener.close);
    final unix = channel();
    addTearDown(unix.close);
    final ended = unix.events.firstWhere((it) => it is ChannelDisconnected);

    unix.connect();

    expect((await ended as ChannelDisconnected).error, isA<IpcAuthException>());
    expect(unix.generation, isNull);
    expect(() => unix.send([1]), throwsStateError);
  });

  test('a listener that closes is a disconnect of that generation', () async {
    final listener = await _Listener.bind(path);
    addTearDown(listener.close);
    final unix = channel();
    addTearDown(unix.close);
    unix.connect();
    final generation = await unix.waitUntilConnected(
      const Duration(seconds: 5),
    );
    final ended = unix.events.firstWhere((it) => it is ChannelDisconnected);

    for (final socket in listener.sockets) {
      socket.destroy();
    }

    expect((await ended as ChannelDisconnected).generation, generation);
    expect(unix.generation, isNull);
  });

  test('a frame longer than the limit ends the connection', () async {
    final listener = await _Listener.bind(
      path,
      onFrame: (socket, _) => socket.add(_framed(List.filled(17, 0))),
    );
    addTearDown(listener.close);
    final unix = channel(maxFrame: 16);
    addTearDown(unix.close);
    unix.connect();
    await unix.waitUntilConnected(const Duration(seconds: 5));
    final ended = unix.events.firstWhere((it) => it is ChannelDisconnected);

    unix.send([1]);

    expect(await ended, isA<ChannelDisconnected>());
    expect(unix.generation, isNull);
  });

  test('no listener at the socket is a disconnect, not a hang', () async {
    final unix = channel();
    addTearDown(unix.close);
    final ended = unix.events.firstWhere((it) => it is ChannelDisconnected);

    unix.connect();

    expect(
      await ended.timeout(const Duration(seconds: 5)),
      isA<ChannelDisconnected>(),
    );
    await expectLater(
      unix.waitUntilConnected(const Duration(milliseconds: 50)),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('a second connect after a lost one opens the next generation', () async {
    final listener = await _Listener.bind(path);
    addTearDown(listener.close);
    final unix = channel();
    addTearDown(unix.close);
    unix.connect();
    await unix.waitUntilConnected(const Duration(seconds: 5));
    unix.disconnect();

    unix.connect();

    expect(await unix.waitUntilConnected(const Duration(seconds: 5)), 2);
  });
}
