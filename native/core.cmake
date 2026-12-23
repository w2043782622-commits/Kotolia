set(deps "${CMAKE_CURRENT_SOURCE_DIR}/build/deps")
set(root "${CMAKE_CURRENT_BINARY_DIR}/..")
set(bz "${deps}/bz2")
set(llama "${deps}/llama.cpp-b13171")
set(sql "${deps}/sql/deps/sqlite3")
set_property(SOURCE "${sql}/sqlite3.c" APPEND PROPERTY COMPILE_DEFINITIONS SQLITE_ENABLE_DBSTAT_VTAB)
set(vec "${deps}/vec-0.1.9")
set_source_files_properties("${vec}/sqlite-vec.c" src/database/database.cpp PROPERTIES
    COMPILE_DEFINITIONS "SQLITE_CORE;SQLITE_VEC_STATIC;SQLITE_VEC_OMIT_FS")
set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS resources/v1.sql resources/translation.json resources/MODELS_MANIFEST.json)
file(READ resources/v1.sql schema)
file(READ resources/translation.json prompts)
file(READ resources/MODELS_MANIFEST.json manifest)
configure_file(resources/data.hpp.in data.hpp @ONLY)
if(CMAKE_SYSTEM_NAME STREQUAL "OHOS")
    add_library(kotolia_core SHARED
    src/hash.cpp
    src/bridge/dispatch.cpp
    src/bridge/work.cpp
    src/diagnostics/log.cpp
    src/database/database.cpp
    src/database/migrations.cpp
    src/database/timeline.cpp
    src/database/voiceprints.cpp
    src/inference/recognition.cpp
    src/inference/separation.cpp
    src/inference/speaker_matches.cpp
    src/inference/speaker_windows.cpp
    src/inference/translation.cpp
    src/inference/translation_tokens.cpp
    src/media/input.cpp
    src/media/library.cpp
    src/media/links.cpp
    src/media/organization.cpp
    src/media/series.cpp
    src/models/catalog.cpp
    src/models/install.cpp
    src/models/management.cpp
    src/models/retirement.cpp
    src/network/hls.cpp
    src/network/playlist_plan.cpp
    src/network/preview.cpp
    src/network/stream.cpp
    src/subtitles/cloud.cpp
    src/subtitles/cloud_message.cpp
    src/subtitles/commands.cpp
    src/subtitles/embedded.cpp
    src/subtitles/text_tracks.cpp
    src/subtitles/edits.cpp
    src/subtitles/offline.cpp
    src/subtitles/translate.cpp
    src/subtitles/versions.cpp
    src/subtitles/playback.cpp
    src/subtitles/playback_store.cpp
    src/subtitles/regenerate.cpp
    ${sql}/sqlite3.c ${vec}/sqlite-vec.c ${deps}/sha256.c ${bz}/blocksort.c ${bz}/huffman.c ${bz}/crctable.c
    ${bz}/randtable.c ${bz}/compress.c ${bz}/decompress.c ${bz}/bzlib.c)
else()
add_library(kotolia_core STATIC
    src/hash.cpp
    src/bridge/dispatch.cpp
    src/bridge/work.cpp
    src/diagnostics/log.cpp
    src/database/database.cpp
    src/database/migrations.cpp
    src/database/timeline.cpp
    src/database/voiceprints.cpp
    src/inference/recognition.cpp
    src/inference/separation.cpp
    src/inference/speaker_matches.cpp
    src/inference/speaker_windows.cpp
    src/inference/translation.cpp
    src/inference/translation_tokens.cpp
    src/media/input.cpp
    src/media/library.cpp
    src/media/links.cpp
    src/media/organization.cpp
    src/media/series.cpp
    src/models/catalog.cpp
    src/models/install.cpp
    src/models/management.cpp
    src/models/retirement.cpp
    src/network/hls.cpp
    src/network/playlist_plan.cpp
    src/network/preview.cpp
    src/network/stream.cpp
    src/subtitles/cloud.cpp
    src/subtitles/cloud_message.cpp
    src/subtitles/commands.cpp
    src/subtitles/embedded.cpp
    src/subtitles/text_tracks.cpp
    src/subtitles/edits.cpp
    src/subtitles/offline.cpp
    src/subtitles/translate.cpp
    src/subtitles/versions.cpp
    src/subtitles/playback.cpp
    src/subtitles/playback_store.cpp
    src/subtitles/regenerate.cpp
    ${sql}/sqlite3.c ${vec}/sqlite-vec.c ${deps}/sha256.c ${bz}/blocksort.c ${bz}/huffman.c ${bz}/crctable.c
    ${bz}/randtable.c ${bz}/compress.c ${bz}/decompress.c ${bz}/bzlib.c)
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "OHOS")
    set_target_properties(kotolia_core PROPERTIES POSITION_INDEPENDENT_CODE ON
        C_VISIBILITY_PRESET default CXX_VISIBILITY_PRESET default)
