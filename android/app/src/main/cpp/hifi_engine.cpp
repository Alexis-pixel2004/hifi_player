// ============================================================
// hifi_engine.cpp — Implementación de HiFiAudioEngine
// Ubicación: android/app/src/main/cpp/hifi_engine.cpp
//
// Este archivo es tu native_bridge.cpp actual, con dos cambios
// estructurales (CERO cambios de lógica/comportamiento):
//   1. Ya no incluye <jni.h> (no lo necesita, eso es cosa del
//      bridge, no del motor)
//   2. Ya no tiene el bloque extern "C" al final — eso se movió
//      a native_bridge.cpp, que ahora es un archivo mucho más
//      corto y fácil de leer.
//
// El comportamiento del motor (streaming progresivo, atomics,
// pausa real, etc.) es idéntico al que ya tenías funcionando.
// ============================================================
#include "hifi_engine.h"
#include <android/log.h>
#include <algorithm>
#include <cstdio>
#include <cstring>

#define DR_FLAC_IMPLEMENTATION
#include "dr_flac.h"

#define LOG_TAG "HiFiEngine"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO,  LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

static constexpr uint64_t kBloqueFrames     = 4096;
static constexpr int      kColchonInicialMs = 900;

// ════════════════════════════════════════════════════════════════
// ENTRADA PRINCIPAL: abre el decodificador, lanza el hilo productor
// ════════════════════════════════════════════════════════════════
int HiFiAudioEngine::cargarYReproducirFlac(const char* rutaArchivo) {
    _detenerHiloCarga();
    _cerrarStream();
    mPausado.store(false);
    mStreamAbierto.store(false);

    std::string ruta(rutaArchivo);
    mCargando.store(true);
    mCancelarCarga.store(false);

    mHiloCarga = std::thread([this, ruta]() {
        _hiloProductor(ruta);
    });

    return 1;
}

void HiFiAudioEngine::pausar() {
    std::lock_guard<std::mutex> lock(mStreamMutex);
    if (mStream != nullptr) {
        mStream->requestPause();
        mPausado.store(true);
    }
}

void HiFiAudioEngine::reanudar() {
    std::lock_guard<std::mutex> lock(mStreamMutex);
    if (mStream != nullptr) {
        mStream->requestStart();
        mPausado.store(false);
    }
}

void HiFiAudioEngine::interrumpirMotor() {
    _detenerHiloCarga();
    _cerrarStream();
    mAudioBufferRAM.clear();
    mAudioBufferRAM.shrink_to_fit();
    mTotalMuestrasRAM.store(0);
    mMuestrasCargadasRAM.store(0);
    mMuestraActual.store(0);
    mPausado.store(false);
    mStreamAbierto.store(false);
}

void HiFiAudioEngine::saltarAPosicion(int ms) {
    if (mCanalesArchivo == 0 || mSampleRateArchivo == 0) return;
    uint64_t total = mTotalMuestrasRAM.load(std::memory_order_relaxed);
    if (total == 0) return;

    uint64_t frame   = ((uint64_t)ms * (uint64_t)mSampleRateArchivo) / 1000ULL;
    uint64_t muestra = frame * mCanalesArchivo;

    uint64_t cargado = mMuestrasCargadasRAM.load(std::memory_order_relaxed);
    uint64_t limite = (cargado >= (uint64_t)mCanalesArchivo)
                       ? cargado - mCanalesArchivo : 0;

    if (muestra > limite) muestra = limite;
    if (muestra + (uint64_t)mCanalesArchivo >= total) {
        muestra = total > (uint64_t)mCanalesArchivo ? total - mCanalesArchivo : 0;
    }
    mMuestraActual.store(muestra, std::memory_order_relaxed);
}

int HiFiAudioEngine::obtenerPosicionMs() {
    if (mCanalesArchivo == 0 || mSampleRateArchivo == 0) return 0;
    uint64_t frames = mMuestraActual.load(std::memory_order_relaxed) / mCanalesArchivo;
    return (int)((frames * 1000ULL) / (uint64_t)mSampleRateArchivo);
}

int HiFiAudioEngine::obtenerProgresoCargaMs() {
    if (mCanalesArchivo == 0 || mSampleRateArchivo == 0) return 0;
    uint64_t frames = mMuestrasCargadasRAM.load(std::memory_order_relaxed) / mCanalesArchivo;
    return (int)((frames * 1000ULL) / (uint64_t)mSampleRateArchivo);
}

