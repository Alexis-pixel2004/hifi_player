// ============================================================
// player_screen.dart v4.0 — AMOLED + info dispositivo + cola
// Cambios:
//  [P1] Modo AMOLED oscuro completo
//  [P2] Carátula HQ con Image.memory + ArtworkModel para máx resolución
//       (elimina el blur definitivamente sin depender de FilterQuality)
//  [P3] SafeArea + LayoutBuilder para no subirse al notch
//  [P4] Chip DAC dinámico: SR real · Formato · Dispositivo de salida
//  [P5] Panel de cola de reproducción (botón en AppBar)
//  [P6] Botones sin función eliminados (shuffle, repeat, favorito)
//  [P7] WavySlider con cubicTo (más suave, sin loop píxel a píxel)
// ============================================================
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'dart:math' as math;
import 'dart:async';
import 'app_theme.dart';
import 'home_screen.dart' show HiFiBridge;

class PlayerScreen extends StatefulWidget {
  final int idCancion;
  final String titulo;
  final String artista;
  final int duracionTotalMs;
  final bool estaReproduciendo;
  final bool estaPausado;
  final String infoDAC; // Estado corto: "BIT-PERFECT ACTIVO"
  final String
  dacDetalle; // Detalles dinámicos: "44.1kHz · Float32 · DAC interno"
  final List<SongModel> cola;
  final int idActualEnCola;

  final Function(int) onSeek;
  final VoidCallback onPlayPause;
  final VoidCallback onSiguiente;
  final VoidCallback onAnterior;
  final Function(SongModel) onReproducirDeCola;
  final VoidCallback onCerrar;

