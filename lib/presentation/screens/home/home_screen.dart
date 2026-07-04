// ============================================================
// home_screen.dart v7.0 — AMOLED + cola de reproducción
// Ubicación: lib/presentation/screens/home/home_screen.dart
// Cambios en esta versión:
//  [H1] Modo AMOLED oscuro completo
//  [H2] Diseño de lista inspirado en la imagen de referencia
//  [H3] Carpetas: icono grande + nombre + conteo de canciones
//  [H4] Cola de reproducción gestionada como List<SongModel>
//  [H6] Futures cacheados en initState, NO recreados en build
//  [H7] Pausa real (pausar/reanudar) sin recargar el archivo
//  [H8] Timer solo hace setState cuando el valor cambia
//  [ARCH] HiFiBridge vive en core/native/hifi_bridge.dart
//  [ARCH-2] Lógica de reproducción vive en PlaybackController.
//  [ARCH-3] La cola (List<SongModel>, reordenar, eliminar, siguiente/
//           anterior) se separó a QueueController independiente.
//           HomeScreen instancia AMBOS controllers e inyecta la cola
//           dentro del controller de reproducción — composición, no
//           herencia. Este archivo SOLO construye UI y delega.
// ============================================================
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../folder/folder_songs_screen.dart';
import '../player/player_screen.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/native/hifi_bridge.dart';
import '../../controllers/playback_controller.dart';
import '../../controllers/queue_controller.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final _audioQuery = OnAudioQuery();
  late TabController _tabController;

  // [ARCH-3] La cola vive independiente del control de audio.
  final _queueController = QueueController();

  // [ARCH-2] Toda la lógica de reproducción vive en este controller.
  // Recibe _queueController por composición: cuando necesita saber
  // "cuál sigue", se lo pregunta a la cola en vez de calcularlo él.
  late final _playbackController = PlaybackController(queue: _queueController);

  bool _tienePermisos = false;

  // Futures cacheados [H6]
  late Future<List<SongModel>> _cancionesFuture;
  late Future<List<String>> _carpetasFuture;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _solicitarPermisos();

    _cancionesFuture = _audioQuery
        .querySongs(
          sortType: SongSortType.TITLE,
          orderType: OrderType.ASC_OR_SMALLER,
          uriType: UriType.EXTERNAL,
        )
        .then((lista) {
          final soloMusica = lista.where((c) => c.isMusic == true).toList();
          // [ARCH-3] Ahora se establece en el controller de cola, no en
          // el de reproducción.
          _queueController.establecerColaInicial(soloMusica);
          return soloMusica;
        });

    _carpetasFuture = _audioQuery.queryAllPath();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _playbackController.dispose();
    // [ARCH-3] La cola es una dependencia inyectada en PlaybackController,
    // así que HomeScreen (quien la creó) es responsable de liberarla,
    // no PlaybackController.dispose().
    _queueController.dispose();
    super.dispose();
  }

  Future<void> _solicitarPermisos() async {
    final s = await [Permission.storage, Permission.audio].request();
    if ((s[Permission.storage]?.isGranted ?? false) ||
        (s[Permission.audio]?.isGranted ?? false)) {
      if (mounted) setState(() => _tienePermisos = true);
    }
  }

  // ── Build ────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final sw = mq.size.width;

    return Scaffold(
      backgroundColor: kFondo,
      appBar: AppBar(
        backgroundColor: kFondo,
        title: RichText(
          text: TextSpan(
            children: [
              TextSpan(
                text: 'Hi-Fi ',
                style: TextStyle(
                  color: kCyan,
                  fontWeight: FontWeight.bold,
                  fontSize: sw * 0.048,
                  letterSpacing: 0.5,
                ),
              ),
              TextSpan(
                text: 'Player',
                style: TextStyle(
                  color: kTextoPrimario,
                  fontWeight: FontWeight.w400,
                  fontSize: sw * 0.048,
                ),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(
              Icons.search_rounded,
              color: kTextoSecundario,
              size: sw * 0.06,
            ),
            onPressed: () {},
          ),
          IconButton(
            icon: Icon(
              Icons.more_vert_rounded,
              color: kTextoSecundario,
              size: sw * 0.06,
            ),
            onPressed: () {},
          ),
          SizedBox(width: sw * 0.01),
        ],
        bottom: PreferredSize(
          preferredSize: Size.fromHeight(sw * 0.1),
          child: Container(
            margin: EdgeInsets.symmetric(
              horizontal: sw * 0.04,
            ).copyWith(bottom: sw * 0.02),
            height: sw * 0.09,
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(40),
            ),
            child: TabBar(
              controller: _tabController,
              indicator: BoxDecoration(
                color: kCyan,
                borderRadius: BorderRadius.circular(40),
              ),
              indicatorSize: TabBarIndicatorSize.tab,
              dividerColor: Colors.transparent,
              labelColor: Colors.black,
              unselectedLabelColor: kTextoSecundario,
              labelStyle: TextStyle(
                fontSize: sw * 0.031,
                fontWeight: FontWeight.w700,
              ),
              unselectedLabelStyle: TextStyle(
                fontSize: sw * 0.031,
                fontWeight: FontWeight.w500,
              ),
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              tabs: const [
                Tab(text: 'Canciones'),
                Tab(text: 'Álbumes'),
                Tab(text: 'Artistas'),
                Tab(text: 'Carpetas'),
              ],
            ),
          ),
        ),
      ),
      body: !_tienePermisos
          ? _buildPermisos(sw)
          : Stack(
              children: [
                TabBarView(
                  controller: _tabController,
                  children: [
                    _buildListaCanciones(),
                    _buildPlaceholder('Álbumes', Icons.album_rounded),
                    _buildPlaceholder('Artistas', Icons.person_rounded),
                    _buildListaCarpetas(),
                  ],
                ),
                ValueListenableBuilder<PlaybackState>(
                  valueListenable: _playbackController.playback,
                  builder: (_, st, __) {
                    if (st.titulo.isEmpty) return const SizedBox.shrink();
                    return Align(
                      alignment: Alignment.bottomCenter,
                      child: SafeArea(
                        bottom: true,
                        child: _buildMiniPlayer(mq, st),
                      ),
                    );
                  },
                ),
              ],
            ),
    );
  }

  // ── Permisos ──────────────────────────────────────────────────
  Widget _buildPermisos(double sw) => Center(
    child: Padding(
      padding: EdgeInsets.symmetric(horizontal: sw * 0.1),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.lock_outline_rounded, size: sw * 0.16, color: kCyan),
          SizedBox(height: sw * 0.04),
          Text(
            'Necesitamos acceso al almacenamiento\npara escanear tu música.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kTextoSecundario, fontSize: sw * 0.038),
          ),
        ],
      ),
    ),
  );

  // ── Placeholder ───────────────────────────────────────────────
  Widget _buildPlaceholder(String label, IconData ic) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(ic, size: 56, color: kCyan.withOpacity(0.3)),
        const SizedBox(height: 12),
        Text(
          '$label — próximamente',
          style: const TextStyle(color: kTextoSecundario),
        ),
      ],
    ),
  );

  // ════════════════════════════════════════════════════════════════
  // LISTA DE CANCIONES — diseño estilo referencia [H2]
  // Nº · Carátula · Título/Artista · Duración · ⋮
  // ════════════════════════════════════════════════════════════════
  Widget _buildListaCanciones() {
    return FutureBuilder<List<SongModel>>(
      future: _cancionesFuture,
      builder: (ctx, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: kCyan));
        }
        if (snap.data == null || snap.data!.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.music_off_rounded,
                  size: 56,
                  color: kCyan.withOpacity(0.3),
                ),
                const SizedBox(height: 12),
                const Text(
                  'No hay música en el dispositivo.',
                  style: TextStyle(color: kTextoSecundario),
                ),
              ],
            ),
          );
        }

        final canciones = snap.data!;
        final mq = MediaQuery.of(ctx);
        final sw = mq.size.width;

        // [FLUID-1] Altura de fila fija y conocida de antemano. Al pasar
        // itemExtent, Flutter se salta por completo el paso de "medir"
        // cada item antes de pintarlo (layout pass), que es el costo más
        // caro en listas largas. Esto es la optimización con más impacto
        // real en fluidez de scroll para listas con cientos de canciones.
        final double alturaFila =
            sw * 0.025 * 2 + sw * 0.13 + 4; // padding vert. + art + margen

        return ListView.builder(
          padding: EdgeInsets.only(
            bottom: mq.size.height * 0.14,
            top: sw * 0.02,
          ),
          // [FLUID-2] RepaintBoundary automático por item: evita que un
          // repaint de una fila (p.ej. al resaltarse como "actual")
          // dispare repaint de las filas vecinas.
          addRepaintBoundaries: true,
          addAutomaticKeepAlives:
              false, // las filas no necesitan mantenerse vivas fuera de pantalla
          itemExtent: alturaFila, // [FLUID-1]
          // [FLUID-3] Precarga una pantalla extra arriba/abajo del viewport
          // para que el scroll rápido no muestre huecos en blanco mientras
          // QueryArtworkWidget decodifica la siguiente carátula.
          cacheExtent: mq.size.height * 1.5,
          itemCount: canciones.length,
          itemBuilder: (_, i) => _buildSongTile(canciones[i], i, sw),
        );
      },
    );
  }

  Widget _buildSongTile(SongModel c, int idx, double sw) {
    final artSize = sw * 0.13;
    final durMs = c.duration ?? 0;
    final durStr = durMs > 0
        ? '${durMs ~/ 60000}:${((durMs % 60000) ~/ 1000).toString().padLeft(2, '0')}'
        : '--:--';

    // [FLUID-4] En vez de reconstruir CADA fila en cada tick del timer
    // (150ms), usamos un ValueListenableBuilder pero con una clave de
    // comparación liviana: si esta fila no es la actual Y tampoco lo
    // era antes, Flutter ve el mismo widget (misma identidad/props) y
    // se salta el repaint gracias al RepaintBoundary del ListView.
    // El costo real de "evaluar si soy la fila activa" es una comparación
    // de int, ínfimo comparado con reconstruir 500 widgets 6 veces/seg.
    return RepaintBoundary(
      child: ValueListenableBuilder<PlaybackState>(
        valueListenable: _playbackController.playback,
        builder: (_, st, __) {
          final esActual = st.idActual == c.id;
          final reproduciendo = st.reproduciendo;

          return InkWell(
            onTap: () => _playbackController.reproducirCancion(c),
            splashColor: kCyan.withOpacity(0.08),
            highlightColor: Colors.transparent,
            child: Container(
              color: esActual ? kCyan.withOpacity(0.06) : Colors.transparent,
              padding: EdgeInsets.symmetric(
                horizontal: sw * 0.04,
                vertical: sw * 0.025,
              ),
              child: Row(
                children: [
                  // Número de pista / indicador
                  SizedBox(
                    width: sw * 0.07,
                    child: esActual
                        ? Icon(
                            reproduciendo
                                ? Icons.equalizer_rounded
                                : Icons.pause_circle_outline_rounded,
                            color: kCyan,
                            size: sw * 0.045,
                          )
                        : Text(
                            '${idx + 1}',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: kTextoTerciario,
                              fontSize: sw * 0.03,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                  ),
                  SizedBox(width: sw * 0.03),

                  // Carátula
                  ClipRRect(
                    borderRadius: BorderRadius.circular(artSize * 0.18),
                    child: QueryArtworkWidget(
                      id: c.id,
                      type: ArtworkType.AUDIO,
                      artworkHeight: artSize,
                      artworkWidth: artSize,
                      artworkBorder: BorderRadius.circular(artSize * 0.18),
                      artworkQuality: FilterQuality.medium,
                      keepOldArtwork: true,
                      nullArtworkWidget: Container(
                        width: artSize,
                        height: artSize,
                        color: kSurface2,
                        child: Icon(
                          Icons.music_note,
                          color: kCyanDim,
                          size: artSize * 0.45,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(width: sw * 0.035),

                  // Título + Artista
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: esActual ? kCyan : kTextoPrimario,
                            fontWeight: FontWeight.w600,
                            fontSize: sw * 0.036,
                          ),
                        ),
                        SizedBox(height: sw * 0.005),
                        Text(
                          c.artist ?? 'Desconocido',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: kTextoSecundario,
                            fontSize: sw * 0.028,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: sw * 0.02),

                  // Duración
                  Text(
                    durStr,
                    style: TextStyle(
                      color: kTextoSecundario,
                      fontSize: sw * 0.03,
                    ),
                  ),
                  SizedBox(width: sw * 0.01),

                  // Menú contextual
                  GestureDetector(
                    onTap: () => _mostrarMenuCancion(c),
                    child: Icon(
                      Icons.more_vert_rounded,
                      color: kTextoTerciario,
                      size: sw * 0.05,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _mostrarMenuCancion(SongModel c) {
    showModalBottomSheet(
      context: context,
      backgroundColor: kSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(top: 12, bottom: 8),
              decoration: BoxDecoration(
                color: kDivider,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.play_arrow_rounded, color: kCyan),
              title: Text(
                'Reproducir ahora',
                style: const TextStyle(color: kTextoPrimario),
              ),
              onTap: () {
                Navigator.pop(context);
                _playbackController.reproducirCancion(c);
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.playlist_add_rounded,
                color: kTextoSecundario,
              ),
              title: Text(
                'Agregar a la cola',
                style: const TextStyle(color: kTextoPrimario),
              ),
              onTap: () {
                Navigator.pop(context); /* TODO */
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  // ════════════════════════════════════════════════════════════════
  // LISTA DE CARPETAS [H3]
  // ════════════════════════════════════════════════════════════════
  Widget _buildListaCarpetas() {
    return FutureBuilder<List<String>>(
      future: _carpetasFuture,
      builder: (ctx, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator(color: kCyan));
        }
        if (snap.data == null || snap.data!.isEmpty) {
          return const Center(
            child: Text(
              'Sin carpetas.',
              style: TextStyle(color: kTextoSecundario),
            ),
          );
        }

        final carpetas = snap.data!;
        final mq = MediaQuery.of(ctx);
        final sw = mq.size.width;

        return ListView.separated(
          padding: EdgeInsets.only(
            top: sw * 0.02,
            bottom: mq.size.height * 0.14,
            left: sw * 0.04,
            right: sw * 0.04,
          ),
          itemCount: carpetas.length,
          separatorBuilder: (_, __) => Divider(
            height: 1,
            color: kDivider,
            indent: sw * 0.18,
            endIndent: 0,
          ),
          itemBuilder: (_, i) {
            final ruta = carpetas[i];
            final nombre = ruta.split('/').last;
            return InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => FolderSongsScreen(
                    rutaCarpeta: ruta,
                    nombreCarpeta: nombre,
                    reproducirCallback: _playbackController.reproducirCancion,
                  ),
                ),
              ),
              splashColor: kCyan.withOpacity(0.08),
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: sw * 0.03),
                child: Row(
                  children: [
                    Container(
                      width: sw * 0.13,
                      height: sw * 0.13,
                      decoration: BoxDecoration(
                        color: kSurface2,
                        borderRadius: BorderRadius.circular(sw * 0.03),
                      ),
                      child: Icon(
                        Icons.folder_rounded,
                        color: kCyan,
                        size: sw * 0.065,
                      ),
                    ),
                    SizedBox(width: sw * 0.035),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nombre,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: kTextoPrimario,
                              fontWeight: FontWeight.w600,
                              fontSize: sw * 0.036,
                            ),
                          ),
                          SizedBox(height: sw * 0.005),
                          Text(
                            ruta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: kTextoSecundario,
                              fontSize: sw * 0.028,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: kTextoTerciario,
                      size: sw * 0.05,
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ════════════════════════════════════════════════════════════════
  // MINI REPRODUCTOR — recibe PlaybackState ya resuelto, no lee
  // variables sueltas (eliminadas en la refactorización de rendimiento)
  // ════════════════════════════════════════════════════════════════
  Widget _buildMiniPlayer(MediaQueryData mq, PlaybackState st) {
    final sw = mq.size.width;
    final h = (sw * 0.195).clamp(70.0, 88.0);
    final maxD = st.duracionMs.toDouble();
    final posD = st.posicionMs.clamp(0, st.duracionMs).toDouble();

    return GestureDetector(
      onTap: _abrirPlayerModal,
      child: Container(
        height: h,
        margin: EdgeInsets.only(
          left: sw * 0.03,
          right: sw * 0.03,
          bottom: mq.padding.bottom > 0 ? mq.padding.bottom : sw * 0.03,
        ),
        decoration: BoxDecoration(
          color: kSurface2,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: kCyan.withOpacity(0.12),
              blurRadius: 20,
              offset: const Offset(0, 4),
            ),
            BoxShadow(
              color: Colors.black.withOpacity(0.5),
              blurRadius: 12,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Stack(
            children: [
              // Fila principal
              Padding(
                padding: EdgeInsets.symmetric(horizontal: sw * 0.035),
                child: Row(
                  children: [
                    // Carátula mini
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: QueryArtworkWidget(
                        key: ValueKey(st.idActual),
                        id: st.idActual,
                        type: ArtworkType.AUDIO,
                        artworkHeight: h * 0.62,
                        artworkWidth: h * 0.62,
                        artworkBorder: BorderRadius.circular(10),
                        artworkQuality: FilterQuality.medium,
                        keepOldArtwork: true,
                        nullArtworkWidget: Container(
                          width: h * 0.62,
                          height: h * 0.62,
                          decoration: BoxDecoration(
                            color: kSurface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.music_note,
                            color: kCyan,
                            size: h * 0.3,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: sw * 0.03),
                    // Título / artista
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            st.titulo,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: kTextoPrimario,
                              fontWeight: FontWeight.bold,
                              fontSize: sw * 0.033,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            st.artista,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: kTextoSecundario,
                              fontSize: sw * 0.028,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Play/Pause
                    GestureDetector(
                      onTap: _playbackController.togglePlayPause,
                      child: Container(
                        width: h * 0.52,
                        height: h * 0.52,
                        decoration: BoxDecoration(
                          color: kCyan,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          st.reproduciendo
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                          color: Colors.black,
                          size: h * 0.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Barra de progreso (parte inferior) — Slider M3 estándar,
              // delgado y sin thumb visible, sin onda
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                height: 2,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 2,
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 0,
                    ),
                    overlayShape: SliderComponentShape.noOverlay,
                    activeTrackColor: kCyan,
                    inactiveTrackColor: kDivider,
                  ),
                  child: Slider(
                    min: 0,
                    max: maxD,
                    value: posD.clamp(0, maxD),
                    onChanged: (v) => _playbackController
                        .actualizarPosicionOptimista(v.toInt()),
                    onChangeEnd: (v) => _playbackController.seekMs(v.toInt()),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Modal player ──────────────────────────────────────────────
  // [QUEUE-FIX] Ahora pasamos los ValueNotifiers directamente, no
  // valores estáticos capturados. Esto resuelve el bug de "la cola
  // no funciona bien": antes PlayerScreen recibía una List<SongModel>
  // congelada en el momento de abrir el modal y un StatefulBuilder
  // local (setM) que no tenía ninguna relación con el estado real de
  // reproducción. Ahora PlayerScreen escucha los mismos notifiers
  // que HomeScreen, así que reordenar/eliminar/saltar en la cola
  // afecta inmediatamente la reproducción real, sin importar si el
  // modal se cierra y se reabre.
  void _abrirPlayerModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => PlayerScreen(
        playback: _playbackController.playback,
        // [ARCH-3] La cola ahora viene de QueueController
        colaNotifier: _queueController.colaNotifier,
        bridge: HiFiBridge.instance,
        onPlayPause: _playbackController.togglePlayPause,
        onAnterior: _playbackController.anterior,
        onSiguiente: _playbackController.siguiente,
        onReproducirDeCola: _playbackController.reproducirCancion,
        onReordenarCola: _queueController.reordenarCola,
        onEliminarDeCola: _queueController.eliminarDeCola,
        onCerrar: () => Navigator.pop(ctx),
      ),
    );
  }
}