else()
    set_target_properties(kotolia_core PROPERTIES POSITION_INDEPENDENT_CODE ON
        C_VISIBILITY_PRESET hidden CXX_VISIBILITY_PRESET hidden)
endif()
target_include_directories(kotolia_core PRIVATE src "${CMAKE_CURRENT_BINARY_DIR}" "${deps}" "${bz}" "${sql}"
    "${llama}/include" "${llama}/ggml/include" "${vec}")
# The OHOS sherpa build ships its own C API header. Compile against that exact
# version so struct layouts match the shared library at runtime.
if(CMAKE_SYSTEM_NAME STREQUAL "OHOS")
    target_include_directories(kotolia_core BEFORE PRIVATE "${KOTOLIA_SHERPA_ROOT}/include/sherpa-onnx/c-api")
endif()
set(ort "${deps}/onnxruntime-1.22.0")
target_include_directories(kotolia_core SYSTEM PRIVATE "${ort}/build/native/include")
target_compile_definitions(kotolia_core PRIVATE SQLITE_OMIT_LOAD_EXTENSION SQLITE_THREADSAFE=1 _FILE_OFFSET_BITS=64)
target_compile_options(kotolia_core PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:-Wall;-Wextra>")
target_link_libraries(kotolia_core PRIVATE avformat avcodec avutil z)
target_link_libraries(kotolia_core PUBLIC kotolia_audio kotolia_subtitles)
if(ANDROID_ABI STREQUAL "arm64-v8a")
    target_compile_definitions(kotolia_core PRIVATE KT_LLAMA KT_ANDROID_ACCEL)
    set(jni "${deps}/../jniLibs/${ANDROID_ABI}")
    target_link_libraries(kotolia_core PUBLIC "${jni}/libllama.so" "${jni}/libggml.so"
        "${jni}/libggml-base.so" dl)
elseif(ANDROID AND NOT ANDROID_ABI STREQUAL "armeabi-v7a")
    target_compile_definitions(kotolia_core PRIVATE KT_LLAMA)
    target_link_libraries(kotolia_core PUBLIC "${root}/llama-b13171/src/libllama.a"
        "${root}/llama-b13171/ggml/src/libggml.a" "${root}/llama-b13171/ggml/src/libggml-cpu.a"
        "${root}/llama-b13171/ggml/src/libggml-base.a")
endif()
if(CMAKE_SYSTEM_NAME STREQUAL "OHOS")
    target_link_options(kotolia_core PRIVATE "-Wl,--undefined=kt_audio_waveform")
    target_compile_definitions(kotolia_core PRIVATE KT_LLAMA)
    target_link_libraries(kotolia_core PUBLIC "${KOTOLIA_LLAMA_ROOT}/src/libllama.a"
        "${KOTOLIA_LLAMA_ROOT}/ggml/src/libggml.a" "${KOTOLIA_LLAMA_ROOT}/ggml/src/libggml-cpu.a"
        "${KOTOLIA_LLAMA_ROOT}/ggml/src/libggml-base.a")
endif()
if(ANDROID)
    target_link_libraries(kotolia_core PUBLIC "${deps}/../jniLibs/${ANDROID_ABI}/libsherpa-onnx-c-api.so"
        "${deps}/../jniLibs/${ANDROID_ABI}/libonnxruntime.so" log)
    target_link_libraries(kotolia_audio_jni PRIVATE kotolia_core)
elseif(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    set(slice ios-arm64)
    if(CMAKE_OSX_SYSROOT MATCHES "[Ss]imulator")
        set(slice ios-arm64_x86_64-simulator)
    else()
        target_compile_definitions(kotolia_core PRIVATE KT_METAL)
        target_link_libraries(kotolia_core PUBLIC "${root}/llama-b13171/ggml/src/ggml-metal/libggml-metal.a"
            "-framework Metal" "-framework MetalKit")
    endif()
    target_link_libraries(kotolia_core PUBLIC "${deps}/ios/${slice}/SherpaOnnxC.framework" "-framework Foundation"
        "${deps}/onnxruntime.xcframework/${slice}/onnxruntime.framework" "-framework CoreML")
elseif(CMAKE_SYSTEM_NAME STREQUAL "Linux")
    if(CMAKE_SYSTEM_PROCESSOR STREQUAL "x86_64")
        set(sherpa_arch x64)
    elseif(CMAKE_SYSTEM_PROCESSOR MATCHES "^(aarch64|arm64)$")
        set(sherpa_arch aarch64)
    else()
        message(FATAL_ERROR "Unsupported Linux host architecture: ${CMAKE_SYSTEM_PROCESSOR}")
    endif()
    set(runtime "${deps}/linux/${sherpa_arch}")
    target_link_libraries(kotolia_core PUBLIC "${runtime}/libsherpa-onnx-c-api.so"
        "${runtime}/libonnxruntime.so" ${CMAKE_DL_LIBS})
elseif(CMAKE_SYSTEM_NAME STREQUAL "OHOS")
    target_link_libraries(kotolia_core PUBLIC "${KOTOLIA_SHERPA_ROOT}/lib/libsherpa-onnx-c-api.so"
        "${KOTOLIA_SHERPA_ROOT}/lib/libonnxruntime.so" ${CMAKE_DL_LIBS})
else()
    set(ort_arch arm64)
    if(CMAKE_SYSTEM_PROCESSOR STREQUAL "x86_64")
        set(ort_arch x64)
    endif()
    target_link_libraries(kotolia_core PUBLIC "${deps}/macos/libsherpa-onnx-c-api.dylib"
        "${ort}/${ort_arch}/libonnxruntime.1.22.0.dylib")
endif()
if(TARGET kotolia_audio_tests)
    add_executable(database_migrations tests/database_migrations.cpp)
    target_include_directories(database_migrations PRIVATE src "${deps}" "${CMAKE_CURRENT_BINARY_DIR}")
    target_compile_features(database_migrations PRIVATE cxx_std_17)
    target_link_libraries(database_migrations PRIVATE kotolia_core Threads::Threads)
    if(NOT CMAKE_CROSSCOMPILING)
        add_test(NAME database_migrations COMMAND database_migrations)
    endif()
    target_link_libraries(kotolia_audio_tests PRIVATE kotolia_core)
endif()
if(NOT CMAKE_CROSSCOMPILING)
    add_executable(voiceprint_benchmark EXCLUDE_FROM_ALL tests/voiceprint_benchmark.cpp)
    target_include_directories(voiceprint_benchmark PRIVATE src "${deps}")
    target_compile_features(voiceprint_benchmark PRIVATE cxx_std_17)
    target_link_libraries(voiceprint_benchmark PRIVATE kotolia_core)
    add_executable(kotolia_cli tests/cli.cpp)
    target_include_directories(kotolia_cli PRIVATE src "${deps}")
    target_link_libraries(kotolia_cli PRIVATE kotolia_core)
    if(BUILD_TESTING)
        add_executable(translation_session_tests tests/translation_session.cpp)
        target_include_directories(translation_session_tests PRIVATE src src/inference "${deps}")
        target_compile_features(translation_session_tests PRIVATE cxx_std_17)
        target_link_libraries(translation_session_tests PRIVATE kotolia_core)
        add_test(NAME translation_session COMMAND translation_session_tests)
        add_executable(voiceprint_tests tests/voiceprints.cpp)
        target_include_directories(voiceprint_tests PRIVATE src "${deps}")
        target_compile_features(voiceprint_tests PRIVATE cxx_std_17)
        target_link_libraries(voiceprint_tests PRIVATE kotolia_core)
        add_test(NAME voiceprints COMMAND voiceprint_tests)
        add_executable(hls_stream_tests tests/hls_stream.cpp)
        target_include_directories(hls_stream_tests PRIVATE src "${deps}")
        target_compile_features(hls_stream_tests PRIVATE cxx_std_17)
        target_link_libraries(hls_stream_tests PRIVATE kotolia_core)
        add_test(NAME hls_stream COMMAND hls_stream_tests)
        add_executable(speaker_tests tests/speaker_tests.cpp)
        target_include_directories(speaker_tests PRIVATE src "${deps}")
        target_compile_features(speaker_tests PRIVATE cxx_std_17)
        target_link_libraries(speaker_tests PRIVATE kotolia_core)
        add_test(NAME speakers COMMAND speaker_tests)
    endif()
endif()

if(BUILD_TESTING AND (ANDROID OR NOT CMAKE_CROSSCOMPILING))
    add_executable(two_voice_probe EXCLUDE_FROM_ALL tests/two_voice_probe.cpp)
    target_include_directories(two_voice_probe PRIVATE src "${deps}" "${ort}/build/native/include")
    target_compile_features(two_voice_probe PRIVATE cxx_std_17)
    target_link_libraries(two_voice_probe PRIVATE kotolia_core swresample avutil)
    add_executable(playback_probe EXCLUDE_FROM_ALL tests/playback_probe.cpp)
    target_include_directories(playback_probe PRIVATE src "${deps}")
    target_compile_features(playback_probe PRIVATE cxx_std_17)
    target_link_libraries(playback_probe PRIVATE kotolia_core Threads::Threads)
    if(ANDROID)
        target_link_options(two_voice_probe PRIVATE "-Wl,-z,max-page-size=16384")
        target_link_options(playback_probe PRIVATE "-Wl,-z,max-page-size=16384")
    endif()
endif()
