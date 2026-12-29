import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math';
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
/// which is the handshake's until it is done. Each frame is copied once,
/// however many reads brought it.
final class _FrameReader {
  int limit;
  final ListQueue<Uint8List> _chunks = ListQueue();
  int _buffered = 0;

  _FrameReader(this.limit);

  List<Uint8List> add(List<int> bytes) {
    if (bytes.isNotEmpty) {
      _chunks.add(bytes is Uint8List ? bytes : Uint8List.fromList(bytes));
      _buffered += bytes.length;
    }
    final frames = <Uint8List>[];
    while (_buffered >= 4) {
      final length = ByteData.sublistView(_peek(4)).getUint32(0, Endian.little);
      if (length > limit) {
        throw FormatException('a frame of $length bytes is over $limit');
      }
      if (_buffered < 4 + length) {
        break;
      }
      frames.add(Uint8List.sublistView(_take(4 + length), 4));
    }
    return frames;
  }

  Uint8List _peek(int count) {
    final first = _chunks.first;
    if (first.length >= count) {
      return Uint8List.sublistView(first, 0, count);
    }
    final out = Uint8List(count);
    var at = 0;
    for (final chunk in _chunks) {
      final part = min(chunk.length, count - at);
      out.setRange(at, at + part, chunk);
      at += part;
      if (at == count) {
        break;
      }
    }
    return out;
  }

  Uint8List _take(int count) {
    final out = Uint8List(count);
    var at = 0;
    while (at < count) {
      final chunk = _chunks.removeFirst();
      final part = min(chunk.length, count - at);
      out.setRange(at, at + part, chunk);
      at += part;
      if (part < chunk.length) {
        _chunks.addFirst(Uint8List.sublistView(chunk, part));
      }
    }
    _buffered -= count;
    return out;
  }
}
