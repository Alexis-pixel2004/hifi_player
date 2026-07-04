// ============================================================
// playback_controller.dart — Orquestación de reproducción
// Ubicación: lib/presentation/controllers/playback_controller.dart
//
// QUÉ ES ESTO:
//  Toda la lógica que antes vivía dentro del State de HomeScreen
//  (el Timer de polling, el ValueNotifier<PlaybackState>, y los
//  métodos reproducir/pausar/siguiente/anterior/seek) vive aquí,
//  en una clase independiente de cualquier widget.
//
// [SEPARACIÓN DE COLA] Este controller YA NO contiene la lista de
//  canciones ni la lógica de reordenar/eliminar — eso vive en
//  QueueController, que se recibe aquí como dependencia. Este
//  controller solo le PREGUNTA a la cola "¿cuál sigue?" cuando
//  necesita avanzar, pero no sabe cómo se calculó esa respuesta.
//  Esto es composición: PlaybackController orquesta el audio,
//  QueueController es dueño del orden de las canciones.
//
// POR QUÉ IMPORTA:
//  Antes, SOLO HomeScreen podía controlar la reproducción, porque
//  toda la lógica estaba atrapada en su State. Con este controller,
//  CUALQUIER widget puede escuchar `PlaybackController.playback` o
//  llamar a sus métodos, sin importar dónde esté en el árbol.
//
// GARANTÍA DE CALIDAD DE AUDIO — IMPORTANTE:
//  La lógica de reproducirCancion/togglePlayPause/timer es idéntica
//  a la versión anterior — mismo streaming progresivo (colchón
//  inicial ~900ms), misma pausa real vía Oboe (sin recargar el
//  archivo), mismo timer diferencial. El único cambio real es que
//  siguiente()/anterior() ahora consultan a QueueController en vez
//  de calcular el índice ellas mismas — la fórmula es la misma,
//  solo cambió dónde vive.
// ============================================================
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../../core/native/hifi_bridge.dart';
import 'queue_controller.dart';

// ════════════════════════════════════════════════════════════════
// Estado de reproducción — parte del "dominio" de reproducción,
// no de una pantalla específica.
// ════════════════════════════════════════════════════════════════
class PlaybackState {
  final int idActual;
  final String titulo;
  final String artista;
  final int duracionMs;
  final int posicionMs;
  final bool reproduciendo;
  final bool pausado;
  final String estadoDAC;

  const PlaybackState({
    this.idActual = 0,
    this.titulo = '',
    this.artista = '',
    this.duracionMs = 1,
    this.posicionMs = 0,
    this.reproduciendo = false,
    this.pausado = false,
    this.estadoDAC = 'DAC en espera',
  });

  PlaybackState copyWith({
    int? idActual,
    String? titulo,
    String? artista,
    int? duracionMs,
    int? posicionMs,
    bool? reproduciendo,
    bool? pausado,
    String? estadoDAC,
  }) => PlaybackState(
    idActual: idActual ?? this.idActual,
    titulo: titulo ?? this.titulo,
    artista: artista ?? this.artista,
    duracionMs: duracionMs ?? this.duracionMs,
    posicionMs: posicionMs ?? this.posicionMs,
    reproduciendo: reproduciendo ?? this.reproduciendo,
    pausado: pausado ?? this.pausado,
    estadoDAC: estadoDAC ?? this.estadoDAC,
  );
}

class PlaybackController {
  PlaybackController({required this.queue, HiFiBridge? bridge})
    : _bridge = bridge ?? HiFiBridge.instance;

  final HiFiBridge _bridge;

  /// [SEPARACIÓN DE COLA] Dependencia inyectada — este controller
  /// no crea su propia cola, recibe la que HomeScreen instancia.
  final QueueController queue;

  // ── Estado de reproducción ──────────────────────────────────────
  final ValueNotifier<PlaybackState> playback = ValueNotifier(
    const PlaybackState(),
  );

  Timer? _timer;

