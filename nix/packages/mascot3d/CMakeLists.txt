cmake_minimum_required(VERSION 3.21)
project(mascot3d LANGUAGES CXX)

find_package(Qt6 6.5 REQUIRED COMPONENTS Quick)
qt_standard_project_setup(REQUIRES 6.5)
include(GNUInstallDirs)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

qt_add_qml_module(mascot3d
    URI Mascot3D
    VERSION 1.0
    PLUGIN_TARGET mascot3d
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Mascot3D
    SOURCES
        src/GltfMascot.cpp
        src/GltfMascot.h
        src/GltfModel.cpp
        src/GltfModel.h
        src/MascotNode.cpp
        src/MascotNode.h
        src/Settings.cpp
        src/Settings.h
        src/VulkanNode.cpp
        src/cgltf.cpp
)

qt_add_resources(mascot3d "mascot3d_shaders"
    PREFIX "/mascot3d"
    FILES
        shaders/billboard.vert
        shaders/effect.glsl
        shaders/material.frag
        shaders/material.glsl
        shaders/skin.vert
        shaders/vulkan.glsl
)

target_include_directories(mascot3d PRIVATE src)
find_package(PkgConfig REQUIRED)
pkg_check_modules(SHADERC REQUIRED IMPORTED_TARGET shaderc)

target_link_libraries(mascot3d PRIVATE Qt6::Quick PkgConfig::SHADERC)

install(TARGETS mascot3d LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}/qt-6/qml/Mascot3D)
install(FILES
    ${CMAKE_BINARY_DIR}/qml/Mascot3D/qmldir
    ${CMAKE_BINARY_DIR}/qml/Mascot3D/mascot3d.qmltypes
    DESTINATION ${CMAKE_INSTALL_LIBDIR}/qt-6/qml/Mascot3D)
