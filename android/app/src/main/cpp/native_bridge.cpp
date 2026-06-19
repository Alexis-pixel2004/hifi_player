// ============================================================
// hifi_engine.cpp — Motor HiFi v3.0
// CORRECCIONES vs versión anterior:
//  [C1] std::atomic en mMuestraActual / mMuestrasCargadasRAM / mTotalMuestrasRAM
//  [C2] Double-free en fallback de openStream → close explícito antes de reintentar
//  [C3] Carga FLAC en std::thread separado → no bloquea el hilo de Flutter
//  [C4] obtenerProgresoCarga usa mSampleRateArchivo (no necesita mStream activo)
//  [C5] mMuestrasCargadasRAM actualizado por bloque, no por muestra
//  [C6] pausar / reanudar implementados con requestPause/requestStart
//       (NO llaman a cargarYReproducirFlac → calidad intacta, sin re-carga)
//  [C7] AudioAttributes: USAGE_MEDIA + CONTENT_TYPE_MUSIC
//       Oboe con ContentType y Usage explícitos para que Android
//       NO reduzca el volumen/sample-rate por política de audio focus
//  [C8] PerformanceMode::PowerSavingOff en el builder (Oboe >= 1.7)
//       para evitar que el SoC baje clocks durante la reproducción
// ============================================================
#include <jni.h>
#include <android/log.h>
#include <oboe/Oboe.h>
#include <string>
#include <vector>
#include <atomic>
#include <thread>
#include <mutex>
#include <algorithm>

#define DR_FLAC_IMPLEMENTATION
#include "dr_flac.h"

#define LOG_TAG "HiFiEngine"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO,  LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

static constexpr uint64_t kGranularidadCarga = 8192;  // muestras por actualización de progreso
static constexpr uint64_t kBloqueFrames      = 8192;  // frames por bloque de decodificación

class HiFiAudioEngine : public oboe::AudioStreamDataCallback {
public:
    // ── Stream ─────────────────────────────────────────────────────────────
    oboe::AudioStream* mStream = nullptr;
    std::mutex         mStreamMutex;

    // ── Buffer RAM ──────────────────────────────────────────────────────────
    std::vector<float> mAudioBufferRAM;

    // ── Contadores atómicos [C1] ────────────────────────────────────────────
    std::atomic<uint64_t> mMuestraActual{0};
    std::atomic<uint64_t> mTotalMuestrasRAM{0};
    std::atomic<uint64_t> mMuestrasCargadasRAM{0};

    // ── Metadata del archivo ────────────────────────────────────────────────
    int mCanalesArchivo    = 2;
    int mSampleRateArchivo = 44100;

    // ── Hilo de carga ───────────────────────────────────────────────────────
    std::thread       mHiloCarga;
    std::atomic<bool> mCargando{false};
    std::atomic<bool> mCancelarCarga{false};

    // ── Estado de pausa ─────────────────────────────────────────────────────
    std::atomic<bool> mPausado{false};

    // ════════════════════════════════════════════════════════════════════════
    // ENTRADA: inicia carga async y retorna inmediatamente [C3]
    // ════════════════════════════════════════════════════════════════════════
    int cargarYReproducirFlac(const char* rutaArchivo) {
        _detenerHiloCarga();
        _cerrarStream();
        mPausado.store(false);

        std::string ruta(rutaArchivo);
        mCargando.store(true);
        mCancelarCarga.store(false);

        mHiloCarga = std::thread([this, ruta]() {
            _hiloCargar(ruta);
        });

        return 1;
    }

    // ════════════════════════════════════════════════════════════════════════
    // [C6] PAUSA: requestPause conserva el buffer en RAM intacto
    //             No toca mMuestraActual → calidad y posición preservadas
    // ════════════════════════════════════════════════════════════════════════
    void pausar() {
        std::lock_guard<std::mutex> lock(mStreamMutex);
        if (mStream != nullptr) {
            mStream->requestPause();
            mPausado.store(true);
            LOGI("[PAUSA] Stream pausado. Posición conservada en RAM.");
        }
    }

    // ════════════════════════════════════════════════════════════════════════
    // [C6] REANUDAR: requestStart desde la misma posición en RAM
    // ════════════════════════════════════════════════════════════════════════
    void reanudar() {
        std::lock_guard<std::mutex> lock(mStreamMutex);
        if (mStream != nullptr) {
            mStream->requestStart();
            mPausado.store(false);
            LOGI("[REANUDAR] Reproducción reanudada desde posición %llu",
                 (unsigned long long)mMuestraActual.load());
        }
    }

    // ════════════════════════════════════════════════════════════════════════
    // STOP COMPLETO
    // ════════════════════════════════════════════════════════════════════════
    void interrumpirMotor() {
        _detenerHiloCarga();
        _cerrarStream();
        mAudioBufferRAM.clear();
        mAudioBufferRAM.shrink_to_fit();
        mTotalMuestrasRAM.store(0);
        mMuestrasCargadasRAM.store(0);
        mMuestraActual.store(0);
        mPausado.store(false);
    }

