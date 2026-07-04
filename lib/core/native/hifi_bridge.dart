// ============================================================
// hifi_bridge.dart — Puente FFI puro hacia libhifi_engine.so
// Ubicación: lib/core/native/hifi_bridge.dart
//
// REGLA DE ORO DE ESTE ARCHIVO:
//  Esta clase NO sabe nada de Flutter, widgets, ni pantallas.
//  Su única responsabilidad es traducir llamadas Dart a las
//  funciones extern "C" expuestas por native_bridge.cpp.
//  Si algún día cambias el motor (otro formato, otro backend de
//  audio), este es el ÚNICO archivo Dart que debería tocarse.
//
// GARANTÍA DE CALIDAD DE AUDIO — IMPORTANTE:
//  Esta clase es un espejo 1:1 de las funciones nativas. No agrega,
//  no quita, no reinterpreta valores de audio. Los nombres de
//  símbolo ('encender_motor_hifi', 'obtener_posicion_ms', etc.)
//  son EXACTAMENTE los mismos que en native_bridge.cpp — si algún
//  nombre no coincide letra por letra, el lookupFunction fallará
//  en tiempo de ejecución (silenciosamente capturado por los
//  try/catch, devolviendo valores neutros). Cualquier cambio a
//  este archivo debe verificarse contra native_bridge.cpp.
//
// [FIX] Antes, 3 de estos métodos (dispositivoSalida, sampleRateReal,
//  formatoReal) hacían lookupFunction() en CADA llamada, a diferencia
//  del resto que lo cachea una sola vez con `late final`. Se corrigió
//  para que las 12 funciones sigan el mismo patrón — no afecta calidad
//  de audio (son solo funciones de información/diagnóstico, no tocan
//  el pipeline de decodificación ni el stream de Oboe), pero sí hace
//  el bridge más rápido y consistente.
// ============================================================
import 'dart:ffi' hide Size;
import 'package:ffi/ffi.dart';

// ── Typedefs de las firmas C ────────────────────────────────────
typedef _EncenderC = Int32 Function(Pointer<Utf8>);
typedef _VoidC = Void Function();
typedef _IntC = Int32 Function();
typedef _SeekC = Void Function(Int32);
typedef _StringC = Pointer<Utf8> Function();

class HiFiBridge {
  HiFiBridge._();
  static final HiFiBridge instance = HiFiBridge._();

  late final DynamicLibrary _lib = DynamicLibrary.open('libhifi_engine.so');

  // ── Símbolos cacheados una sola vez (todos, sin excepción) ─────
  late final int Function(Pointer<Utf8>) _fnEncender = _lib
      .lookupFunction<_EncenderC, int Function(Pointer<Utf8>)>(
        'encender_motor_hifi',
      );

  late final void Function() _fnApagar = _lib
      .lookupFunction<_VoidC, void Function()>('apagar_motor_hifi');

  late final void Function() _fnPausar = _lib
      .lookupFunction<_VoidC, void Function()>('pausar_motor_hifi');

  late final void Function() _fnReanudar = _lib
      .lookupFunction<_VoidC, void Function()>('reanudar_motor_hifi');

  late final int Function() _fnPosicion = _lib
      .lookupFunction<_IntC, int Function()>('obtener_posicion_ms');

  late final int Function() _fnCarga = _lib
      .lookupFunction<_IntC, int Function()>('obtener_progreso_carga_ms');

  late final void Function(int) _fnSeek = _lib
      .lookupFunction<_SeekC, void Function(int)>('saltar_a_posicion_ms');

  late final int Function() _fnActivo = _lib
      .lookupFunction<_IntC, int Function()>('motor_esta_reproduciendo');

  late final int Function() _fnYaSonando = _lib
      .lookupFunction<_IntC, int Function()>('motor_ya_esta_sonando');

  late final int Function() _fnSampleRate = _lib
      .lookupFunction<_IntC, int Function()>('obtener_sample_rate_stream');

  // [FIX] Antes se resolvían en cada llamada; ahora cacheados igual
  // que el resto — mismo comportamiento, más rápido y consistente.
  late final Pointer<Utf8> Function() _fnFormato = _lib
      .lookupFunction<_StringC, Pointer<Utf8> Function()>(
        'obtener_formato_stream',
      );

  late final Pointer<Utf8> Function() _fnDispositivo = _lib
      .lookupFunction<_StringC, Pointer<Utf8> Function()>(
        'obtener_dispositivo_salida',
      );

  // ════════════════════════════════════════════════════════════
  // API pública — cada método envuelto en try/catch para que un
  // fallo de FFI (símbolo no encontrado, librería no cargada) no
  // tumbe la app entera; degrada a un valor neutro en su lugar.
  // ════════════════════════════════════════════════════════════

  /// Inicia la carga progresiva y reproducción de un archivo.
  /// Retorna 1 si la carga se inició correctamente, código negativo
  /// en caso de error. Ver [S1] en hifi_engine.cpp para el detalle
  /// del streaming progresivo (colchón inicial ~900ms).
  int reproducir(String ruta) {
    try {
      final ptr = ruta.toNativeUtf8();
      final resultado = _fnEncender(ptr);
      malloc.free(ptr);
      return resultado;
    } catch (_) {
      return -99;
    }
  }

  void detener() {
    try {
      _fnApagar();
    } catch (_) {}
  }

  /// Pausa real vía Oboe requestPause() — NO recarga el archivo,
  /// NO pierde posición, NO pierde calidad. [C6] en hifi_engine.cpp.
  void pausar() {
    try {
      _fnPausar();
    } catch (_) {}
  }

  /// Reanuda desde la misma posición en RAM, sin re-decodificar.
  void reanudar() {
    try {
      _fnReanudar();
    } catch (_) {}
  }

  int posMs() {
    try {
      return _fnPosicion();
    } catch (_) {
      return 0;
    }
  }

  int cargaMs() {
    try {
      return _fnCarga();
    } catch (_) {
      return 0;
    }
  }

  void seekMs(int ms) {
    try {
      _fnSeek(ms);
    } catch (_) {}
  }

  bool activo() {
    try {
      return _fnActivo() == 1;
    } catch (_) {
      return false;
    }
  }

  /// true en cuanto el colchón inicial de streaming progresivo
  /// (~900ms) ya se decodificó y el DAC empezó a sonar.
  bool yaSonando() {
    try {
      return _fnYaSonando() == 1;
    } catch (_) {
      return false;
    }
  }

  /// Sample rate REAL del stream de Oboe abierto (puede diferir del
  /// nominal del archivo si el DAC forzó fallback a modo compartido).
  int sampleRateReal() {
    try {
      return _fnSampleRate();
    } catch (_) {
      return 0;
    }
  }

  /// Formato de muestra real ("Float32", "PCM 16bit", etc.)
  String formatoReal() {
    try {
      final ptr = _fnFormato();
      if (ptr == nullptr) return 'Float32';
      return ptr.toDartString();
    } catch (_) {
      return 'Float32';
    }
  }

  /// Nombre/identificador del dispositivo de salida activo + modo
  /// (Exclusivo = Bit-Perfect real / Compartido = Android mezclando).
  String dispositivoSalida() {
    try {
      final ptr = _fnDispositivo();
      if (ptr == nullptr) return 'Desconocido';
      final str = ptr.toDartString();
      return str.isEmpty ? 'Salida por defecto' : str;
    } catch (_) {
      return 'DAC interno';
    }
  }
}
