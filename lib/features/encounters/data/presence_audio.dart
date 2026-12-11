import 'package:flutter/services.dart';

enum PresenceSound { activate, stop }

const presenceAudioChannel = MethodChannel('com.venkoi.mitzone/presence_audio');

Future<void> playPresenceSound(PresenceSound sound) =>
    presenceAudioChannel.invokeMethod<void>(sound.name);
