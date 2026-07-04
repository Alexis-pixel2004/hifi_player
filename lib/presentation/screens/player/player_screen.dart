// ============================================================
// player_screen.dart v6.0 — Diseño full-bleed + Slider M3 + Cola real
// Ubicación: lib/presentation/screens/player/player_screen.dart
// CAMBIOS DE ESTA VERSIÓN:
//  [D1] Diseño inspirado en la referencia: carátula grande tipo "hero"
//       con overlay de degradado, título/artista superpuestos, chips
//       de info (bit-depth, duración, fuente) debajo de la imagen,
//       y panel de "Metadata" deslizable hacia arriba.
//  [D2] Slider Material 3 estándar (Slider normal, sin onda custom).
//       Se eliminó WavySliderTrackShape por completo.
//  [QUEUE-FIX] PlayerScreen escucha directamente los ValueNotifiers
//       inyectados (playback, colaNotifier) — la cola y el estado
//       de reproducción son SIEMPRE la fuente real, reordenar/
//       eliminar/saltar funciona de inmediato y persiste aunque el
//       modal se cierre y reabra.
//  [QUEUE-DESIGN] Cola estructurada como Spotify:
//       - Sección fija "Reproduciendo ahora" arriba
//       - Sección "A continuación" con ReorderableListView (drag handle)
//       - Swipe-to-remove con Dismissible en cada item de la cola
//       - Tap en cualquier item de la cola reproduce esa canción
//         inmediatamente sin alterar el resto del orden
// ============================================================
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'dart:async';
import '../../../core/theme/app_theme.dart';
import '../../../core/native/hifi_bridge.dart';
import '../../controllers/playback_controller.dart' show PlaybackState;

class PlayerScreen extends StatefulWidget {
  final ValueNotifier<PlaybackState> playback;
  final ValueNotifier<List<SongModel>> colaNotifier;
  final HiFiBridge bridge;

  final VoidCallback onPlayPause;
  final VoidCallback onAnterior;
  final VoidCallback onSiguiente;
  final Future<void> Function(SongModel) onReproducirDeCola;
  final void Function(int oldIndex, int newIndex) onReordenarCola;
  final void Function(SongModel) onEliminarDeCola;
  final VoidCallback onCerrar;

