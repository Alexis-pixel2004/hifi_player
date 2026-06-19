cmake_minimum_required(VERSION 3.22.1)
project("hifi_engine")

# Creamos la libreria nativa a partir de nuestro archivo C++
#add_library(hifi_engine SHARED native_bridge.cpp)

# Vinculamos las librerias basicas de andrioid para logs
#find_library(log-lib log)
#target_link_libraries(hifi_engine ${log-lib})

# 1. Le indicamos a CMake donde esta Oboe local
set(OBOE_DIR ${CMAKE_CURRENT_SOURCE_DIR}/external/oboe-main)

#2. Compilamos Oboe de forma local junto con el proyecto
add_subdirectory(${OBOE_DIR} ./oboe_buid)

# 3. Creamos la libreria nativa
add_library(hifi_engine SHARED native_bridge.cpp)

# 4. Vinculamos las librerias del sistema de Android y de Oboe local
find_library(log-lib log)
target_link_libraries(hifi_engine
    oboe
    ${log-lib}
)

# 5. Apuntamos a las cabeceras locales de Oboe
target_include_directories(hifi_engine PRIVATE ${OBOE_DIR}/include)
#Incluir carpeta utils
target_include_directories(hifi_engine PRIVATE ${CMAKE_CURRENT_SOURCE_DIR}/utils)