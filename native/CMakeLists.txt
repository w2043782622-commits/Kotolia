cmake_minimum_required(VERSION 3.22)
project(KotoliaNative LANGUAGES C CXX)

set(KOTOLIA_FFMPEG_ROOT "" CACHE PATH "Install prefix from scripts/build.sh")
foreach(name IN ITEMS avformat avcodec swresample avutil)
    if(NOT EXISTS "${KOTOLIA_FFMPEG_ROOT}/lib/lib${name}.a")
        message(FATAL_ERROR "Build the pinned FFmpeg with scripts/build.sh first")
    endif()
    add_library(${name} STATIC IMPORTED)
    set_target_properties(${name} PROPERTIES
        IMPORTED_LOCATION "${KOTOLIA_FFMPEG_ROOT}/lib/lib${name}.a"
        INTERFACE_INCLUDE_DIRECTORIES "${KOTOLIA_FFMPEG_ROOT}/include")
endforeach()

find_package(Threads REQUIRED)
add_library(kotolia_audio STATIC src/audio/session.cpp src/audio/decode.cpp src/audio/waveform.cpp)
target_include_directories(kotolia_audio PUBLIC include)
target_compile_features(kotolia_audio PRIVATE cxx_std_17)
target_compile_options(kotolia_audio PRIVATE -Wall -Wextra -Wpedantic)
target_link_libraries(kotolia_audio PRIVATE avformat avcodec swresample avutil Threads::Threads m z)
set_target_properties(kotolia_audio PROPERTIES POSITION_INDEPENDENT_CODE ON
    CXX_VISIBILITY_PRESET hidden VISIBILITY_INLINES_HIDDEN ON)

if(ANDROID)
    target_compile_definitions(kotolia_audio PRIVATE _FILE_OFFSET_BITS=64)
    add_library(kotolia_audio_jni SHARED android/jni.cpp android/schedule.cpp)
    target_compile_features(kotolia_audio_jni PRIVATE cxx_std_17)
    target_compile_options(kotolia_audio_jni PRIVATE -Wall -Wextra -Wpedantic)
    add_library(kotolia_remote SHARED IMPORTED)
    set_target_properties(kotolia_remote PROPERTIES IMPORTED_LOCATION "${KOTOLIA_FFMPEG_ROOT}/../libkotolia_remote.so")
    target_link_libraries(kotolia_audio_jni PRIVATE kotolia_audio kotolia_remote)
    target_link_options(kotolia_audio_jni PRIVATE
        "-Wl,-z,max-page-size=16384" "-Wl,-z,common-page-size=16384"
        "-Wl,--version-script=${CMAKE_CURRENT_SOURCE_DIR}/android/exports.map")
    set_target_properties(kotolia_audio_jni PROPERTIES
        LINK_DEPENDS "${CMAKE_CURRENT_SOURCE_DIR}/android/exports.map")
endif()

include(CTest)
add_library(kotolia_subtitles STATIC src/subtitles/subtitles.cpp src/subtitles/schedule.cpp)
target_compile_features(kotolia_subtitles PUBLIC cxx_std_17)
target_include_directories(kotolia_subtitles PUBLIC include)
target_compile_options(kotolia_subtitles PRIVATE -Wall -Wextra -Wpedantic)
set_target_properties(kotolia_subtitles PROPERTIES POSITION_INDEPENDENT_CODE ON)
if(BUILD_TESTING AND NOT CMAKE_OSX_SYSROOT MATCHES "i[Pp]hone[Oo][Ss]")
    add_executable(kotolia_audio_tests tests/audio_tests.cpp tests/subtitle_tests.cpp tests/schedule_tests.cpp)
    target_include_directories(kotolia_audio_tests PRIVATE build/deps)
    target_compile_features(kotolia_audio_tests PRIVATE cxx_std_17)
    target_compile_options(kotolia_audio_tests PRIVATE -Wall -Wextra -Wpedantic)
    target_link_libraries(kotolia_audio_tests PRIVATE Threads::Threads)
    if(ANDROID)
        target_link_options(kotolia_audio_tests PRIVATE "-Wl,-z,max-page-size=16384"
            "-Wl,-z,common-page-size=16384")
    endif()
    if(NOT CMAKE_CROSSCOMPILING)
        add_test(NAME native_core COMMAND kotolia_audio_tests "${CMAKE_CURRENT_SOURCE_DIR}/build/fixtures")
    endif()
endif()
include(core.cmake)