  const PlayerScreen({
    super.key,
    required this.playback,
    required this.colaNotifier,
    required this.bridge,
    required this.onPlayPause,
    required this.onAnterior,
    required this.onSiguiente,
    required this.onReproducirDeCola,
    required this.onReordenarCola,
    required this.onEliminarDeCola,
    required this.onCerrar,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  bool _showQueue = false;
  bool _showMetadata = false;
  bool _drag = false;
  int _dragPosMs = 0;

  Timer? _dacInfoTimer;
  String _dacChip = '';

  @override
  void initState() {
    super.initState();
    _actualizarDacChip();
    // El chip de info del DAC (Hz/bit-depth/dispositivo) se refresca
    // cada 700ms — es información que rara vez cambia, no necesita
    // la frecuencia del timer de posición.
    _dacInfoTimer = Timer.periodic(const Duration(milliseconds: 700), (_) {
      if (mounted) _actualizarDacChip();
    });
  }

  @override
  void dispose() {
    _dacInfoTimer?.cancel();
    super.dispose();
  }

  void _actualizarDacChip() {
    final sr = widget.bridge.sampleRateReal();
    final fmt = widget.bridge.formatoReal();
    final srStr = sr > 0
        ? '${(sr / 1000).toStringAsFixed(sr % 1000 == 0 ? 0 : 1)}kHz'
        : '--kHz';
    final nuevo = '$fmt/$srStr';
    if (nuevo != _dacChip && mounted) {
      setState(() => _dacChip = nuevo);
    }
  }

  String _fmt(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: kFondo,
      child: SafeArea(
        top: true,
        bottom: false,
        child: ValueListenableBuilder<PlaybackState>(
          valueListenable: widget.playback,
          builder: (context, st, _) {
            return _showQueue
                ? _buildColaPanel(context, st)
                : _buildPlayerContent(context, st);
          },
        ),
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════
  // [D1] CONTENIDO PRINCIPAL — diseño hero con carátula grande
  // ════════════════════════════════════════════════════════════════
  Widget _buildPlayerContent(BuildContext context, PlaybackState st) {
    final mq = MediaQuery.of(context);
    final sw = mq.size.width;
    final sh = mq.size.height;

    final double heroHeight = sh * 0.50;

    final posD = (_drag ? _dragPosMs : st.posicionMs)
        .clamp(0, st.duracionMs)
        .toDouble();
    final maxD = st.duracionMs.toDouble();

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: Column(
              children: [
                // ── [D1] HERO: carátula full-bleed con overlay ──────
                SizedBox(
                  height: heroHeight,
                  width: double.infinity,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      // Carátula de fondo, cubre todo el ancho
                      QueryArtworkWidget(
                        key: ValueKey(st.idActual),
                        id: st.idActual,
                        type: ArtworkType.AUDIO,
                        artworkFit: BoxFit.cover,
                        artworkHeight: heroHeight,
                        artworkWidth: sw,
                        artworkQuality: FilterQuality.high,
                        keepOldArtwork: true,
                        format: ArtworkFormat.JPEG,
                        size: 700,
                        nullArtworkWidget: Container(
                          color: kSurface2,
                          child: Icon(
                            Icons.music_note_rounded,
                            size: sw * 0.3,
                            color: kCyan,
                          ),
                        ),
                      ),
                      // Degradado para legibilidad del texto y botones
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.black.withOpacity(0.55),
                              Colors.black.withOpacity(0.05),
                              Colors.black.withOpacity(0.15),
                              kFondo,
                            ],
                            stops: const [0.0, 0.25, 0.7, 1.0],
                          ),
                        ),
                      ),
                      // Barra superior: volver + menú
                      // El SafeArea padre ya reserva el espacio del notch,
                      // así que aquí solo damos aire visual extra (sw*0.02)
                      Positioned(
                        top: sw * 0.050,
                        left: 4,
                        right: 4,
                        child: Row(
                          children: [
                            IconButton(
                              icon: Icon(
                                Icons.arrow_back_rounded,
                                color: Colors.white,
                                size: sw * 0.065,
                              ),
                              onPressed: widget.onCerrar,
                            ),
                            const Spacer(),
                            Text(
                              'Now Playing',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: sw * 0.038,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              icon: Icon(
                                Icons.queue_music_rounded,
                                color: Colors.white,
                                size: sw * 0.06,
                              ),
                              onPressed: () =>
                                  setState(() => _showQueue = true),
                            ),
                          ],
                        ),
                      ),
                      // Título + artista superpuestos abajo de la carátula
                      Positioned(
                        left: sw * 0.06,
                        right: sw * 0.06,
                        bottom: sh * 0.02,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              st.titulo,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: sw * 0.064,
                                fontWeight: FontWeight.bold,
                                height: 1.1,
                                shadows: const [
                                  Shadow(color: Colors.black54, blurRadius: 12),
                                ],
                              ),
                            ),
                            SizedBox(height: sw * 0.01),
                            Text(
                              st.artista,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.85),
                                fontSize: sw * 0.042,
                                fontWeight: FontWeight.w500,
                                shadows: const [
                                  Shadow(color: Colors.black54, blurRadius: 8),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: sh * 0.014),

                // ── Chips de info: bit-depth/Hz · duración · fuente ──
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: sw * 0.06),
                  child: Wrap(
                    spacing: sw * 0.02,
                    runSpacing: sw * 0.02,
                    children: [
                      _InfoChip(
                        text: _dacChip.isEmpty ? 'Float32/44.1kHz' : _dacChip,
                      ),
                      _InfoChip(text: _fmt(st.duracionMs)),
                      _InfoChip(
                        text: st.estadoDAC.contains('BIT-PERFECT')
                            ? 'Bit-Perfect'
                            : st.estadoDAC,
                        highlighted: st.estadoDAC.contains('BIT-PERFECT'),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: sh * 0.025),

                // ── [D2] SLIDER MATERIAL 3 ESTÁNDAR (sin onda) ───────
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: sw * 0.05),
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      activeTrackColor: kCyan,
                      inactiveTrackColor: kSurface2,
                      thumbColor: kCyan,
                      overlayColor: kCyan.withOpacity(0.15),
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 7,
                      ),
                      trackShape: const RoundedRectSliderTrackShape(),
                    ),
                    child: Slider(
                      min: 0,
                      max: maxD <= 0 ? 1 : maxD,
                      value: posD.clamp(0, maxD <= 0 ? 1 : maxD),
                      onChangeStart: (v) {
                        _drag = true;
                        _dragPosMs = v.toInt();
                      },
                      onChanged: (v) => setState(() => _dragPosMs = v.toInt()),
                      onChangeEnd: (v) {
                        _drag = false;
                        widget.bridge.seekMs(v.toInt());
                      },
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: sw * 0.07),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _fmt(_drag ? _dragPosMs : st.posicionMs),
                        style: TextStyle(
                          color: kTextoSecundario,
                          fontSize: sw * 0.03,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _fmt(st.duracionMs),
                        style: TextStyle(
                          color: kTextoSecundario,
                          fontSize: sw * 0.03,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: sh * 0.022),

                // ── CONTROLES ─────────────────────────────────────────
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    _CircleBtn(
                      size: sw * 0.15,
                      onTap: widget.onAnterior,
                      child: Icon(
                        Icons.skip_previous_rounded,
                        color: kTextoPrimario,
                        size: sw * 0.07,
                      ),
                    ),
                    GestureDetector(
                      onTap: widget.onPlayPause,
                      child: Container(
                        width: sw * 0.205,
                        height: sw * 0.205,
                        decoration: BoxDecoration(
                          color: kCyan,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: kCyan.withOpacity(0.35),
                              blurRadius: 20,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Icon(
                          st.reproduciendo
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.black,
                          size: sw * 0.1,
                        ),
                      ),
                    ),
                    _CircleBtn(
                      size: sw * 0.15,
                      onTap: widget.onSiguiente,
                      child: Icon(
                        Icons.skip_next_rounded,
                        color: kTextoPrimario,
                        size: sw * 0.07,
                      ),
                    ),
                  ],
                ),

                SizedBox(height: sh * 0.025),

                // ── Panel de Metadata expandible [D1] ────────────────
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: sw * 0.05),
                  child: _MetadataPanel(
                    expandido: _showMetadata,
                    onToggle: () =>
                        setState(() => _showMetadata = !_showMetadata),
                    titulo: st.titulo,
                    artista: st.artista,
                    duracionMs: st.duracionMs,
                    bridge: widget.bridge,
                    sw: sw,
                  ),
                ),

                SizedBox(height: sh * 0.03),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ════════════════════════════════════════════════════════════════
  // [QUEUE-DESIGN] PANEL DE COLA ESTILO SPOTIFY
  // ════════════════════════════════════════════════════════════════
  Widget _buildColaPanel(BuildContext context, PlaybackState st) {
    final mq = MediaQuery.of(context);
    final sw = mq.size.width;

    return ValueListenableBuilder<List<SongModel>>(
      valueListenable: widget.colaNotifier,
      builder: (context, cola, _) {
        final idxActual = cola.indexWhere((c) => c.id == st.idActual);
        final actual = idxActual >= 0 ? cola[idxActual] : null;
        // [QUEUE-DESIGN] "A continuación" = todo lo que sigue después
        // de la canción actual en el orden de la cola (estilo Spotify),
        // no toda la lista completa sin la actual.
        final siguientes = idxActual >= 0 ? cola.sublist(idxActual + 1) : cola;

        return Column(
          children: [
            // Cabecera
            // [NOTCH-FIX] Mismo aire extra que en _buildPlayerContent:
            // el SafeArea ya evita que el contenido quede DEBAJO del
            // notch, pero sin un margen visual adicional la cabecera
            // queda pegada justo al borde, dando sensación de choque.
            Padding(
              padding: EdgeInsets.only(
                left: sw * 0.02,
                right: sw * 0.02,
                top: sw * 0.050,
                bottom: sw * 0.015,
              ),
              child: Row(
                children: [
                  IconButton(
                    icon: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: kTextoPrimario,
                      size: sw * 0.07,
                    ),
                    onPressed: () => setState(() => _showQueue = false),
                  ),
                  const Spacer(),
                  Text(
                    'Cola de reproducción',
                    style: TextStyle(
                      color: kTextoPrimario,
                      fontSize: sw * 0.04,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  SizedBox(width: sw * 0.12),
                ],
              ),
            ),

            // ── Sección fija: Reproduciendo ahora ────────────────────
            if (actual != null)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: sw * 0.04),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'REPRODUCIENDO AHORA',
                      style: TextStyle(
                        color: kCyan,
                        fontSize: sw * 0.027,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.6,
                      ),
                    ),
                    SizedBox(height: sw * 0.02),
                    Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: sw * 0.03,
                        vertical: sw * 0.025,
                      ),
                      decoration: BoxDecoration(
                        color: kCyan.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: kCyan.withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: QueryArtworkWidget(
                              id: actual.id,
                              type: ArtworkType.AUDIO,
                              artworkHeight: sw * 0.12,
                              artworkWidth: sw * 0.12,
                              artworkQuality: FilterQuality.medium,
                              keepOldArtwork: true,
                              nullArtworkWidget: Container(
                                width: sw * 0.12,
                                height: sw * 0.12,
                                color: kSurface2,
                                child: Icon(
                                  Icons.music_note,
                                  color: kCyanDim,
                                  size: sw * 0.05,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: sw * 0.03),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  actual.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: kCyan,
                                    fontWeight: FontWeight.bold,
                                    fontSize: sw * 0.036,
                                  ),
                                ),
                                Text(
                                  actual.artist ?? 'Desconocido',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: kTextoSecundario,
                                    fontSize: sw * 0.029,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.equalizer_rounded,
                            color: kCyan,
                            size: sw * 0.05,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

            SizedBox(height: sw * 0.025),
            if (siguientes.isNotEmpty)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: sw * 0.04),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'A CONTINUACIÓN',
                    style: TextStyle(
                      color: kTextoSecundario,
                      fontSize: sw * 0.027,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ),
            SizedBox(height: sw * 0.015),

            // ── [QUEUE-DESIGN] Lista reordenable con drag handle ─────
            // y swipe-to-remove, igual que la cola de Spotify
            Expanded(
              child: siguientes.isEmpty
                  ? Center(
                      child: Text(
                        'No hay más canciones en la cola.',
                        style: TextStyle(
                          color: kTextoTerciario,
                          fontSize: sw * 0.035,
                        ),
                      ),
                    )
                  : ReorderableListView.builder(
                      padding: EdgeInsets.only(bottom: sw * 0.04),
                      itemCount: siguientes.length,
                      onReorder: (oldI, newI) {
                        // Traducimos los índices locales (relativos a
                        // "siguientes") a índices reales de toda la cola
                        final base = idxActual + 1;
                        widget.onReordenarCola(base + oldI, base + newI);
                      },
                      itemBuilder: (context, i) {
                        final c = siguientes[i];
                        return Dismissible(
                          key: ValueKey('cola_${c.id}_$i'),
                          direction: DismissDirection.endToStart,
                          background: Container(
                            color: Colors.redAccent.withOpacity(0.15),
                            alignment: Alignment.centerRight,
                            padding: EdgeInsets.only(right: sw * 0.06),
                            child: Icon(
                              Icons.delete_outline_rounded,
                              color: Colors.redAccent,
                              size: sw * 0.06,
                            ),
                          ),
                          onDismissed: (_) => widget.onEliminarDeCola(c),
                          child: ListTile(
                            key: ValueKey('tile_${c.id}_$i'),
                            onTap: () => widget.onReproducirDeCola(c),
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: sw * 0.04,
                              vertical: 0,
                            ),
                            leading: ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: QueryArtworkWidget(
                                id: c.id,
                                type: ArtworkType.AUDIO,
                                artworkHeight: sw * 0.11,
                                artworkWidth: sw * 0.11,
                                artworkQuality: FilterQuality.low,
                                keepOldArtwork: true,
                                nullArtworkWidget: Container(
                                  width: sw * 0.11,
                                  height: sw * 0.11,
                                  color: kSurface2,
                                  child: Icon(
                                    Icons.music_note,
                                    color: kCyanDim,
                                    size: sw * 0.045,
                                  ),
                                ),
                              ),
                            ),
                            title: Text(
                              c.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kTextoPrimario,
                                fontWeight: FontWeight.w500,
                                fontSize: sw * 0.034,
                              ),
                            ),
                            subtitle: Text(
                              c.artist ?? 'Desconocido',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kTextoSecundario,
                                fontSize: sw * 0.027,
                              ),
                            ),
                            trailing: ReorderableDragStartListener(
                              index: i,
                              child: Icon(
                                Icons.drag_handle_rounded,
                                color: kTextoTerciario,
                                size: sw * 0.05,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

// ── Chip de información ───────────────────────────────────────────────────────
class _InfoChip extends StatelessWidget {
  final String text;
  final bool highlighted;
  const _InfoChip({required this.text, this.highlighted = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: highlighted ? kCyan.withOpacity(0.15) : kSurface2,
        borderRadius: BorderRadius.circular(50),
        border: highlighted ? Border.all(color: kCyan.withOpacity(0.4)) : null,
      ),
      child: Text(
        text,
        style: TextStyle(
          color: highlighted ? kCyan : kTextoSecundario,
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

// ── Panel de metadata expandible ──────────────────────────────────────────────
class _MetadataPanel extends StatelessWidget {
  final bool expandido;
  final VoidCallback onToggle;
  final String titulo;
  final String artista;
  final int duracionMs;
  final HiFiBridge bridge;
  final double sw;

  const _MetadataPanel({
    required this.expandido,
    required this.onToggle,
    required this.titulo,
    required this.artista,
    required this.duracionMs,
    required this.bridge,
    required this.sw,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onToggle,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: sw * 0.045,
          vertical: sw * (expandido ? 0.04 : 0.028),
        ),
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kDivider),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.info_outline_rounded,
                  color: kCyan,
                  size: sw * 0.045,
                ),
                SizedBox(width: sw * 0.025),
                Expanded(
                  child: Text(
                    'Metadata',
                    style: TextStyle(
                      color: kTextoPrimario,
                      fontSize: sw * 0.036,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                Icon(
                  expandido
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: kTextoSecundario,
                  size: sw * 0.05,
                ),
              ],
            ),
            if (expandido) ...[
              SizedBox(height: sw * 0.03),
              Divider(color: kDivider, height: 1),
              SizedBox(height: sw * 0.025),
              _MetaRow(label: 'Track name', value: titulo, sw: sw),
              _MetaRow(label: 'Artist', value: artista, sw: sw),
              _MetaRow(
                label: 'Duración',
                value:
                    '${duracionMs ~/ 60000}:${((duracionMs % 60000) ~/ 1000).toString().padLeft(2, '0')}',
                sw: sw,
              ),
              _MetaRow(
                label: 'Sample rate',
                value: '${bridge.sampleRateReal()} Hz',
                sw: sw,
              ),
              _MetaRow(label: 'Formato', value: bridge.formatoReal(), sw: sw),
              _MetaRow(
                label: 'Salida',
                value: bridge.dispositivoSalida(),
                sw: sw,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  final String label, value;
  final double sw;
  const _MetaRow({required this.label, required this.value, required this.sw});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: sw * 0.025),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: sw * 0.32,
            child: Text(
              label,
              style: TextStyle(color: kTextoSecundario, fontSize: sw * 0.032),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                color: kTextoPrimario,
                fontSize: sw * 0.033,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Botón circular ────────────────────────────────────────────────────────────
class _CircleBtn extends StatelessWidget {
  final double size;
  final VoidCallback onTap;
  final Widget child;
  const _CircleBtn({
    required this.size,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: kSurface2,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.4),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(child: child),
    ),
  );
}
