# 只编译 fcitx5 5.0.14 的托盘模块（notificationitem），链接系统里装好的 fcitx5 库。
# 由 fcitx5/build.sh 调用：-DFCITX5_SOURCE_DIR=<打过补丁的源码> -DCONFIG_INCLUDE_DIR=<config.h 所在目录>
cmake_minimum_required(VERSION 3.6)
project(fcitx5-notificationitem VERSION 5.0.14 LANGUAGES CXX)

find_package(Fcitx5Core 5.0.14 REQUIRED)
find_package(Fcitx5Module REQUIRED COMPONENTS DBus)
include("${FCITX_INSTALL_CMAKECONFIG_DIR}/Fcitx5Utils/Fcitx5CompilerSettings.cmake")

set(NI "${FCITX5_SOURCE_DIR}/src/modules/notificationitem")
add_library(notificationitem MODULE "${NI}/notificationitem.cpp" "${NI}/dbusmenu.cpp")
# 开发包里缺的头文件（模块自己的、classicui_public.h、私有头文件、dbus/variant.h）从源码树取。
# 源码树 src/lib 的公开头文件和系统装的 5.0.14 完全相同（build.sh 会检查）；
# 生成的 *_export.h 源码树里没有，仍用系统装的。config.h 由 build.sh 生成。
set(LIB "${FCITX5_SOURCE_DIR}/src/lib")
target_include_directories(notificationitem PRIVATE
    "${NI}" "${FCITX5_SOURCE_DIR}/src/ui/classic"
    "${LIB}" "${LIB}/fcitx" "${LIB}/fcitx-utils" "${LIB}/fcitx-config"
    "${CONFIG_INCLUDE_DIR}")
target_compile_definitions(notificationitem PRIVATE FCITX_GETTEXT_DOMAIN="fcitx5")
target_link_libraries(notificationitem Fcitx5::Core Fcitx5::Module::DBus)
