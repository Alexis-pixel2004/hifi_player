cmake_minimum_required(VERSION 3.22.1)
project("hifi_engine")

# 1. Le indicamos a CMake donde esta Oboe local
set(OBOE_DIR ${CMAKE_CURRENT_SOURCE_DIR}/external/oboe-main)

# 2. Compilamos Oboe de forma local junto con el proyecto
add_subdirectory(${OBOE_DIR} ./oboe_build)

# 3. Creamos la libreria nativa a partir de DOS archivos fuente:
#    - native_bridge.cpp : puentes extern "C" hacia Dart (delgado)
#    - hifi_engine.cpp   : la implementación real del motor de audio
add_library(hifi_engine SHARED
    native_bridge.cpp
    hifi_engine.cpp
)

# 4. Vinculamos las librerias del sistema de Android y de Oboe local
find_library(log-lib log)
target_link_libraries(hifi_engine
    oboe
    ${log-lib}
)

# 5. Apuntamos a las cabeceras locales de Oboe, utils (dr_flac) y
#    a la carpeta actual (para que hifi_engine.h se encuentre)
target_include_directories(hifi_engine PRIVATE
    ${OBOE_DIR}/include
    ${CMAKE_CURRENT_SOURCE_DIR}/utils
    ${CMAKE_CURRENT_SOURCE_DIR}
)