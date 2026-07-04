// folder_songs_screen.dart v4.0 — AMOLED
// Ubicación: lib/presentation/screens/folder/folder_songs_screen.dart
import 'package:flutter/material.dart';
import 'package:on_audio_query/on_audio_query.dart';
import '../../../core/theme/app_theme.dart';

class FolderSongsScreen extends StatefulWidget {
  final String rutaCarpeta;
  final String nombreCarpeta;
  final Future<void> Function(SongModel) reproducirCallback;

  const FolderSongsScreen({
    super.key,
    required this.rutaCarpeta,
    required this.nombreCarpeta,
    required this.reproducirCallback,
  });

  @override
  State<FolderSongsScreen> createState() => _FolderSongsScreenState();
}

class _FolderSongsScreenState extends State<FolderSongsScreen> {
  late final Future<List<SongModel>> _future;
  int _reproduciendo = -1;

  @override
  void initState() {
    super.initState();
    _future = OnAudioQuery()
        .querySongs(
          sortType: SongSortType.TITLE,
          orderType: OrderType.ASC_OR_SMALLER,
          uriType: UriType.EXTERNAL,
          ignoreCase: true,
        )
        .then(
          (l) => l
              .where(
                (c) =>
                    c.isMusic == true &&
                    c.data != null &&
                    c.data!.startsWith(widget.rutaCarpeta),
              )
              .toList(),
        );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final sw = mq.size.width;

    return Scaffold(
      backgroundColor: kFondo,
      appBar: AppBar(
        backgroundColor: kFondo,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: kTextoPrimario,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.nombreCarpeta,
              style: TextStyle(
                color: kTextoPrimario,
                fontWeight: FontWeight.bold,
                fontSize: sw * 0.042,
              ),
            ),
            Text(
              widget.rutaCarpeta,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: kTextoSecundario, fontSize: sw * 0.026),
            ),
          ],
        ),
      ),
      body: FutureBuilder<List<SongModel>>(
        future: _future,
        builder: (_, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator(color: kCyan));
          }
          if (snap.data == null || snap.data!.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.folder_off_rounded,
                    size: 56,
                    color: kCyan.withOpacity(0.3),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Sin archivos de audio compatibles.',
                    style: TextStyle(color: kTextoSecundario),
                  ),
                ],
              ),
            );
          }

          final canciones = snap.data!;
          final artSz = sw * 0.12;

          return ListView.separated(
            padding: EdgeInsets.only(
              top: sw * 0.02,
              bottom: mq.padding.bottom + 16,
            ),
            itemCount: canciones.length,
            separatorBuilder: (_, __) =>
                Divider(height: 1, color: kDivider, indent: sw * 0.19),
            itemBuilder: (_, i) {
              final c = canciones[i];
              final esActual = _reproduciendo == c.id;
              final durMs = c.duration ?? 0;
              final dur = durMs > 0
                  ? '${durMs ~/ 60000}:${((durMs % 60000) ~/ 1000).toString().padLeft(2, '0')}'
                  : '--:--';

              return InkWell(
                onTap: () {
                  setState(() => _reproduciendo = c.id);
                  Navigator.pop(context);
                  widget.reproducirCallback(c);
                },
                splashColor: kCyan.withOpacity(0.08),
                child: Container(
                  color: esActual
                      ? kCyan.withOpacity(0.06)
                      : Colors.transparent,
                  padding: EdgeInsets.symmetric(
                    horizontal: sw * 0.04,
                    vertical: sw * 0.025,
                  ),
                  child: Row(
                    children: [
                      // Nº / indicador
                      SizedBox(
                        width: sw * 0.07,
                        child: esActual
                            ? Icon(
                                Icons.equalizer_rounded,
                                color: kCyan,
                                size: sw * 0.044,
                              )
                            : Text(
                                '${i + 1}',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: kTextoTerciario,
                                  fontSize: sw * 0.03,
                                ),
                              ),
                      ),
                      SizedBox(width: sw * 0.03),
                      // Carátula
                      ClipRRect(
                        borderRadius: BorderRadius.circular(artSz * 0.18),
                        child: QueryArtworkWidget(
                          id: c.id,
                          type: ArtworkType.AUDIO,
                          artworkHeight: artSz,
                          artworkWidth: artSz,
                          artworkBorder: BorderRadius.circular(artSz * 0.18),
                          artworkQuality: FilterQuality.medium,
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
                      SizedBox(width: sw * 0.035),
                      // Texto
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
                                fontSize: sw * 0.034,
                              ),
                            ),
                            SizedBox(height: sw * 0.005),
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
                      // Duración
                      Text(
                        dur,
                        style: TextStyle(
                          color: kTextoSecundario,
                          fontSize: sw * 0.029,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
