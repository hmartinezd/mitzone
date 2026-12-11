import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Drops Flutter's generic click requests while preserving semantics, haptics,
/// and other platform services.
class MitzoneBinding extends WidgetsFlutterBinding {
  @override
  BinaryMessenger createBinaryMessenger() =>
      QuietUiMessenger(super.createBinaryMessenger());
}

class QuietUiMessenger extends BinaryMessenger {
  const QuietUiMessenger(this._delegate);

  final BinaryMessenger _delegate;
  static final _codec = SystemChannels.platform.codec;

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (channel == SystemChannels.platform.name &&
        message != null &&
        _codec.decodeMethodCall(message).method == 'SystemSound.play') {
      return Future.value(_codec.encodeSuccessEnvelope(null));
    }
    return _delegate.send(channel, message);
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) =>
      _delegate.setMessageHandler(channel, handler);

  @override
  Future<void> handlePlatformMessage(
    String channel,
    ByteData? data,
    PlatformMessageResponseCallback? callback,
  ) =>
      // ignore: deprecated_member_use
      _delegate.handlePlatformMessage(channel, data, callback);
}