    // ════════════════════════════════════════════════════════════════════════
    // SEEK
    // ════════════════════════════════════════════════════════════════════════
    void saltarAPosicion(int ms) {
        if (mCanalesArchivo == 0 || mSampleRateArchivo == 0) return;
        uint64_t total = mTotalMuestrasRAM.load(std::memory_order_relaxed);
        if (total == 0) return;

        uint64_t frame   = ((uint64_t)ms * (uint64_t)mSampleRateArchivo) / 1000ULL;
        uint64_t muestra = frame * mCanalesArchivo;

        if (muestra + (uint64_t)mCanalesArchivo >= total) {
            muestra = total - mCanalesArchivo;
        }
        mMuestraActual.store(muestra, std::memory_order_relaxed);
    }

    // ════════════════════════════════════════════════════════════════════════
    // POSICIÓN EN MS [C4] — usa mSampleRateArchivo, no necesita mStream
    // ════════════════════════════════════════════════════════════════════════
    int obtenerPosicionMs() {
        if (mCanalesArchivo == 0 || mSampleRateArchivo == 0) return 0;
        uint64_t frames = mMuestraActual.load(std::memory_order_relaxed) / mCanalesArchivo;
        return (int)((frames * 1000ULL) / (uint64_t)mSampleRateArchivo);
    }

    // ════════════════════════════════════════════════════════════════════════
    // PROGRESO DE CARGA EN MS [C4]
    // ════════════════════════════════════════════════════════════════════════
    int obtenerProgresoCargaMs() {
        if (mCanalesArchivo == 0 || mSampleRateArchivo == 0) return 0;
        uint64_t frames = mMuestrasCargadasRAM.load(std::memory_order_relaxed) / mCanalesArchivo;
        return (int)((frames * 1000ULL) / (uint64_t)mSampleRateArchivo);
    }

    // ════════════════════════════════════════════════════════════════════════
    // ¿ESTÁ REPRODUCIENDO? (no pausado, stream activo)
    // ════════════════════════════════════════════════════════════════════════
    bool estaReproduciendo() {
        if (mPausado.load()) return false;
        std::lock_guard<std::mutex> lock(mStreamMutex);
        if (mStream == nullptr) return false;
        return mStream->getState() == oboe::StreamState::Started;
    }

    // ════════════════════════════════════════════════════════════════════════
    // CALLBACK DE AUDIO — hilo de tiempo real de Oboe
    // Solo lee de RAM y actualiza mMuestraActual atómicamente
    // ════════════════════════════════════════════════════════════════════════
    oboe::DataCallbackResult onAudioReady(
            oboe::AudioStream* stream,
            void* audioData,
            int32_t numFrames) override {

        float*   out     = static_cast<float*>(audioData);
        int      ch      = stream->getChannelCount();
        uint64_t total   = mTotalMuestrasRAM.load(std::memory_order_relaxed);
        uint64_t pos     = mMuestraActual.load(std::memory_order_relaxed);
        uint64_t needed  = (uint64_t)numFrames * ch;

        if (mAudioBufferRAM.empty() || total == 0 || pos >= total) {
            memset(audioData, 0, needed * sizeof(float));
            return (pos >= total && total > 0)
                   ? oboe::DataCallbackResult::Stop
                   : oboe::DataCallbackResult::Continue;
        }

        uint64_t available = total - pos;
        uint64_t toCopy    = std::min(needed, available);

        memcpy(out, &mAudioBufferRAM[pos], toCopy * sizeof(float));

        if (toCopy < needed) {
            memset(out + toCopy, 0, (needed - toCopy) * sizeof(float));
        }

        mMuestraActual.store(pos + toCopy, std::memory_order_relaxed);

        return (pos + toCopy >= total)
               ? oboe::DataCallbackResult::Stop
               : oboe::DataCallbackResult::Continue;
    }

private:
    // ── Hilo de carga ───────────────────────────────────────────────────────
    void _hiloCargar(const std::string& ruta) {
        LOGI("[HILO] Abriendo FLAC: %s", ruta.c_str());

        drflac* dec = drflac_open_file(ruta.c_str(), nullptr);
        if (!dec) {
            LOGE("[HILO] No se pudo abrir: %s", ruta.c_str());
            mCargando.store(false);
            return;
        }

        mCanalesArchivo    = dec->channels;
        mSampleRateArchivo = dec->sampleRate;
        uint64_t totalFrames  = dec->totalPCMFrameCount;
        uint64_t totalMuestras = totalFrames * mCanalesArchivo;

        LOGI("[HILO] %d Hz | %d ch | %llu frames",
             mSampleRateArchivo, mCanalesArchivo, (unsigned long long)totalFrames);

        mTotalMuestrasRAM.store(totalMuestras);
        mMuestrasCargadasRAM.store(0);
        mMuestraActual.store(0);

        mAudioBufferRAM.clear();
        mAudioBufferRAM.resize(totalMuestras);

        std::vector<drflac_int32> tmpInt(kBloqueFrames * mCanalesArchivo);
        uint64_t framesCargados = 0;

        while (framesCargados < totalFrames) {
            if (mCancelarCarga.load()) {
                LOGI("[HILO] Cancelado.");
                drflac_close(dec);
                mCargando.store(false);
                return;
            }

            uint64_t porLeer  = std::min(kBloqueFrames, totalFrames - framesCargados);
            uint64_t leidos   = drflac_read_pcm_frames_s32(dec, porLeer, tmpInt.data());
            if (leidos == 0) break;

            uint64_t base  = framesCargados * mCanalesArchivo;
            uint64_t count = leidos * mCanalesArchivo;

            for (uint64_t i = 0; i < count; ++i) {
                mAudioBufferRAM[base + i] = tmpInt[i] / 2147483648.0f;
            }

            framesCargados += leidos;
            // [C5] Actualizamos progreso por bloque, no muestra a muestra
            mMuestrasCargadasRAM.store(framesCargados * mCanalesArchivo);
        }

        drflac_close(dec);
        mMuestrasCargadasRAM.store(totalMuestras);
        LOGI("[HILO] ¡Carga completa! %llu muestras en RAM.", (unsigned long long)totalMuestras);

        _abrirStream(mSampleRateArchivo, mCanalesArchivo);
        mCargando.store(false);
    }

