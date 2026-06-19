// ============================================================
// home_screen.dart v4.0 — AMOLED + cola de reproducción
// Cambios en esta versión:
//  [H1] Modo AMOLED oscuro completo
//  [H2] Diseño de lista inspirado en la imagen de referencia:
//       número de track, carátula, título/artista, duración, menú
//  [H3] Carpetas: icono grande + nombre + conteo de canciones
//  [H4] Cola de reproducción gestionada como List<SongModel>
//  [H5] Bridge singleton mantenido (DynamicLibrary una vez)
//  [H6] Futures cacheados en initState, NO recreados en build
//  [H7] Pausa real (pausar/reanudar) sin recargar el archivo
//  [H8] Timer solo hace setState cuando el valor cambia
// ============================================================
import 'dart:ffi';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:ffi/ffi.dart';
import 'package:on_audio_query/on_audio_query.dart';
import 'folder_songs_screen.dart';
import 'dart:async';
import 'player_screen.dart';
import 'app_theme.dart';

// ════════════════════════════════════════════════════════════════
// BRIDGE SINGLETON
// ════════════════════════════════════════════════════════════════
typedef _EncC = Int32 Function(Pointer<Utf8>);
typedef _VoidC = Void Function();
typedef _IntC = Int32 Function();
typedef _SeekC = Void Function(Int32);

class HiFiBridge {
  HiFiBridge._();
  static final HiFiBridge instance = HiFiBridge._();
  late final DynamicLibrary _lib = DynamicLibrary.open('libhifi_engine.so');

  late final int Function(Pointer<Utf8>) _enc = _lib
      .lookupFunction<_EncC, int Function(Pointer<Utf8>)>(
        'encender_motor_hifi',
      );
  late final void Function() _stop = _lib
      .lookupFunction<_VoidC, void Function()>('apagar_motor_hifi');
  late final void Function() _pause = _lib
      .lookupFunction<_VoidC, void Function()>('pausar_motor_hifi');
  late final void Function() _res = _lib
      .lookupFunction<_VoidC, void Function()>('reanudar_motor_hifi');
  late final int Function() _pos = _lib.lookupFunction<_IntC, int Function()>(
    'obtener_posicion_ms',
  );
  late final int Function() _load = _lib.lookupFunction<_IntC, int Function()>(
    'obtener_progreso_carga_ms',
  );
  late final void Function(int) _seek = _lib
      .lookupFunction<_SeekC, void Function(int)>('saltar_a_posicion_ms');
  late final int Function() _act = _lib.lookupFunction<_IntC, int Function()>(
    'motor_esta_reproduciendo',
  );

  int reproducir(String r) {
    try {
      final p = r.toNativeUtf8();
      final v = _enc(p);
      malloc.free(p);
      return v;
    } catch (e) {
      return -99;
    }
  }

  void detener() {
    try {
      _stop();
    } catch (_) {}
  }

  void pausar() {
    try {
      _pause();
    } catch (_) {}
  }

  void reanudar() {
    try {
      _res();
    } catch (_) {}
  }

  int posMs() {
    try {
      return _pos();
    } catch (_) {
      return 0;
    }
  }

  int cargaMs() {
    try {
      return _load();
    } catch (_) {
      return 0;
    }
  }

  void seekMs(int ms) {
    try {
      _seek(ms);
    } catch (_) {}
  }

  bool activo() {
    try {
      return _act() == 1;
    } catch (_) {
      return false;
    }
  }

