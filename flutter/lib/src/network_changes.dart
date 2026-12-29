import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One event each time the device's network may have changed. Empty except on Android.
final networkChangesProvider = Provider<Stream<void>>((_) => Platform.isAndroid
    ? const EventChannel('lattice/network_changes').receiveBroadcastStream()
    : const Stream<void>.empty());
