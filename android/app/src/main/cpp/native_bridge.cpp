// ============================================================
// native_bridge.cpp — SOLO puentes extern "C" hacia Dart FFI
// Ubicación: android/app/src/main/cpp/native_bridge.cpp
//
// Este archivo ya NO contiene la clase HiFiAudioEngine ni la
// lógica de decodificación/streaming — todo eso vive ahora en
// hifi_engine.h/.cpp. Este archivo es intencionalmente delgado:
// su único trabajo es traducir entre el mundo C (que Dart FFI
// entiende) y el mundo C++ del motor (getHiFiEngine()->método()).
//
// Si en el futuro agregas una función nueva al motor (por ejemplo
// un ecualizador), el patrón es:
//   1. Declarar el método en hifi_engine.h
//   2. Implementarlo en hifi_engine.cpp
//   3. Exponer UNA línea aquí, en el bloque extern "C"
// ============================================================
#include "hifi_engine.h"
#include <cstdio>

// Buffers estáticos para strings devueltos a Dart (sin leak de memoria)
static char gDeviceNameBuf[256] = "DAC interno";
static char gFormatoBuf[32]     = "Float32";

extern "C" {

    int encender_motor_hifi(const char* rutaArchivo) {
        return getHiFiEngine()->cargarYReproducirFlac(rutaArchivo);
    }

    void apagar_motor_hifi() {
        getHiFiEngine()->interrumpirMotor();
    }

    void pausar_motor_hifi() {
        getHiFiEngine()->pausar();
    }

    void reanudar_motor_hifi() {
        getHiFiEngine()->reanudar();
    }

    int obtener_posicion_ms() {
        return getHiFiEngine()->obtenerPosicionMs();
    }

    void saltar_a_posicion_ms(int milisegundos) {
        getHiFiEngine()->saltarAPosicion(milisegundos);
    }

    int obtener_progreso_carga_ms() {
        return getHiFiEngine()->obtenerProgresoCargaMs();
    }

    int motor_esta_reproduciendo() {
        return getHiFiEngine()->estaReproduciendo() ? 1 : 0;
    }

    int motor_ya_esta_sonando() {
        return getHiFiEngine()->yaEstaSonando() ? 1 : 0;
    }

    int obtener_sample_rate_stream() {
        return getHiFiEngine()->sampleRateStreamReal();
    }

    const char* obtener_formato_stream() {
        switch (getHiFiEngine()->formatoStreamReal()) {
            case oboe::AudioFormat::Float:
                snprintf(gFormatoBuf, sizeof(gFormatoBuf), "Float32"); break;
            case oboe::AudioFormat::I16:
                snprintf(gFormatoBuf, sizeof(gFormatoBuf), "PCM 16bit"); break;
            case oboe::AudioFormat::I24:
                snprintf(gFormatoBuf, sizeof(gFormatoBuf), "PCM 24bit"); break;
            case oboe::AudioFormat::I32:
                snprintf(gFormatoBuf, sizeof(gFormatoBuf), "PCM 32bit"); break;
            default:
                snprintf(gFormatoBuf, sizeof(gFormatoBuf), "Desconocido"); break;
        }
        return gFormatoBuf;
    }

    const char* obtener_dispositivo_salida() {
        int devId = getHiFiEngine()->deviceIdStream();
        bool exclusivo = getHiFiEngine()->esModoExclusivo();
        const char* modo = exclusivo ? "Exclusivo" : "Compartido";
        if (devId > 0) {
            snprintf(gDeviceNameBuf, sizeof(gDeviceNameBuf), "Dispositivo #%d (%s)", devId, modo);
        } else {
            snprintf(gDeviceNameBuf, sizeof(gDeviceNameBuf), "Salida por defecto (%s)", modo);
        }
        return gDeviceNameBuf;
    }

} // extern "C"