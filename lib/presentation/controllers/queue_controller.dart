// ============================================================
// queue_controller.dart — Gestión de la cola de reproducción
// Ubicación: lib/presentation/controllers/queue_controller.dart
//
// QUÉ ES ESTO:
//  Antes, la cola (List<SongModel>, reordenar, eliminar, calcular
//  "cuál sigue"/"cuál es anterior") vivía mezclada dentro de
//  PlaybackController junto con el Timer y el control de audio.
//  Se separó porque son responsabilidades distintas:
//    - QueueController: SOLO sabe de la lista de canciones y su
//      orden. No sabe que existe un motor de audio, ni Oboe, ni FFI.
//    - PlaybackController: usa QueueController para preguntarle
//      "¿cuál es la siguiente canción?", pero la lógica de "qué
//      sigue" vive aquí, no ahí.
//
// POR QUÉ IMPORTA A FUTURO:
//  El día que agregues shuffle o modos de repetición (repetir uno,
//  repetir todo), esa lógica se agrega EXCLUSIVAMENTE aquí, en
//  siguienteDe()/anteriorDe(). PlaybackController no necesita saber
//  nada de cómo se calculó la siguiente canción, solo la reproduce.
// ============================================================
import 'package:flutter/foundation.dart';
import 'package:on_audio_query/on_audio_query.dart';

class QueueController {
  // ── Cola de reproducción ────────────────────────────────────────
  final ValueNotifier<List<SongModel>> colaNotifier = ValueNotifier([]);
  List<SongModel> get cola => colaNotifier.value;

  /// Debe llamarse una vez que se tiene la lista inicial de canciones
  /// (típicamente desde el Future de querySongs en HomeScreen).
  void establecerColaInicial(List<SongModel> canciones) {
    colaNotifier.value = canciones;
  }

  // ════════════════════════════════════════════════════════════════
  // CÁLCULO DE SIGUIENTE/ANTERIOR
  // Devuelve null si la cola está vacía; PlaybackController decide
  // qué hacer en ese caso (no reproducir nada).
  // ════════════════════════════════════════════════════════════════
  SongModel? siguienteDe(int idActual) {
    if (cola.isEmpty) return null;
    final idx = cola.indexWhere((c) => c.id == idActual);
    return (idx == -1 || idx >= cola.length - 1) ? cola.first : cola[idx + 1];
  }

  SongModel? anteriorDe(int idActual) {
    if (cola.isEmpty) return null;
    final idx = cola.indexWhere((c) => c.id == idActual);
    return idx <= 0 ? cola.last : cola[idx - 1];
  }

  // ════════════════════════════════════════════════════════════════
  // REORDENAR — drag & drop estilo Spotify
  // ════════════════════════════════════════════════════════════════
  void reordenarCola(int oldIndex, int newIndex) {
    final lista = List<SongModel>.from(cola);
    if (newIndex > oldIndex) newIndex -= 1;
    final item = lista.removeAt(oldIndex);
    lista.insert(newIndex, item);
    colaNotifier.value = lista;
  }

  // ════════════════════════════════════════════════════════════════
  // ELIMINAR — swipe-to-remove
  // ════════════════════════════════════════════════════════════════
  void eliminarDeCola(SongModel c) {
    final lista = List<SongModel>.from(cola)..removeWhere((x) => x.id == c.id);
    colaNotifier.value = lista;
  }

  void dispose() {
    colaNotifier.dispose();
  }
}
