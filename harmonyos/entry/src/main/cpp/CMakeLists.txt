cmake_minimum_required(VERSION 3.16)
project(kotolia_napi LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Kotolia native core include path
set(KOTOLIA_NATIVE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../native")

# Include directories
include_directories(
    ${KOTOLIA_NATIVE_DIR}/include
)

# NAPI library
add_library(kotolia SHARED
    napi_init.cpp
)

# Link with NAPI and native core
target_link_libraries(kotolia PUBLIC
    libace_napi.z.so
)

# Link with native core libraries packaged under entry/libs/<abi>
set(KOTOLIA_LIBS_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../libs/${OHOS_ARCH}")
set(KOTOLIA_CORE_LIB "${KOTOLIA_LIBS_DIR}/libkotolia_core.so")
if(EXISTS "${KOTOLIA_CORE_LIB}")
    target_link_libraries(kotolia PRIVATE
        ${KOTOLIA_CORE_LIB}
        "${KOTOLIA_LIBS_DIR}/libsherpa-onnx-c-api.so"
        "${KOTOLIA_LIBS_DIR}/libonnxruntime.so"
    )
else()
    target_sources(kotolia PRIVATE core_fallback.cpp)
endif()

# Optional Go-built remote media library adapter (NAS / media servers).
set(KOTOLIA_REMOTE_LIB "${KOTOLIA_LIBS_DIR}/libkotolia_remote.so")
if(EXISTS "${KOTOLIA_REMOTE_LIB}")
    target_link_libraries(kotolia PRIVATE ${KOTOLIA_REMOTE_LIB})
    target_compile_definitions(kotolia PRIVATE KOTOLIA_HAS_REMOTE=1)
endif()

# Add compile definitions
target_compile_definitions(kotolia PRIVATE
    _FILE_OFFSET_BITS=64
)