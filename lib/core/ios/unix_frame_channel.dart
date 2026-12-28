import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:fl_clash/core/api/frame_channel.dart';
import 'package:fl_clash/core/desktop/ipc_auth.dart';
import 'package:fl_clash/plugins/ios_tunnel_access.dart';

/// The app's session with the tunnel's core, over the socket the tunnel
/// listens on in the app group. Frames are a little-endian u32 length and the
/// body, the handshake's included.
final class UnixFrameChannel implements SessionFrameChannel {
  final Future<TunnelAccess> Function() _access;
  final Duration _handshakeTimeout;
  final int _maxFrame;
  final StreamController<Uint8List> _frames =
      StreamController<Uint8List>.broadcast();
  final StreamController<ChannelEvent> _events =
      StreamController<ChannelEvent>.broadcast();
  int _generation = 0;
  _Dial? _dial;
  _Dial? _live;

  UnixFrameChannel({
    required Future<TunnelAccess> Function() access,
    Duration handshakeTimeout = const Duration(seconds: 5),
    int maxFrame = 64 << 20,
  }) : _access = access,
       _handshakeTimeout = handshakeTimeout,
       _maxFrame = maxFrame;

  @override
  Stream<Uint8List> get frames => _frames.stream;

  @override
  Stream<ChannelEvent> get events => _events.stream;

  @override
  int? get generation => _live?.generation;

  @override
  void connect() {
    if (_dial != null) {
      return;
    }
    final dial = _dial = _Dial(++_generation);
    unawaited(_open(dial));
  }

  Future<void> _open(_Dial dial) async {
    try {
      final access = await _access();
      final socket = await Socket.connect(
        InternetAddress(access.socket, type: InternetAddressType.unix),
        0,
        timeout: _handshakeTimeout,
      );
      if (_dial != dial) {
        socket.destroy();
        return;
      }
      dial.socket = socket;
      // A reset peer fails the sink as well as the stream.
      unawaited(socket.done.then<void>((_) {}, onError: (_) {}));
      final reader = _FrameReader(IpcInitiator.replyLength);
      final reply = Completer<Uint8List>();
      dial.subscription = socket.listen(
        (bytes) {
          try {
            for (final frame in reader.add(bytes)) {
              if (!reply.isCompleted) {
                reply.complete(frame);
                reader.limit = _maxFrame;
              } else if (_live == dial) {
                _frames.add(frame);
              }
            }
          } on FormatException catch (error) {
            _end(dial, error);
          }
        },
        onError: (Object error) => _end(dial, error),
        onDone: () => _end(dial, const SocketException('the tunnel closed')),
        cancelOnError: true,
      );
      final initiator = IpcInitiator(access.token);
      socket.add(_framed(initiator.opening()));
      final answer = initiator.answer(
        await reply.future.timeout(_handshakeTimeout),
      );
      if (_dial != dial) {
        return;
      }
      socket.add(_framed(answer));
      _live = dial;
      _events.add(ChannelConnected(dial.generation));
    } catch (error) {
      _end(dial, error);
    }
  }

  void _end(_Dial dial, Object? error) {
    if (_dial != dial) {
      return;
    }
    _dial = null;
    _live = null;
    dial.close();
    if (!_events.isClosed) {
      _events.add(ChannelDisconnected(dial.generation, error: error));
    }
  }

  @override
  void disconnect([Object? error]) {
    final dial = _dial;
    if (dial != null) {
      _end(dial, error);
    }
  }

  @override
  Future<int> waitUntilConnected(Duration timeout) {
    final live = generation;
    if (live != null) {
      return Future.value(live);
    }
    return events
        .firstWhere((event) => event is ChannelConnected)
        .then((event) => (event as ChannelConnected).generation)
        .timeout(timeout);
  }

  @override
  void send(List<int> frame) {
    final live = _live;
    if (live == null) {
      throw StateError('The tunnel core session is closed');
    }
    live.socket!.add(_framed(frame));
  }

  @override
  Future<void> close() async {
    disconnect();
    await _frames.close();
    await _events.close();
  }
}

final class _Dial {
  final int generation;
  Socket? socket;
  StreamSubscription<Uint8List>? subscription;

  _Dial(this.generation);

  void close() {
    unawaited(subscription?.cancel());
    socket?.destroy();
  }
}

Uint8List _framed(List<int> body) {
  final framed = Uint8List(4 + body.length);
  ByteData.sublistView(framed).setUint32(0, body.length, Endian.little);
  framed.setRange(4, framed.length, body);
  return framed;
}

/// Gathers bytes until whole frames are in, refusing one longer than [limit],
/// which is the handshake's until it is done.
final class _FrameReader {
  int limit;
  final BytesBuilder _pending = BytesBuilder(copy: false);

  _FrameReader(this.limit);

  List<Uint8List> add(List<int> bytes) {
    _pending.add(bytes);
    var buffer = _pending.takeBytes();
    final frames = <Uint8List>[];
    while (buffer.length >= 4) {
      final length = ByteData.sublistView(
        buffer,
        0,
        4,
      ).getUint32(0, Endian.little);
      if (length > limit) {
        throw FormatException('a frame of $length bytes is over $limit');
      }
      if (buffer.length < 4 + length) {
        break;
      }
      frames.add(Uint8List.sublistView(buffer, 4, 4 + length));
      buffer = Uint8List.sublistView(buffer, 4 + length);
    }
    _pending.add(buffer);
    return frames;
  }
}