  // ════════════════════════════════════════════════════════════════
  // REPRODUCIR
  // ════════════════════════════════════════════════════════════════
  Future<void> reproducirCancion(SongModel c) async {
    if (c.data == null) return;
    _timer?.cancel();
    _bridge.detener();

    // [PERF] Solo actualiza el notifier, ningún widget completo se
    // reconstruye salvo los que escuchan explícitamente este notifier.
    playback.value = playback.value.copyWith(
      idActual: c.id,
      titulo: c.title,
      artista: c.artist ?? 'Artista desconocido',
      duracionMs: (c.duration ?? 1).clamp(1, 999999999),
      posicionMs: 0,
      reproduciendo: false,
      pausado: false,
      // [S1] El colchón inicial dura ~900ms, así que este mensaje es breve
      estadoDAC: 'Iniciando…',
    );

    final res = _bridge.reproducir(c.data!);
    if (res == 1) {
      // [S1] No esperamos a que termine de cargar todo el archivo.
      // El motor abre el DAC en cuanto el colchón inicial está listo;
      // el timer detectará yaSonando() y actualizará el estado solo.
      _iniciarTimer();
    } else {
      playback.value = playback.value.copyWith(estadoDAC: 'Error motor ($res)');
    }
  }

  // ════════════════════════════════════════════════════════════════
  // PAUSA REAL — NO recarga el archivo, NO pierde posición ni calidad.
  // ════════════════════════════════════════════════════════════════
  void togglePlayPause() {
    final st = playback.value;
    if (st.reproduciendo) {
      _bridge.pausar();
      playback.value = st.copyWith(reproduciendo: false, pausado: true);
    } else if (st.pausado) {
      _bridge.reanudar();
      playback.value = st.copyWith(reproduciendo: true, pausado: false);
    }
  }

  // ════════════════════════════════════════════════════════════════
  // TIMER DIFERENCIAL — solo escribe si algo realmente cambió.
  //
  // NOTA: el chequeo `if (!mounted) return` del State original ya no
  // aplica aquí. El equivalente de seguridad es que dispose() cancela
  // _timer explícitamente, así que nunca sigue corriendo después de
  // que el controller se descarta.
  // ════════════════════════════════════════════════════════════════
  void _iniciarTimer() {
    _timer?.cancel();
    bool yaConfirmoSonando = false;

    _timer = Timer.periodic(const Duration(milliseconds: 150), (_) {
      final nPos = _bridge.posMs();
      final nAct = _bridge.activo();
      final st = playback.value;

      // [S1] Solo comprobamos yaSonando() hasta que se confirme una vez
      if (!yaConfirmoSonando) {
        if (_bridge.yaSonando()) {
          yaConfirmoSonando = true;
          playback.value = st.copyWith(
            reproduciendo: true,
            estadoDAC: 'BIT-PERFECT ACTIVO',
          );
          return;
        }
      }

      // [PERF] Sin escritura si nada cambió → cero rebuilds innecesarios
      if (nPos == st.posicionMs && nAct == st.reproduciendo) return;

      if (yaConfirmoSonando &&
          !nAct &&
          !st.pausado &&
          nPos >= st.duracionMs - 300) {
        playback.value = st.copyWith(
          posicionMs: st.duracionMs,
          reproduciendo: false,
        );
        _timer?.cancel();
        siguiente();
        return;
      }

      playback.value = st.copyWith(posicionMs: nPos, reproduciendo: nAct);
    });
  }

  // ════════════════════════════════════════════════════════════════
  // [SEPARACIÓN DE COLA] siguiente()/anterior() ya no calculan el
  // índice ellas mismas — le preguntan a QueueController. La fórmula
  // es exactamente la misma que antes, solo cambió quién la ejecuta.
  // ════════════════════════════════════════════════════════════════
  void siguiente() {
    final sig = queue.siguienteDe(playback.value.idActual);
    if (sig != null) reproducirCancion(sig);
  }

  void anterior() {
    final ant = queue.anteriorDe(playback.value.idActual);
    if (ant != null) reproducirCancion(ant);
  }

  /// Seek directo — usado por el slider tanto del mini-player como
  /// del PlayerScreen completo.
  void seekMs(int ms) {
    _bridge.seekMs(ms);
  }

  /// Actualización optimista de posición mientras el usuario arrastra
  /// el slider (antes de soltar y confirmar con seekMs).
  void actualizarPosicionOptimista(int ms) {
    playback.value = playback.value.copyWith(posicionMs: ms);
  }

  // ════════════════════════════════════════════════════════════════
  // Limpieza — llamar desde dispose() de quien posea este controller.
  // NOTA: este dispose() NO llama a queue.dispose() — el ciclo de
  // vida de la cola lo gestiona quien la creó (HomeScreen), no este
  // controller, ya que es una dependencia inyectada, no propia.
  // ════════════════════════════════════════════════════════════════
  void dispose() {
    _timer?.cancel();
    playback.dispose();
  }
}
