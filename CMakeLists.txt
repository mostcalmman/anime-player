cmake_minimum_required(VERSION 3.25)
project(AnimePlayer VERSION 0.2.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
option(ANIMEPLAYER_TESTS "Build automated tests" ON)
set(MPV_ROOT "" CACHE PATH "libmpv SDK containing include/mpv and its runtime library")

find_package(Qt6 6.8 REQUIRED COMPONENTS Core Gui Network Sql Qml Quick Widgets OpenGL)
find_package(LibtorrentRasterbar CONFIG REQUIRED)
find_path(MPV_INCLUDE_DIR mpv/client.h HINTS "${MPV_ROOT}/include" REQUIRED)
qt_standard_project_setup(REQUIRES 6.8)

add_library(AnimePlayerCore STATIC
    src/catalog.cpp src/catalog.h
    src/discovery.cpp src/discovery.h
    src/featured.cpp src/featured.h
    src/library.cpp src/library.h
)
target_link_libraries(AnimePlayerCore PUBLIC Qt6::Core Qt6::Network Qt6::Sql)
target_include_directories(AnimePlayerCore PUBLIC src)

qt_add_executable(AnimePlayer WIN32 MACOSX_BUNDLE
    src/main.cpp
    src/covercache.cpp src/covercache.h
    src/controller.cpp src/controller.h
    src/downloader.cpp src/downloader.h
    src/player.cpp src/player.h
)
qt_add_qml_module(AnimePlayer
    URI Anime.Player
    VERSION 1.0
    QML_FILES ui/Main.qml
)
target_include_directories(AnimePlayer PRIVATE "${MPV_INCLUDE_DIR}" src)
target_compile_definitions(AnimePlayer PRIVATE ANIMEPLAYER_VERSION="${PROJECT_VERSION}")
target_link_libraries(AnimePlayer PRIVATE AnimePlayerCore LibtorrentRasterbar::torrent-rasterbar
    Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Widgets Qt6::OpenGL)
if(MSVC)
    target_compile_options(AnimePlayer PRIVATE /utf-8 /W4)
    target_compile_options(AnimePlayerCore PRIVATE /utf-8 /W4)
endif()
if(WIN32)
    find_file(MPV_RUNTIME NAMES libmpv-2.dll mpv-2.dll
        HINTS "${MPV_ROOT}" "${MPV_ROOT}/bin" REQUIRED)
    add_custom_command(TARGET AnimePlayer POST_BUILD
        COMMAND ${CMAKE_COMMAND} -E copy_if_different "${MPV_RUNTIME}" "$<TARGET_FILE_DIR:AnimePlayer>")
    install(FILES "${MPV_RUNTIME}" DESTINATION .)
endif()

install(TARGETS AnimePlayer BUNDLE DESTINATION . RUNTIME DESTINATION .)
install(FILES README.md DESTINATION .)

if(ANIMEPLAYER_TESTS)
    enable_testing()
    qt_add_executable(AnimePlayerTests tests/core.cpp)
    target_link_libraries(AnimePlayerTests PRIVATE AnimePlayerCore)
    if(MSVC)
        target_compile_options(AnimePlayerTests PRIVATE /utf-8)
    endif()
    add_test(NAME core COMMAND AnimePlayerTests)
    qt_add_executable(AnimePlayerDiscoveryTests tests/discovery.cpp)
    target_link_libraries(AnimePlayerDiscoveryTests PRIVATE AnimePlayerCore)
    if(MSVC)
        target_compile_options(AnimePlayerDiscoveryTests PRIVATE /utf-8)
    endif()
    add_test(NAME discovery COMMAND AnimePlayerDiscoveryTests)
    qt_add_executable(AnimePlayerCoverTests tests/covers.cpp src/covercache.cpp src/covercache.h)
    target_include_directories(AnimePlayerCoverTests PRIVATE src)
    target_link_libraries(AnimePlayerCoverTests PRIVATE Qt6::Core Qt6::Gui Qt6::Network Qt6::Quick)
    if(MSVC)
        target_compile_options(AnimePlayerCoverTests PRIVATE /utf-8)
    endif()
    add_test(NAME covers COMMAND AnimePlayerCoverTests)
    set_tests_properties(covers PROPERTIES TIMEOUT 15)
    qt_add_executable(AnimePlayerDownloadTests tests/download.cpp src/downloader.cpp src/downloader.h)
    target_link_libraries(AnimePlayerDownloadTests PRIVATE AnimePlayerCore LibtorrentRasterbar::torrent-rasterbar)
    if(MSVC)
        target_compile_options(AnimePlayerDownloadTests PRIVATE /utf-8)
    endif()
    add_test(NAME embedded_download COMMAND AnimePlayerDownloadTests)
    add_test(NAME embedded_peer_download COMMAND AnimePlayerDownloadTests --peers)
    set_tests_properties(embedded_download embedded_peer_download PROPERTIES TIMEOUT 45)
endif()