bool HiFiAudioEngine::estaReproduciendo() {
    if (mPausado.load()) return false;
    std::lock_guard<std::mutex> lock(mStreamMutex);
    if (mStream == nullptr) return false;
    return mStream->getState() == oboe::StreamState::Started;
}

bool HiFiAudioEngine::yaEstaSonando() {
    return mStreamAbierto.load();
}

int HiFiAudioEngine::sampleRateStreamReal() {
    std::lock_guard<std::mutex> lock(mStreamMutex);
    if (mStream == nullptr) return mSampleRateArchivo;
    return mStream->getSampleRate();
}

oboe::AudioFormat HiFiAudioEngine::formatoStreamReal() {
    std::lock_guard<std::mutex> lock(mStreamMutex);
    if (mStream == nullptr) return oboe::AudioFormat::Float;
    return mStream->getFormat();
}

int HiFiAudioEngine::deviceIdStream() {
    std::lock_guard<std::mutex> lock(mStreamMutex);
    if (mStream == nullptr) return -1;
    return mStream->getDeviceId();
}

bool HiFiAudioEngine::esModoExclusivo() {
    std::lock_guard<std::mutex> lock(mStreamMutex);
    if (mStream == nullptr) return false;
    return mStream->getSharingMode() == oboe::SharingMode::Exclusive;
}

// ════════════════════════════════════════════════════════════════
// CALLBACK DE AUDIO — hilo de tiempo real de Oboe
// ════════════════════════════════════════════════════════════════
oboe::DataCallbackResult HiFiAudioEngine::onAudioReady(
        oboe::AudioStream* stream,
        void* audioData,
        int32_t numFrames) {

    float*   out    = static_cast<float*>(audioData);
    int      ch     = stream->getChannelCount();
    uint64_t total  = mTotalMuestrasRAM.load(std::memory_order_relaxed);
    uint64_t cargado = mMuestrasCargadasRAM.load(std::memory_order_relaxed);
    uint64_t pos    = mMuestraActual.load(std::memory_order_relaxed);
    uint64_t needed = (uint64_t)numFrames * ch;

    if (mAudioBufferRAM.empty() || total == 0) {
        memset(audioData, 0, needed * sizeof(float));
        return oboe::DataCallbackResult::Continue;
    }

    if (pos >= total) {
        memset(audioData, 0, needed * sizeof(float));
        return oboe::DataCallbackResult::Stop;
    }

    uint64_t disponibleReal = (cargado > pos) ? (cargado - pos) : 0;
    uint64_t toCopy = std::min(needed, disponibleReal);

    if (toCopy > 0) {
        memcpy(out, &mAudioBufferRAM[pos], toCopy * sizeof(float));
    }
    if (toCopy < needed) {
        memset(out + toCopy, 0, (needed - toCopy) * sizeof(float));
    }

    mMuestraActual.store(pos + toCopy, std::memory_order_relaxed);
    return oboe::DataCallbackResult::Continue;
}

