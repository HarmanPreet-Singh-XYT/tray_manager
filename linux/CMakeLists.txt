cmake_minimum_required(VERSION 3.10)
set(PROJECT_NAME "tray_manager")
project(${PROJECT_NAME} LANGUAGES CXX)

# The mouse monitor of tray_manager: see lib/src/popup/mouse_monitor.dart.
set(PLUGIN_NAME "tray_manager_plugin")

find_package(PkgConfig REQUIRED)
# Prefixed so these cannot clash with another project's X11 variables.
pkg_check_modules(TRAY_MANAGER_X11 REQUIRED IMPORTED_TARGET x11)
pkg_check_modules(TRAY_MANAGER_XI REQUIRED IMPORTED_TARGET xi)

add_library(${PLUGIN_NAME} SHARED
  "tray_manager_plugin.cc"
)

apply_standard_settings(${PLUGIN_NAME})

set_target_properties(${PLUGIN_NAME} PROPERTIES
  CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL)

target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter)
target_link_libraries(${PLUGIN_NAME} PRIVATE PkgConfig::GTK)
target_link_libraries(${PLUGIN_NAME} PRIVATE PkgConfig::TRAY_MANAGER_X11 PkgConfig::TRAY_MANAGER_XI)

set(tray_manager_bundled_libraries
  ""
  PARENT_SCOPE
)