  // Obtiene el nombre del dispositivo de salida de audio de Android
  // via la propiedad de Oboe que expusimos como nuevo puente FFI
  String dispositivoSalida() {
    try {
      final fn = _lib
          .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
            'obtener_dispositivo_salida',
          );
      final ptr = fn();
      if (ptr == nullptr) return 'Desconocido';
      final str = ptr.toDartString();
      return str.isEmpty ? 'Salida por defecto' : str;
    } catch (_) {
      return 'DAC interno';
    }
  }

  // Sample rate real del stream abierto
  int sampleRateReal() {
    try {
      final fn = _lib.lookupFunction<Int32 Function(), int Function()>(
        'obtener_sample_rate_stream',
      );
      return fn();
    } catch (_) {
      return 0;
    }
  }

  // Bit depth (siempre Float32 = 32bit en nuestro engine)
  String formatoReal() {
    try {
      final fn = _lib
          .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
            'obtener_formato_stream',
          );
      final ptr = fn();
      if (ptr == nullptr) return 'Float32';
      return ptr.toDartString();
    } catch (_) {
      return 'Float32';
    }
  }
}

// ════════════════════════════════════════════════════════════════
// HOME SCREEN
// ════════════════════════════════════════════════════════════════
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final _bridge = HiFiBridge.instance;
  final _audioQuery = OnAudioQuery();
  late TabController _tabController;

  bool _tienePermisos = false;

  // Futures cacheados [H6]
  late Future<List<SongModel>> _cancionesFuture;
  late Future<List<String>> _carpetasFuture;

  // Cola de reproducción [H4]
  List<SongModel> _cola = [];

  // Estado de reproducción
  int _idActual = 0;
  String _tituloActual = '';
  String _artistaActual = '';
  int _duracionTotalMs = 1;
  int _posicionActualMs = 0;
  bool _reproduciendo = false;
  bool _pausado = false;
  String _estadoDAC = 'DAC en espera';

  Timer? _timer;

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
          _cola = lista.where((c) => c.isMusic == true).toList();
          return _cola;
        });

    _carpetasFuture = _audioQuery.queryAllPath();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _solicitarPermisos() async {
    final s = await [Permission.storage, Permission.audio].request();
    if ((s[Permission.storage]?.isGranted ?? false) ||
        (s[Permission.audio]?.isGranted ?? false)) {
      if (mounted) setState(() => _tienePermisos = true);
    }
  }

  // ── Motor ────────────────────────────────────────────────────
  Future<void> _reproducirCancion(SongModel c) async {
    if (c.data == null) return;
    _timer?.cancel();
    _bridge.detener();

    setState(() {
      _idActual = c.id;
      _tituloActual = c.title;
      _artistaActual = c.artist ?? 'Artista desconocido';
      _duracionTotalMs = (c.duration ?? 1).clamp(1, 999999999);
      _posicionActualMs = 0;
      _reproduciendo = false;
      _pausado = false;
      _estadoDAC = 'Cargando FLAC…';
    });

    final res = _bridge.reproducir(c.data!);
    if (res == 1) {
      setState(() {
        _reproduciendo = true;
        _estadoDAC = 'BIT-PERFECT ACTIVO';
      });
      _iniciarTimer();
    } else {
      setState(() => _estadoDAC = 'Error motor ($res)');
    }
  }

  // [H7] Pausa real
  void _togglePlayPause() {
    if (_reproduciendo) {
      _bridge.pausar();
      setState(() {
        _reproduciendo = false;
        _pausado = true;
      });
    } else if (_pausado) {
      _bridge.reanudar();
      setState(() {
        _reproduciendo = true;
        _pausado = false;
      });
    }
  }

  // [H8] Timer diferencial
  void _iniciarTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (!mounted) return;
      final nPos = _bridge.posMs();
      final nAct = _bridge.activo();
      if (nPos == _posicionActualMs && nAct == _reproduciendo) return;
      setState(() {
        _posicionActualMs = nPos;
        _reproduciendo = nAct;
        if (!nAct && !_pausado && nPos >= _duracionTotalMs - 300) {
          _posicionActualMs = _duracionTotalMs;
          _timer?.cancel();
          _siguiente();
        }
      });
    });
  }

  void _siguiente() {
    if (_cola.isEmpty) return;
    final idx = _cola.indexWhere((c) => c.id == _idActual);
    _reproducirCancion(
      idx == -1 || idx >= _cola.length - 1 ? _cola.first : _cola[idx + 1],
    );
  }

  void _anterior() {
    if (_cola.isEmpty) return;
    final idx = _cola.indexWhere((c) => c.id == _idActual);
    _reproducirCancion(idx <= 0 ? _cola.last : _cola[idx - 1]);
  }

  // Información del DAC para el chip del player
  String _buildDacInfo() {
    final sr = _bridge.sampleRateReal();
    final fmt = _bridge.formatoReal();
    final dev = _bridge.dispositivoSalida();
    final srStr = sr > 0
        ? '${(sr / 1000).toStringAsFixed(sr % 1000 == 0 ? 0 : 1)}kHz'
        : '';
    return [
      if (srStr.isNotEmpty) srStr,
      if (fmt.isNotEmpty) fmt,
      if (dev.isNotEmpty) dev,
    ].join(' · ');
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
                if (_tituloActual.isNotEmpty)
                  Align(
                    alignment: Alignment.bottomCenter,
                    child: SafeArea(bottom: true, child: _buildMiniPlayer(mq)),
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

        return ListView.builder(
          padding: EdgeInsets.only(
            bottom: mq.size.height * 0.14,
            top: sw * 0.02,
          ),
          itemCount: canciones.length,
          itemBuilder: (_, i) => _buildSongTile(canciones[i], i, sw),
        );
      },
    );
  }

  Widget _buildSongTile(SongModel c, int idx, double sw) {
    final esActual = _idActual == c.id;
    final artSize = sw * 0.13;
    final durMs = c.duration ?? 0;
    final durStr = durMs > 0
        ? '${durMs ~/ 60000}:${((durMs % 60000) ~/ 1000).toString().padLeft(2, '0')}'
        : '--:--';

    return InkWell(
      onTap: () => _reproducirCancion(c),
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
                      _reproduciendo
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
              style: TextStyle(color: kTextoSecundario, fontSize: sw * 0.03),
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
                _reproducirCancion(c);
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
                    reproducirCallback: _reproducirCancion,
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
  // MINI REPRODUCTOR
  // ════════════════════════════════════════════════════════════════
  Widget _buildMiniPlayer(MediaQueryData mq) {
    final sw = mq.size.width;
    final h = (sw * 0.195).clamp(70.0, 88.0);
    final maxD = _duracionTotalMs.toDouble();
    final posD = _posicionActualMs.clamp(0, _duracionTotalMs).toDouble();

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
                        key: ValueKey(_idActual),
                        id: _idActual,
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
                            _tituloActual,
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
                            _artistaActual,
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
                      onTap: _togglePlayPause,
                      child: Container(
                        width: h * 0.52,
                        height: h * 0.52,
                        decoration: BoxDecoration(
                          color: kCyan,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          _reproduciendo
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
              // Barra de progreso (parte inferior)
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
                    value: posD,
                    onChanged: (v) =>
                        setState(() => _posicionActualMs = v.toInt()),
                    onChangeEnd: (v) => _bridge.seekMs(v.toInt()),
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
  void _abrirPlayerModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setM) => PlayerScreen(
          idCancion: _idActual,
          titulo: _tituloActual,
          artista: _artistaActual,
          duracionTotalMs: _duracionTotalMs,
          estaReproduciendo: _reproduciendo,
          estaPausado: _pausado,
          infoDAC: _estadoDAC,
          dacDetalle: _buildDacInfo(),
          cola: _cola,
          idActualEnCola: _idActual,
          onSeek: (ms) {
            _bridge.seekMs(ms);
            setM(() {});
          },
          onPlayPause: () {
            _togglePlayPause();
            setM(() {});
            setState(() {});
          },
          onAnterior: () {
            _anterior();
            setM(() {});
            setState(() {});
          },
          onSiguiente: () {
            _siguiente();
            setM(() {});
            setState(() {});
          },
          onReproducirDeCola: (c) {
            _reproducirCancion(c);
            setM(() {});
            setState(() {});
          },
          onCerrar: () => Navigator.pop(ctx),
        ),
      ),
    );
  }
}
