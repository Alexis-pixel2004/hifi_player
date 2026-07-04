// ============================================================
// hifi_engine.h — Declaración de la clase HiFiAudioEngine
// Ubicación: android/app/src/main/cpp/hifi_engine.h
//
// PROPÓSITO DE ESTE ARCHIVO:
//  Separa la INTERFAZ del motor de su implementación. Cualquier otro
//  archivo .cpp (como native_bridge.cpp) que necesite usar el motor
//  solo necesita #include "hifi_engine.h" — no necesita saber nada
//  de Oboe, dr_flac, ni de los detalles internos de decodificación.
//
//  Esto es lo que en C++ se llama "separación interfaz/implementación",
//  el equivalente a por qué en Dart separamos un Repository de su
//  implementación concreta: quien consume la clase no debería
//  depender de sus detalles internos.
// ============================================================
#pragma once

#include <oboe/Oboe.h>
#include <vector>
#include <atomic>
#include <thread>
#include <mutex>
#include <string>

class HiFiAudioEngine : public oboe::AudioStreamDataCallback {
public:
    // ── Stream de Oboe ────────────────────────────────────────
    oboe::AudioStream* mStream = nullptr;
    std::mutex         mStreamMutex;

    // ── Buffer de audio en RAM (streaming progresivo) ──────────
    std::vector<float> mAudioBufferRAM;

    // ── Contadores atómicos compartidos entre hilos ─────────────
    std::atomic<uint64_t> mMuestraActual{0};
    std::atomic<uint64_t> mTotalMuestrasRAM{0};
    std::atomic<uint64_t> mMuestrasCargadasRAM{0};
    std::atomic<bool>     mStreamAbierto{false};

    // ── Metadata del archivo actual ─────────────────────────────
    int mCanalesArchivo    = 2;
    int mSampleRateArchivo = 44100;

    // ── Hilo productor de decodificación ────────────────────────
    std::thread       mHiloCarga;
    std::atomic<bool> mCargando{false};
    std::atomic<bool> mCancelarCarga{false};

    // ── Estado de pausa ──────────────────────────────────────────
    std::atomic<bool> mPausado{false};

    // ── API pública del motor ───────────────────────────────────
    int  cargarYReproducirFlac(const char* rutaArchivo);
    void pausar();
    void reanudar();
    void interrumpirMotor();
    void saltarAPosicion(int ms);

    int  obtenerPosicionMs();
    int  obtenerProgresoCargaMs();
    bool estaReproduciendo();
    bool yaEstaSonando();

    int  sampleRateStreamReal();
    oboe::AudioFormat formatoStreamReal();
    int  deviceIdStream();
    bool esModoExclusivo();

    // Callback de tiempo real de Oboe (obligatorio por la interfaz)
    oboe::DataCallbackResult onAudioReady(
        oboe::AudioStream* stream,
        void* audioData,
        int32_t numFrames) override;

private:
    void _hiloProductor(const std::string& ruta);
    void _abrirStream(int sr, int ch);
    void _cerrarStream();
    void _detenerHiloCarga();
};

// ── Acceso al singleton global del motor ────────────────────────
// Declarado aquí, definido en hifi_engine.cpp. native_bridge.cpp
// lo usa a través de esta función, en vez de tener su propia
// variable global — así solo hay UNA fuente de verdad del puntero.
HiFiAudioEngine* getHiFiEngine();