// ════════════════════════════════════════════════════════════════
// HILO PRODUCTOR — streaming progresivo
// ════════════════════════════════════════════════════════════════
void HiFiAudioEngine::_hiloProductor(const std::string& ruta) {
    LOGI("[PRODUCTOR] Abriendo FLAC: %s", ruta.c_str());

    drflac* dec = drflac_open_file(ruta.c_str(), nullptr);
    if (!dec) {
        LOGE("[PRODUCTOR] No se pudo abrir: %s", ruta.c_str());
        mCargando.store(false);
        return;
    }

    mCanalesArchivo    = dec->channels;
    mSampleRateArchivo = dec->sampleRate;
    uint64_t totalFrames   = dec->totalPCMFrameCount;
    uint64_t totalMuestras = totalFrames * mCanalesArchivo;

    LOGI("[PRODUCTOR] %d Hz | %d ch | %llu frames totales",
         mSampleRateArchivo, mCanalesArchivo, (unsigned long long)totalFrames);

    mTotalMuestrasRAM.store(totalMuestras);
    mMuestrasCargadasRAM.store(0);
    mMuestraActual.store(0);

    mAudioBufferRAM.clear();
    mAudioBufferRAM.resize(totalMuestras);

    uint64_t framesColchon = ((uint64_t)kColchonInicialMs * (uint64_t)mSampleRateArchivo) / 1000ULL;
    framesColchon = std::min(framesColchon, totalFrames);

    std::vector<drflac_int32> tmpInt(kBloqueFrames * mCanalesArchivo);
    uint64_t framesCargados = 0;
    bool streamYaAbierto = false;

    while (framesCargados < totalFrames) {
        if (mCancelarCarga.load()) {
            LOGI("[PRODUCTOR] Cancelado por nueva solicitud.");
            drflac_close(dec);
            mCargando.store(false);
            return;
        }

        uint64_t porLeer = std::min(kBloqueFrames, totalFrames - framesCargados);
        uint64_t leidos  = drflac_read_pcm_frames_s32(dec, porLeer, tmpInt.data());
        if (leidos == 0) break;

        uint64_t base  = framesCargados * mCanalesArchivo;
        uint64_t count = leidos * mCanalesArchivo;

        for (uint64_t i = 0; i < count; ++i) {
            mAudioBufferRAM[base + i] = tmpInt[i] / 2147483648.0f;
        }

        framesCargados += leidos;
        mMuestrasCargadasRAM.store(framesCargados * mCanalesArchivo, std::memory_order_relaxed);

        if (!streamYaAbierto && framesCargados >= framesColchon) {
            streamYaAbierto = true;
            LOGI("[PRODUCTOR] Colchón de %dms listo (%llu frames). Abriendo DAC...",
                 kColchonInicialMs, (unsigned long long)framesCargados);
            _abrirStream(mSampleRateArchivo, mCanalesArchivo);
            mStreamAbierto.store(true);
        }
    }

    drflac_close(dec);
    mMuestrasCargadasRAM.store(totalMuestras);

    if (!streamYaAbierto) {
        LOGI("[PRODUCTOR] Archivo más corto que el colchón inicial. Abriendo DAC ahora.");
        _abrirStream(mSampleRateArchivo, mCanalesArchivo);
        mStreamAbierto.store(true);
    }

    LOGI("[PRODUCTOR] ¡Decodificación completa en segundo plano! %llu muestras.",
         (unsigned long long)totalMuestras);
    mCargando.store(false);
}

void HiFiAudioEngine::_abrirStream(int sr, int ch) {
    std::lock_guard<std::mutex> lock(mStreamMutex);

    oboe::AudioStreamBuilder builder;
    builder.setDirection(oboe::Direction::Output)
           ->setPerformanceMode(oboe::PerformanceMode::LowLatency)
           ->setSharingMode(oboe::SharingMode::Exclusive)
           ->setFormat(oboe::AudioFormat::Float)
           ->setSampleRate(sr)
           ->setChannelCount(ch)
           ->setDataCallback(this)
           ->setUsage(oboe::Usage::Media)
           ->setContentType(oboe::ContentType::Music);

    oboe::Result res = builder.openStream(&mStream);

    if (res != oboe::Result::OK) {
        LOGI("[STREAM] Exclusive/%dHz falló (%s). Fallback a Shared/auto.",
             sr, oboe::convertToText(res));
        if (mStream != nullptr) {
            mStream->close();
            mStream = nullptr;
        }
        builder.setSampleRate(oboe::Unspecified)
               ->setSharingMode(oboe::SharingMode::Shared);
        res = builder.openStream(&mStream);
    }

    if (res == oboe::Result::OK && mStream != nullptr) {
        LOGI("[STREAM] Abierto: %d Hz (solicitado %d Hz), %d ch, modo %s",
             mStream->getSampleRate(), sr, mStream->getChannelCount(),
             mStream->getSharingMode() == oboe::SharingMode::Exclusive
                 ? "Exclusivo" : "Compartido");
        mMuestraActual.store(0);
        mStream->requestStart();
    } else {
        LOGE("[STREAM] Error fatal al abrir DAC: %s", oboe::convertToText(res));
        mStream = nullptr;
    }
}

void HiFiAudioEngine::_cerrarStream() {
    std::lock_guard<std::mutex> lock(mStreamMutex);
    if (mStream != nullptr) {
        mStream->requestStop();
        mStream->close();
        mStream = nullptr;
    }
}

void HiFiAudioEngine::_detenerHiloCarga() {
    mCancelarCarga.store(true);
    if (mHiloCarga.joinable()) {
        mHiloCarga.join();
    }
    mCargando.store(false);
}

// ── Singleton global del motor ──────────────────────────────────
// Antes vivía como variable global suelta en el mismo archivo que
// los extern "C". Ahora está encapsulado en una función, así que
// native_bridge.cpp no tiene una variable global propia — solo
// pide el puntero cuando lo necesita.
HiFiAudioEngine* getHiFiEngine() {
    static HiFiAudioEngine* instance = new HiFiAudioEngine();
    return instance;
}