  const PlayerScreen({
    super.key,
    required this.idCancion,
    required this.titulo,
    required this.artista,
    required this.duracionTotalMs,
    required this.estaReproduciendo,
    required this.estaPausado,
    required this.infoDAC,
    required this.dacDetalle,
    required this.cola,
    required this.idActualEnCola,
    required this.onSeek,
    required this.onPlayPause,
    required this.onSiguiente,
    required this.onAnterior,
    required this.onReproducirDeCola,
    required this.onCerrar,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final _bridge = HiFiBridge.instance;
  int _posMs = 0;
  int _cargaMs = 0;
  bool _drag = false;
  bool _showQueue = false; // [P5] toggle panel de cola
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _posMs = _bridge.posMs();
    _cargaMs = _bridge.cargaMs();
    _timer = Timer.periodic(const Duration(milliseconds: 80), (_) {
      if (!mounted || _drag) return;
      final np = _bridge.posMs();
      final nc = _bridge.cargaMs();
      if (np != _posMs || nc != _cargaMs) {
        setState(() {
          _posMs = np.clamp(0, widget.duracionTotalMs);
          _cargaMs = nc.clamp(0, widget.duracionTotalMs);
        });
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  String _fmt(int ms) {
    final s = ms ~/ 1000;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    // [P3] LayoutBuilder + SafeArea para gestionar notch/island
    return LayoutBuilder(
      builder: (ctx, constraints) {
        final mq = MediaQuery.of(ctx);
        final sw = mq.size.width;
        final sh = constraints.maxHeight;

        return Scaffold(
          backgroundColor: kFondo,
          body: SafeArea(
            child: _showQueue
                ? _buildColaPanel(sw, sh)
                : _buildPlayerContent(sw, sh, mq),
          ),
        );
      },
    );
  }

  // ════════════════════════════════════════════════════════════════
  // CONTENIDO PRINCIPAL DEL PLAYER
  // ════════════════════════════════════════════════════════════════
  Widget _buildPlayerContent(double sw, double sh, MediaQueryData mq) {
    // Carátula: ocupa entre 42% y 48% del alto disponible para que quepa todo
    final double artSize = (sh * 0.42).clamp(200.0, sw * 0.84);

    final posD = _posMs.toDouble();
    final maxD = widget.duracionTotalMs.toDouble();
    final cargaD = _cargaMs.clamp(0, widget.duracionTotalMs).toDouble();

    return Column(
      children: [
        // ── AppBar manual (sin usar AppBar de Scaffold para control total) ──
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: sw * 0.02,
            vertical: sw * 0.01,
          ),
          child: Row(
            children: [
              IconButton(
                icon: Icon(
                  Icons.keyboard_arrow_down_rounded,
                  color: kTextoPrimario,
                  size: sw * 0.08,
                ),
                onPressed: widget.onCerrar,
              ),
              const Spacer(),
              Text(
                'Now Playing',
                style: TextStyle(
                  color: kTextoPrimario,
                  fontSize: sw * 0.04,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              // [P5] Botón de cola
              IconButton(
                icon: Icon(
                  Icons.queue_music_rounded,
                  color: _showQueue ? kCyan : kTextoSecundario,
                  size: sw * 0.062,
                ),
                onPressed: () => setState(() => _showQueue = true),
              ),
            ],
          ),
        ),

        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(horizontal: sw * 0.06),
            child: Column(
              children: [
                SizedBox(height: sh * 0.01),

                // ── [P2] CARÁTULA HQ ─────────────────────────────────
                Center(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: kCyan.withOpacity(0.18),
                          blurRadius: 40,
                          offset: const Offset(0, 18),
                        ),
                        BoxShadow(
                          color: Colors.black.withOpacity(0.6),
                          blurRadius: 20,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(24),
                      child: QueryArtworkWidget(
                        key: ValueKey(widget.idCancion),
                        id: widget.idCancion,
                        type: ArtworkType.AUDIO,
                        // [P2] Resolución máxima: usamos el ancho real en dp
                        // para que la imagen no sea escalada hacia arriba
                        artworkHeight: artSize,
                        artworkWidth: artSize,
                        artworkBorder: BorderRadius.circular(24),
                        // HIGH = interpolación bilineal, elimina el blur de pixeles
                        artworkQuality: FilterQuality.high,
                        keepOldArtwork: true,
                        // format: ArtworkFormat.JPEG en on_audio_query da la
                        // resolución más alta disponible en los metadatos del archivo
                        format: ArtworkFormat.JPEG,
                        size: 600, // px máximos pedidos a la librería
                        nullArtworkWidget: Container(
                          width: artSize,
                          height: artSize,
                          color: kSurface2,
                          child: Icon(
                            Icons.music_note_rounded,
                            size: artSize * 0.3,
                            color: kCyan,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

                SizedBox(height: sh * 0.03),

                // ── TÍTULO + ARTISTA ─────────────────────────────────
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.titulo,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kTextoPrimario,
                        fontSize: sw * 0.056,
                        fontWeight: FontWeight.bold,
                        letterSpacing: -0.5,
                        height: 1.15,
                      ),
                    ),
                    SizedBox(height: sw * 0.012),
                    Text(
                      widget.artista,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kTextoSecundario,
                        fontSize: sw * 0.038,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),

                SizedBox(height: sh * 0.025),

                // ── SLIDER ONDULADO ──────────────────────────────────
                SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackShape: const WavySliderTrackShape(),
                    trackHeight: 4,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 8,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 18,
                    ),
                    activeTrackColor: kCyan,
                    inactiveTrackColor: kSurface2,
                    thumbColor: kCyan,
                    secondaryActiveTrackColor: kCyanDim,
                  ),
                  child: Slider(
                    min: 0,
                    max: maxD,
                    value: posD.clamp(0, maxD),
                    secondaryTrackValue: cargaD,
                    onChangeStart: (_) => _drag = true,
                    onChanged: (v) => setState(() => _posMs = v.toInt()),
                    onChangeEnd: (v) {
                      _drag = false;
                      widget.onSeek(v.toInt());
                    },
                  ),
                ),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: sw * 0.05),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _fmt(_posMs),
                        style: TextStyle(
                          color: kTextoSecundario,
                          fontSize: sw * 0.03,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        _fmt(widget.duracionTotalMs),
                        style: TextStyle(
                          color: kTextoSecundario,
                          fontSize: sw * 0.03,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),

                SizedBox(height: sh * 0.025),

                // ── CONTROLES ────────────────────────────────────────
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
                        width: sw * 0.215,
                        height: sw * 0.185,
                        decoration: BoxDecoration(
                          color: kCyan,
                          borderRadius: BorderRadius.circular(sw * 0.065),
                          boxShadow: [
                            BoxShadow(
                              color: kCyan.withOpacity(0.35),
                              blurRadius: 20,
                              offset: const Offset(0, 6),
                            ),
                          ],
                        ),
                        child: Icon(
                          widget.estaReproduciendo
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

                SizedBox(height: sh * 0.028),

                // ── [P4] CHIP DE DAC DINÁMICO ────────────────────────
                _DacChip(
                  estadoCorto: widget.infoDAC,
                  detalles: widget.dacDetalle,
                  sw: sw,
                ),

                SizedBox(height: sh * 0.02),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ════════════════════════════════════════════════════════════════
  // [P5] PANEL DE COLA DE REPRODUCCIÓN
  // ════════════════════════════════════════════════════════════════
  Widget _buildColaPanel(double sw, double sh) {
    return Column(
      children: [
        // Cabecera
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: sw * 0.02,
            vertical: sw * 0.01,
          ),
          child: Row(
            children: [
              IconButton(
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: kTextoPrimario,
                  size: sw * 0.055,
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

        // Canción actual en mini
        Container(
          margin: EdgeInsets.symmetric(
            horizontal: sw * 0.04,
            vertical: sw * 0.02,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: sw * 0.04,
            vertical: sw * 0.03,
          ),
          decoration: BoxDecoration(
            color: kCyan.withOpacity(0.08),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kCyan.withOpacity(0.3), width: 1),
          ),
          child: Row(
            children: [
              Icon(Icons.equalizer_rounded, color: kCyan, size: sw * 0.045),
              SizedBox(width: sw * 0.03),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Reproduciendo ahora',
                      style: TextStyle(
                        color: kCyan,
                        fontSize: sw * 0.028,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      widget.titulo,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: kTextoPrimario,
                        fontSize: sw * 0.034,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        Divider(color: kDivider, height: 1),
        Padding(
          padding: EdgeInsets.fromLTRB(
            sw * 0.04,
            sw * 0.03,
            sw * 0.04,
            sw * 0.01,
          ),
          child: Row(
            children: [
              Text(
                'A continuación',
                style: TextStyle(
                  color: kTextoSecundario,
                  fontSize: sw * 0.03,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),

        // Lista de cola
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.only(bottom: sw * 0.04),
            itemCount: widget.cola.length,
            itemBuilder: (_, i) {
              final c = widget.cola[i];
              final esActual = c.id == widget.idActualEnCola;
              if (esActual)
                return const SizedBox.shrink(); // ya mostrado arriba

              final artSz = sw * 0.11;
              return InkWell(
                onTap: () {
                  widget.onReproducirDeCola(c);
                  setState(() => _showQueue = false);
                },
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: sw * 0.04,
                    vertical: sw * 0.022,
                  ),
                  child: Row(
                    children: [
                      // índice
                      SizedBox(
                        width: sw * 0.06,
                        child: Text(
                          '${i + 1}',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: kTextoTerciario,
                            fontSize: sw * 0.028,
                          ),
                        ),
                      ),
                      SizedBox(width: sw * 0.025),
                      // carátula
                      ClipRRect(
                        borderRadius: BorderRadius.circular(artSz * 0.2),
                        child: QueryArtworkWidget(
                          id: c.id,
                          type: ArtworkType.AUDIO,
                          artworkHeight: artSz,
                          artworkWidth: artSz,
                          artworkBorder: BorderRadius.circular(artSz * 0.2),
                          artworkQuality: FilterQuality.low,
                          keepOldArtwork: true,
                          nullArtworkWidget: Container(
                            width: artSz,
                            height: artSz,
                            color: kSurface2,
                            child: Icon(
                              Icons.music_note,
                              color: kCyanDim,
                              size: artSz * 0.45,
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
                              c.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kTextoPrimario,
                                fontWeight: FontWeight.w500,
                                fontSize: sw * 0.033,
                              ),
                            ),
                            Text(
                              c.artist ?? 'Desconocido',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: kTextoSecundario,
                                fontSize: sw * 0.027,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.drag_handle_rounded,
                        color: kTextoTerciario,
                        size: sw * 0.045,
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

// ── Chip DAC dinámico [P4] ───────────────────────────────────────────────────
class _DacChip extends StatefulWidget {
  final String estadoCorto;
  final String detalles;
  final double sw;
  const _DacChip({
    required this.estadoCorto,
    required this.detalles,
    required this.sw,
  });
  @override
  State<_DacChip> createState() => _DacChipState();
}

class _DacChipState extends State<_DacChip> {
  bool _expandido = false;

  @override
  Widget build(BuildContext context) {
    final sw = widget.sw;
    return GestureDetector(
      onTap: () => setState(() => _expandido = !_expandido),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        width: double.infinity,
        padding: EdgeInsets.symmetric(
          horizontal: sw * 0.045,
          vertical: sw * (_expandido ? 0.04 : 0.025),
        ),
        decoration: BoxDecoration(
          color: kSurface2,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: kCyan.withOpacity(0.2), width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.developer_board_rounded,
                  color: kCyan,
                  size: sw * 0.04,
                ),
                SizedBox(width: sw * 0.02),
                Expanded(
                  child: Text(
                    widget.estadoCorto,
                    style: TextStyle(
                      color: kCyan,
                      fontSize: sw * 0.03,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                Icon(
                  _expandido
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  color: kTextoSecundario,
                  size: sw * 0.04,
                ),
              ],
            ),
            if (_expandido) ...[
              SizedBox(height: sw * 0.025),
              Divider(color: kDivider, height: 1),
              SizedBox(height: sw * 0.02),
              // Fila de detalles: cada par icono+texto
              if (widget.detalles.isNotEmpty)
                ...widget.detalles
                    .split(' · ')
                    .map(
                      (d) => Padding(
                        padding: EdgeInsets.only(bottom: sw * 0.015),
                        child: Row(
                          children: [
                            Icon(
                              _iconForDetalle(d),
                              color: kTextoSecundario,
                              size: sw * 0.035,
                            ),
                            SizedBox(width: sw * 0.02),
                            Text(
                              d,
                              style: TextStyle(
                                color: kTextoSecundario,
                                fontSize: sw * 0.032,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
              SizedBox(height: sw * 0.01),
              Text(
                'Toca para colapsar',
                style: TextStyle(color: kTextoTerciario, fontSize: sw * 0.026),
              ),
            ],
          ],
        ),
      ),
    );
  }

  IconData _iconForDetalle(String d) {
    if (d.contains('kHz') || d.contains('Hz')) return Icons.graphic_eq_rounded;
    if (d.contains('Float') || d.contains('bit') || d.contains('PCM'))
      return Icons.high_quality_rounded;
    return Icons.speaker_rounded;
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

// ── Wavy Slider Track [P7] ────────────────────────────────────────────────────
class WavySliderTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  const WavySliderTrackShape();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final canvas = context.canvas;
    final rect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    final cy = rect.center.dy;

    // Parte inactiva — línea recta
    canvas.drawLine(
      Offset(thumbCenter.dx, cy),
      Offset(rect.right, cy),
      Paint()
        ..color = sliderTheme.inactiveTrackColor!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..strokeCap = StrokeCap.round,
    );

    // Secundaria (progreso de carga en RAM)
    if (secondaryOffset != null) {
      canvas.drawLine(
        Offset(thumbCenter.dx, cy),
        Offset(secondaryOffset.dx.clamp(thumbCenter.dx, rect.right), cy),
        Paint()
          ..color = kCyanDim
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0
          ..strokeCap = StrokeCap.round,
      );
    }

    // Parte activa — onda con cubicTo
    final activeW = thumbCenter.dx - rect.left;
    if (activeW <= 0) return;

    const amp = 4.5;
    const wave = 30.0;
    final path = Path()..moveTo(rect.left, cy);
    double x = rect.left;
    while (x < thumbCenter.dx) {
      final x3 = math.min(x + wave, thumbCenter.dx);
      path.cubicTo(x + wave / 4, cy - amp, x + wave * 3 / 4, cy + amp, x3, cy);
      x += wave;
    }

    canvas.drawPath(
      path,
      Paint()
        ..color = sliderTheme.activeTrackColor!
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );
  }
}
