import 'dart:async';
import 'dart:ffi';

import 'package:ffi/ffi.dart';
import 'package:mangayomi/utils/app_mpv.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as generated;

/// A decoder with no picture blocks mpv for good, never wait on it
class PatientMpv extends AppMpv {
  PatientMpv({required super.configuration}) {
    observedEvents[generated.mpv_event_id.MPV_EVENT_GET_PROPERTY_REPLY] =
        _onAnswer;
  }

  final _asked = <int, Completer<String>>{};
  var _asks = 0;
  final _decoder = NewDecoder();

  @override
  Future<void> setProperty(
    String property,
    String value, {
    bool waitForInitialization = true,
  }) {
    Future<void> set(String name, String to) => command([
      'set',
      name,
      to,
    ], waitForInitialization: waitForInitialization);
    if (property != 'vo' && property != 'hwdec') return set(property, value);
    return _decoder.through(
      property,
      value,
      set: set,
      get: (name) =>
          getProperty(name, waitForInitialization: waitForInitialization),
    );
  }

  @override
  Future<String> getProperty(
    String property, {
    bool waitForInitialization = true,
  }) async {
    if (waitForInitialization) {
      await waitForPlayerInitialization;
      await waitForVideoControllerInitializationIfAttached;
    }
    if (disposed) return '';
    final ask = ++_asks;
    final answer = _asked[ask] = Completer<String>();
    final name = property.toNativeUtf8();
    final sent = mpv.mpv_get_property_async(
      ctx,
      ask,
      name.cast(),
      generated.mpv_format.MPV_FORMAT_STRING,
    );
    malloc.free(name);
    if (sent < 0) _asked.remove(ask)?.complete('');
    return answer.future;
  }

  Future<void> _onAnswer(Pointer<generated.mpv_event> event) async {
    final answer = _asked.remove(event.ref.reply_userdata);
    if (answer == null) return;
    final property = event.ref.data.cast<generated.mpv_event_property>();
    final has =
        event.ref.error >= 0 &&
        property != nullptr &&
        property.ref.format == generated.mpv_format.MPV_FORMAT_STRING;
    answer.complete(
      has ? property.ref.data.cast<Pointer<Utf8>>().value.toDartString() : '',
    );
  }

  @override
  Future<void> dispose({bool synchronized = true}) async {
    await super.dispose(synchronized: synchronized);
    for (final answer in _asked.values) {
      answer.complete('');
    }
    _asked.clear();
  }
}

/// Some phones show nothing if a new decoder starts mid-scene
class NewDecoder {
  String? _waiting;

  Future<void> through(
    String property,
    String value, {
    required Future<void> Function(String name, String value) set,
    required Future<String> Function(String name) get,
  }) async {
    if (int.tryParse(await get('vid')) != null) {
      _waiting = await get('options/vid');
      await set('vid', 'no');
    }
    await set(property, value);
    if (property == 'vo' && value == 'null') return;
    final waiting = _waiting;
    _waiting = null;
    if (waiting != null && await get('vid') == 'no') {
      await set('vid', waiting);
    }
  }
}