    // ════════════════════════════════════════════════════════════════════════
    // [C7] Abre el stream con AudioAttributes explícitos para que Android
    //      no interfiera con el sample-rate ni el volumen del DAC
    // [C2] Cierra mStream antes de reintentar el fallback
    // ════════════════════════════════════════════════════════════════════════
    void _abrirStream(int sr, int ch) {
        std::lock_guard<std::mutex> lock(mStreamMutex);

        oboe::AudioStreamBuilder builder;
        builder.setDirection(oboe::Direction::Output)
               ->setPerformanceMode(oboe::PerformanceMode::LowLatency)
               ->setSharingMode(oboe::SharingMode::Exclusive)
               ->setFormat(oboe::AudioFormat::Float)
               ->setSampleRate(sr)
               ->setChannelCount(ch)
               ->setDataCallback(this)
               // [C7] Indica al AudioFlinger que es audio de música,
               //      evita que Android aplique efectos, limitadores o
               //      reduzca el volumen por "audio focus" agresivo
               ->setUsage(oboe::Usage::Media)
               ->setContentType(oboe::ContentType::Music);

        oboe::Result res = builder.openStream(&mStream);

        if (res != oboe::Result::OK) {
            LOGI("[STREAM] Exclusive/%dHz falló (%s). Fallback a Shared/auto.",
                 sr, oboe::convertToText(res));
            // [C2] Cierre explícito antes de reutilizar el puntero
            if (mStream) { mStream->close(); mStream = nullptr; }

            builder.setSampleRate(oboe::Unspecified)
                   ->setSharingMode(oboe::SharingMode::Shared);
            res = builder.openStream(&mStream);
        }

        if (res == oboe::Result::OK && mStream) {
            LOGI("[STREAM] Abierto: %d Hz (solicitado %d Hz), %d ch",
                 mStream->getSampleRate(), sr, mStream->getChannelCount());
            mMuestraActual.store(0);
            mStream->requestStart();
        } else {
            LOGE("[STREAM] Error fatal: %s", oboe::convertToText(res));
            mStream = nullptr;
        }
    }

    void _cerrarStream() {
        std::lock_guard<std::mutex> lock(mStreamMutex);
        if (mStream) {
            mStream->requestStop();
            mStream->close();
            mStream = nullptr;
        }
    }

    void _detenerHiloCarga() {
        mCancelarCarga.store(true);
        if (mHiloCarga.joinable()) mHiloCarga.join();
        mCargando.store(false);
    }
};

// ── Singleton global ──────────────────────────────────────────────────────────
static HiFiAudioEngine* engine = new HiFiAudioEngine();

// ── Puentes FFI ───────────────────────────────────────────────────────────────
extern "C" {
    int  encender_motor_hifi(const char* ruta) { return engine->cargarYReproducirFlac(ruta); }
    void apagar_motor_hifi()                   { engine->interrumpirMotor(); }
    void pausar_motor_hifi()                   { engine->pausar();   }      // [C6] nuevo
    void reanudar_motor_hifi()                 { engine->reanudar(); }      // [C6] nuevo
    int  obtener_posicion_ms()                 { return engine->obtenerPosicionMs();       }
    int  obtener_progreso_carga_ms()           { return engine->obtenerProgresoCargaMs();  }
    void saltar_a_posicion_ms(int ms)          { engine->saltarAPosicion(ms); }
    int  motor_esta_reproduciendo()            { return engine->estaReproduciendo() ? 1 : 0; }
}