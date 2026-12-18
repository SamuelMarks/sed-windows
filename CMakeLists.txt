#[=======================================================================[.rst:
CMakeLists
----------

Top-level CMake build orchestration for ``sed-windows``: Native Windows (MSVC)
and 32-bit Protected-Mode MS-DOS (OpenWatcom v2) ports of GNU ``sed`` ``4.10``.

Orchestrates locating or fetching upstream GNU ``sed`` ``4.10``, deterministic
build-time header, template, and SHA-256 manifest generation via
``cdd-c-transform`` (``GenerateSedHeaders``), out-of-tree CST C source lowering
and POSIX/DOS/MSVC polyfill linking via unpinned ``auto-win-msvc`` (``master``),
strict ISO C89 test suite compilation and execution, C coverage instrumentation,
and CPack packaging (``ZIP``, ``NSIS``, ``WIX``).

Options and Cache Variables
^^^^^^^^^^^^^^^^^^^^^^^^^^^

``SED_TARGET_DOS``
  Target 32-bit Protected-Mode MS-DOS via OpenWatcom v2 (auto-enabled when
  ``WATCOM`` is set, ``CMAKE_SYSTEM_NAME`` is ``DOS``, or ``CMAKE_C_COMPILER_ID``
  matches ``Watcom``).

``SED_ENABLE_COVERAGE``
  Enable ``gcov``/``lcov`` (GCC/Clang) or ``/Zi`` PDB (MSVC) C code coverage
  instrumentation and register the ``coverage`` verification target.

``SED_STATIC_CRT``
  Link the MSVC C runtime statically (``/MT`` / ``/MTd``) when ``ON`` (default)
  or dynamically (``/MD`` / ``/MDd``) when ``OFF``.

``AUTO_WIN_MSVC_DIR``
  Optional path to a local ``auto-win-msvc`` checkout (defaults to
  ``./auto-win-msvc`` or sibling ``../auto-win-msvc`` when present); when empty,
  fetches the latest unpinned remote ``origin/master`` via ``FetchContent``.

``AUTO_WIN_MSVC_USE_REMOTE``
  Force fetching the latest remote ``auto-win-msvc`` ``origin/master`` even when
  ``AUTO_WIN_MSVC_DIR`` is set.

``SED_SOURCE_DIR``
  Optional path to an unmodified GNU ``sed`` ``4.10`` source directory; when
  omitted, uses ``../sed``/``./sed`` if present or fetches and SHA-256 verifies
  ``sed-4.10.tar.xz``.

Functions
^^^^^^^^^

.. command:: _sed_configure_upstream_target

  Applies ``BEFORE PRIVATE`` include directories, ``HAVE_CONFIG_H``, C11
  standard properties, MSVC CRT linkage properties, and target-specific
  compiler options (MSVC ``/FIconfig.h``, OpenWatcom ``wcl386 -bt=dos -mf -3r``
  + ``-fi=config.h``, or host GCC/Clang ``-include config.h``) to an upstream
  GNU ``sed`` target::

    _sed_configure_upstream_target(<target_name>)

.. command:: _sed_apply_strict_c89_flags

  Applies strict ISO C89/C90 conformance properties, preprocessor definitions,
  and maximum warning-as-error compiler options (``-pedantic-errors -Werror``
  with ``C_STANDARD 90`` on GCC/Clang, ``/W4 /WX /TC`` on MSVC, and
  ``-za -w4 -wx`` on OpenWatcom) to a test library or executable target::

    _sed_apply_strict_c89_flags(<target_name>)
#]=======================================================================]

cmake_minimum_required(VERSION 3.24)

if(CMAKE_SYSTEM_NAME STREQUAL "DOS" AND NOT CMAKE_C_COMPILER)
    set(_SED_WATCOM_HINTS "")
    if(DEFINED ENV{WATCOM} AND NOT "$ENV{WATCOM}" STREQUAL "")
        foreach(_ow_sub armo64 bino64 arml64 binl64 binl binnt64 binnt binw)
            list(APPEND _SED_WATCOM_HINTS "$ENV{WATCOM}/${_ow_sub}")
        endforeach()
    endif()
    find_program(_SED_WCL386 NAMES wcl386 wcl386.exe PATHS ${_SED_WATCOM_HINTS})
    if(_SED_WCL386)
        set(CMAKE_C_COMPILER "${_SED_WCL386}" CACHE FILEPATH "OpenWatcom 32-bit C compiler" FORCE)
        set(CMAKE_SYSTEM_PROCESSOR "I386" CACHE STRING "DOS target processor" FORCE)
    endif()
endif()

project(sed_windows VERSION 4.10.0 LANGUAGES C)

include(CTest)
include(FetchContent)
include(GNUInstallDirs)

option(SED_TARGET_DOS "Target 32-bit Protected-Mode MS-DOS via OpenWatcom" OFF)
option(SED_ENABLE_COVERAGE "Enable C code coverage instrumentation" OFF)
option(SED_STATIC_CRT "Link MSVC runtime statically (/MT)" ON)
option(AUTO_WIN_MSVC_USE_REMOTE "Force fetching latest remote auto-win-msvc origin/master even if AUTO_WIN_MSVC_DIR is set" OFF)

if(WATCOM OR CMAKE_SYSTEM_NAME STREQUAL "DOS" OR CMAKE_C_COMPILER_ID MATCHES "Watcom")
    set(SED_TARGET_DOS ON CACHE BOOL "Target 32-bit Protected-Mode MS-DOS via OpenWatcom" FORCE)
endif()

# -----------------------------------------------------------------------------
# 1. Fetch Latest Unpinned auto-win-msvc master (or Use Local AUTO_WIN_MSVC_DIR)
# -----------------------------------------------------------------------------
foreach(_sed_git_env
    GIT_ALTERNATE_OBJECT_DIRECTORIES
    GIT_CONFIG
    GIT_CONFIG_PARAMETERS
    GIT_CONFIG_COUNT
    GIT_OBJECT_DIRECTORY
    GIT_DIR
    GIT_WORK_TREE
    GIT_IMPLICIT_WORK_TREE
    GIT_INDEX_FILE
    GIT_COMMON_DIR
)
    if(DEFINED ENV{${_sed_git_env}})
        unset(ENV{${_sed_git_env}})
    endif()
endforeach()

get_filename_component(_AWM_IN_TREE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/auto-win-msvc" ABSOLUTE)
get_filename_component(_AWM_SIBLING_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../auto-win-msvc" ABSOLUTE)
if(DEFINED FETCHCONTENT_SOURCE_DIR_AUTO_WIN_MSVC AND NOT "${FETCHCONTENT_SOURCE_DIR_AUTO_WIN_MSVC}" STREQUAL "")
    set(_AWM_DEFAULT_DIR "${FETCHCONTENT_SOURCE_DIR_AUTO_WIN_MSVC}")
elseif(DEFINED ENV{AUTO_WIN_MSVC_DIR} AND NOT "$ENV{AUTO_WIN_MSVC_DIR}" STREQUAL "")
    set(_AWM_DEFAULT_DIR "$ENV{AUTO_WIN_MSVC_DIR}")
elseif(EXISTS "${_AWM_IN_TREE_DIR}/CMakeLists.txt")
    set(_AWM_DEFAULT_DIR "${_AWM_IN_TREE_DIR}")
elseif(EXISTS "${_AWM_SIBLING_DIR}/CMakeLists.txt")
    set(_AWM_DEFAULT_DIR "${_AWM_SIBLING_DIR}")
else()
    set(_AWM_DEFAULT_DIR "")
endif()
set(AUTO_WIN_MSVC_DIR "${_AWM_DEFAULT_DIR}" CACHE PATH
    "Optional path to local auto-win-msvc checkout; when empty, fetches latest origin/master")
set(_AWM_LOCAL_DIR "${AUTO_WIN_MSVC_DIR}")

if(SED_STATIC_CRT)
    set(AUTO_WIN_MSVC_CRT "Static" CACHE STRING "auto-win-msvc CRT linkage" FORCE)
else()
    set(AUTO_WIN_MSVC_CRT "Shared" CACHE STRING "auto-win-msvc CRT linkage" FORCE)
endif()

set(_SED_SAVED_BUILD_TESTING "${BUILD_TESTING}")
set(BUILD_TESTING OFF)
set(AUTO_WIN_MSVC_BUILD_TESTING OFF)
set(BUILD_SHARED_LIBS OFF)

if(NOT AUTO_WIN_MSVC_USE_REMOTE AND NOT "${_AWM_LOCAL_DIR}" STREQUAL "" AND EXISTS "${_AWM_LOCAL_DIR}/CMakeLists.txt")
    get_filename_component(_AWM_LOCAL_DIR "${_AWM_LOCAL_DIR}" ABSOLUTE)
    message(STATUS "[sed-windows] Using local auto-win-msvc: ${_AWM_LOCAL_DIR}")
    FetchContent_Declare(
        auto_win_msvc
        SOURCE_DIR "${_AWM_LOCAL_DIR}"
    )
else()
    if(NOT FETCHCONTENT_UPDATES_DISCONNECTED)
        set(FETCHCONTENT_UPDATES_DISCONNECTED_AUTO_WIN_MSVC OFF CACHE BOOL
            "Always update auto-win-msvc from latest remote origin/master" FORCE)
        file(REMOVE
            "${CMAKE_BINARY_DIR}/CMakeFiles/fc-stamp/auto_win_msvc/update.stamp"
            "${FETCHCONTENT_BASE_DIR}/auto_win_msvc-stamp/update.stamp"
        )
    endif()
    FetchContent_Declare(
        auto_win_msvc
        GIT_REPOSITORY "https://github.com/SamuelMarks/auto-win-msvc.git"
        GIT_TAG "origin/master"
        GIT_REMOTE_UPDATE_STRATEGY CHECKOUT
        GIT_SHALLOW FALSE
    )
endif()
FetchContent_MakeAvailable(auto_win_msvc)

set(BUILD_TESTING "${_SED_SAVED_BUILD_TESTING}")
unset(_SED_SAVED_BUILD_TESTING)
unset(AUTO_WIN_MSVC_BUILD_TESTING)
unset(BUILD_SHARED_LIBS)

include("${auto_win_msvc_SOURCE_DIR}/cmake/AutoWinMsvcTransform.cmake")

# -----------------------------------------------------------------------------
# 2. Locate or Fetch Upstream GNU sed 4.10 (Zero Edits)
# -----------------------------------------------------------------------------
set(SED_SOURCE_DIR "" CACHE PATH "Path to upstream GNU sed 4.10 source tree")

if(SED_SOURCE_DIR AND EXISTS "${SED_SOURCE_DIR}/sed/sed.h")
    get_filename_component(SED_SOURCE_DIR "${SED_SOURCE_DIR}" ABSOLUTE)
elseif(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/../sed/sed/sed.h" AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/../sed/lib/stdckdint.in.h")
    get_filename_component(SED_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../sed" ABSOLUTE)
elseif(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/sed/sed/sed.h" AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/sed/lib/stdckdint.in.h")
    get_filename_component(SED_SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/sed" ABSOLUTE)
else()
    message(STATUS "[sed-windows] Fetching upstream GNU sed 4.10 release tarball...")
    FetchContent_Declare(
        gnu_sed_upstream
        URL
            "https://ftp.gnu.org/gnu/sed/sed-4.10.tar.xz"
            "https://ftpmirror.gnu.org/sed/sed-4.10.tar.xz"
        URL_HASH SHA256=b8e72182b2ec96a3574e2998c47b7aaa64cc20ce000d8e9ac313cc07cecf28c7
        DOWNLOAD_EXTRACT_TIMESTAMP TRUE
    )
    FetchContent_MakeAvailable(gnu_sed_upstream)
    set(SED_SOURCE_DIR "${gnu_sed_upstream_SOURCE_DIR}")
endif()

message(STATUS "[sed-windows] Upstream GNU sed 4.10 source dir: ${SED_SOURCE_DIR}")

# -----------------------------------------------------------------------------
# 3. Generate Build-Time Headers & SHA-256 Manifest via cdd-c-transform
# -----------------------------------------------------------------------------
include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/GenerateSedHeaders.cmake")

sed_extract_upstream_version("${SED_SOURCE_DIR}" SED_VERSION)
set(SED_GEN_DIR "${CMAKE_CURRENT_BINARY_DIR}/sed_generated")
set(SED_TRANSFORM_DIR "${CMAKE_CURRENT_BINARY_DIR}/transformed_upstream")

set(_GEN_FLAGS "")
if(SED_TARGET_DOS)
    list(APPEND _GEN_FLAGS TARGET_DOS)
elseif(WIN32)
    list(APPEND _GEN_FLAGS TARGET_WIN32)
else()
    include(CheckIncludeFile)
    include(CheckSymbolExists)
    set(CMAKE_REQUIRED_DEFINITIONS "-D_GNU_SOURCE=1")
    check_include_file("stdio_ext.h" SED_HOST_HAVE_STDIO_EXT_H)
    if(SED_HOST_HAVE_STDIO_EXT_H)
        check_symbol_exists(__fwriting "stdio.h;stdio_ext.h" SED_HOST_HAVE___FWRITING)
    endif()
    check_symbol_exists(getprogname "stdlib.h" SED_HOST_HAVE_GETPROGNAME)
    unset(CMAKE_REQUIRED_DEFINITIONS)
    if(SED_HOST_HAVE___FWRITING)
        list(APPEND _GEN_FLAGS HAVE_FWRITING)
    endif()
    if(NOT SED_HOST_HAVE_GETPROGNAME)
        list(APPEND _GEN_FLAGS NO_HOST_GETPROGNAME)
    endif()
endif()

sed_generate_build_files(
    SED_DIR "${SED_SOURCE_DIR}"
    OUT_DIR "${SED_GEN_DIR}"
    ${_GEN_FLAGS}
)

# -----------------------------------------------------------------------------
# 4. Define Unmodified Upstream Source Lists & Transform via cdd-c-transform
# -----------------------------------------------------------------------------
set(SED_GNULIB_REL_SOURCES
    acl-errno-valid.c
    acl-internal.c
    basename-lgpl.c
    binary-io.c
    c-ctype.c
    c-strcasecmp.c
    c32isprint.c
    c32isspace.c
    c32rtomb.c
    c32tob.c
    c32tolower.c
    c32toupper.c
    canonicalize-lgpl.c
    cloexec.c
    copy-acl.c
    dfa.c
    dirname-lgpl.c
    error.c
    exitfail.c
    file-has-acl.c
    fseterr.c
    get-permissions.c
    getdelim.c
    getfilecon.c
    glthread/lock.c
    glthread/once.c
    glthread/threadlib.c
    hard-locale.c
    ialloc.c
    issymlink.c
    localcharset.c
    localeinfo.c
    malloc/dynarray_at_failure.c
    malloc/dynarray_emplace_enlarge.c
    malloc/dynarray_finalize.c
    malloc/dynarray_resize.c
    malloc/dynarray_resize_clear.c
    malloc/scratch_buffer_grow.c
    malloc/scratch_buffer_grow_preserve.c
    malloc/scratch_buffer_set_array_size.c
    malloca.c
    mbrtoc32.c
    mempcpy.c
    memrchr.c
    obstack.c
    progname.c
    qcopy-acl.c
    qset-acl.c
    quotearg.c
    rawmemchr.c
    reallocarray.c
    regex.c
    same-inode.c
    se-context.c
    se-label.c
    se-selinux.c
    set-acl.c
    set-permissions.c
    setlocale_null-unlocked.c
    setlocale_null.c
    stat-time.c
    stdio-consolesafe.c
    stripslash.c
    strverscmp.c
    unicase/tolower.c
    unicase/toupper.c
    unictype/ctype_print.c
    unictype/ctype_space.c
    version-etc-fsf.c
    version-etc.c
    xalloc-die.c
    xmalloc.c
)

if(WIN32 OR SED_TARGET_DOS)
    list(APPEND SED_GNULIB_REL_SOURCES
        btowc.c
        lc-charset-dispatch.c
        mbrtowc.c
        mbsinit.c
        mbtowc-lock.c
        wcrtomb.c
        wctob.c
    )
endif()

if(NOT SED_TARGET_DOS AND NOT SED_HOST_HAVE___FWRITING)
    list(APPEND SED_GNULIB_REL_SOURCES fwriting.c)
endif()

if(NOT WIN32 AND NOT SED_TARGET_DOS AND NOT SED_HOST_HAVE_GETPROGNAME)
    list(APPEND SED_GNULIB_REL_SOURCES getprogname.c)
endif()

if(WIN32 AND NOT SED_TARGET_DOS)
    list(APPEND SED_GNULIB_REL_SOURCES msvc-inval.c msvc-nothrow.c)
endif()

set(SED_GNULIB_RAW_SOURCES "")
foreach(_rel IN LISTS SED_GNULIB_REL_SOURCES)
    list(APPEND SED_GNULIB_RAW_SOURCES "${SED_SOURCE_DIR}/lib/${_rel}")
endforeach()

set(SED_CORE_RAW_SOURCES
    "${SED_SOURCE_DIR}/sed/compile.c"
    "${SED_SOURCE_DIR}/sed/debug.c"
    "${SED_SOURCE_DIR}/sed/execute.c"
    "${SED_SOURCE_DIR}/sed/mbcs.c"
    "${SED_SOURCE_DIR}/sed/regexp.c"
    "${SED_SOURCE_DIR}/sed/sed.c"
    "${SED_SOURCE_DIR}/sed/utils.c"
)

set(_SED_TRANSFORM_INCLUDE_DIRS
    "${SED_GEN_DIR}"
    "${SED_SOURCE_DIR}"
    "${SED_SOURCE_DIR}/sed"
    "${SED_SOURCE_DIR}/lib"
)

if(SED_TARGET_DOS)
    set(_SED_DOS_COMPOUND_LIT_SOURCES
        "${SED_SOURCE_DIR}/lib/localeinfo.c"
        "${SED_SOURCE_DIR}/lib/malloc/dynarray_finalize.c"
        "${SED_SOURCE_DIR}/lib/regex.c"
        "${SED_SOURCE_DIR}/lib/stat-time.c"
    )
    list(REMOVE_ITEM SED_GNULIB_RAW_SOURCES ${_SED_DOS_COMPOUND_LIT_SOURCES})
    auto_win_msvc_transform_sources(
        SOURCE_ROOT "${SED_SOURCE_DIR}"
        OUTPUT_DIR "${SED_TRANSFORM_DIR}"
        OUTPUT_VAR SED_GNULIB_ACTIVE_SOURCES
        TARGET_PROFILE "iso-c99"
        INCLUDE_DIRS ${_SED_TRANSFORM_INCLUDE_DIRS}
        EXTRA_ARGS "--passes=macros,gnu,c_lowering"
        SOURCES ${SED_GNULIB_RAW_SOURCES}
    )
    auto_win_msvc_transform_sources(
        SOURCE_ROOT "${SED_SOURCE_DIR}"
        OUTPUT_DIR "${SED_TRANSFORM_DIR}"
        OUTPUT_VAR _SED_DOS_CL_ACTIVE_SOURCES
        TARGET_PROFILE "watcom"
        INCLUDE_DIRS ${_SED_TRANSFORM_INCLUDE_DIRS}
        EXTRA_ARGS "--passes=macros,c_lowering"
        SOURCES ${_SED_DOS_COMPOUND_LIT_SOURCES}
    )
    list(APPEND SED_GNULIB_ACTIVE_SOURCES ${_SED_DOS_CL_ACTIVE_SOURCES})
    auto_win_msvc_transform_sources(
        SOURCE_ROOT "${SED_SOURCE_DIR}"
        OUTPUT_DIR "${SED_TRANSFORM_DIR}"
        OUTPUT_VAR SED_CORE_ACTIVE_SOURCES
        TARGET_PROFILE "iso-c99"
        INCLUDE_DIRS ${_SED_TRANSFORM_INCLUDE_DIRS}
        EXTRA_ARGS "--passes=macros,gnu,c_lowering"
        SOURCES ${SED_CORE_RAW_SOURCES}
    )
else()
    auto_win_msvc_transform_sources(
        SOURCE_ROOT "${SED_SOURCE_DIR}"
        OUTPUT_DIR "${SED_TRANSFORM_DIR}"
        OUTPUT_VAR SED_GNULIB_ACTIVE_SOURCES
        INCLUDE_DIRS ${_SED_TRANSFORM_INCLUDE_DIRS}
        EXTRA_ARGS "--passes=c_lowering"
        SOURCES ${SED_GNULIB_RAW_SOURCES}
    )
    auto_win_msvc_transform_sources(
        SOURCE_ROOT "${SED_SOURCE_DIR}"
        OUTPUT_DIR "${SED_TRANSFORM_DIR}"
        OUTPUT_VAR SED_CORE_ACTIVE_SOURCES
        INCLUDE_DIRS ${_SED_TRANSFORM_INCLUDE_DIRS}
        EXTRA_ARGS "--passes=c_lowering"
        SOURCES ${SED_CORE_RAW_SOURCES}
    )
endif()

# -----------------------------------------------------------------------------
# 5. Target Configuration Helpers & Coverage Interface Target
# -----------------------------------------------------------------------------
add_library(sed_coverage_flags INTERFACE)
if(SED_ENABLE_COVERAGE)
    if(CMAKE_C_COMPILER_ID MATCHES "GNU|Clang")
        target_compile_options(sed_coverage_flags INTERFACE --coverage -O0 -g)
        target_link_options(sed_coverage_flags INTERFACE --coverage)
    elseif(MSVC)
        target_compile_options(sed_coverage_flags INTERFACE /Zi /Od)
        target_link_options(sed_coverage_flags INTERFACE /DEBUG:FULL)
    endif()
endif()

if(NOT MSVC AND NOT SED_TARGET_DOS)
    include(CheckCCompilerFlag)
    check_c_compiler_flag("-Wno-c23-extensions" SED_HAS_WNO_C23_EXTENSIONS)
endif()

function(_sed_configure_upstream_target _tgt)
    target_include_directories(${_tgt} BEFORE PRIVATE
        "${SED_GEN_DIR}"
        "${SED_TRANSFORM_DIR}"
        "${SED_TRANSFORM_DIR}/sed"
        "${SED_TRANSFORM_DIR}/lib"
        "${SED_SOURCE_DIR}"
        "${SED_SOURCE_DIR}/sed"
        "${SED_SOURCE_DIR}/lib"
    )

    target_compile_definitions(${_tgt} PRIVATE HAVE_CONFIG_H=1)

    if(MSVC)
        if(SED_STATIC_CRT)
            set(_sed_crt "MultiThreaded$<$<CONFIG:Debug>:Debug>")
        else()
            set(_sed_crt "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
        endif()
        target_compile_features(${_tgt} PRIVATE c_std_11)
        set_target_properties(${_tgt} PROPERTIES
            C_STANDARD 11
            C_STANDARD_REQUIRED ON
            C_EXTENSIONS ON
            MSVC_RUNTIME_LIBRARY "${_sed_crt}"
        )
        target_compile_options(${_tgt} PRIVATE
            /W4 /WX
            /utf-8
            "/FI${SED_GEN_DIR}/config.h"
            /wd4018 /wd4090 /wd4100 /wd4101 /wd4116 /wd4127 /wd4146 /wd4189
            /wd4200 /wd4244 /wd4245 /wd4267 /wd4308 /wd4389 /wd4456
            /wd4457 /wd4459 /wd4701 /wd4702 /wd4706 /wd4996
        )
    elseif(SED_TARGET_DOS)
        target_compile_definitions(${_tgt} PRIVATE OPENWATCOM_COMPAT_H=1)
        target_compile_options(${_tgt} PRIVATE
            -bt=dos -mf -3r -ot -s -zm -d0 -za99 -ze -aa -zq
            -wcd=107 -wcd=124 -wcd=136 -wcd=201 -wcd=202 -wcd=302 -wcd=303
            "-fi=${SED_GEN_DIR}/config.h"
        )
    else()
        target_compile_features(${_tgt} PRIVATE c_std_11)
        set_target_properties(${_tgt} PROPERTIES
            C_STANDARD 11
            C_STANDARD_REQUIRED ON
            C_EXTENSIONS ON
        )
        target_compile_options(${_tgt} PRIVATE
            -include "${SED_GEN_DIR}/config.h"
            -Wno-unused-parameter
            -Wno-sign-compare
            $<$<BOOL:${SED_HAS_WNO_C23_EXTENSIONS}>:-Wno-c23-extensions>
        )
    endif()
endfunction()

# -----------------------------------------------------------------------------
# 6. Build libsed_gnulib and Production sed Executable
# -----------------------------------------------------------------------------
add_library(libsed_gnulib STATIC)
target_sources(libsed_gnulib PRIVATE ${SED_GNULIB_ACTIVE_SOURCES})
target_link_libraries(libsed_gnulib PUBLIC auto-win-msvc)
_sed_configure_upstream_target(libsed_gnulib)

add_executable(sed)
target_sources(sed PRIVATE
    ${SED_CORE_ACTIVE_SOURCES}
    "${SED_GEN_DIR}/version.c"
)
target_link_libraries(sed PRIVATE libsed_gnulib sed_coverage_flags)
_sed_configure_upstream_target(sed)

if(SED_TARGET_DOS)
    target_link_options(sed PRIVATE "option" "eliminate,stack=524288")
endif()

# -----------------------------------------------------------------------------
# 7. Strict ISO C89 Test Suite (BUILD_TESTING)
# -----------------------------------------------------------------------------
if(BUILD_TESTING)
    add_library(libsed_testable STATIC)
    target_sources(libsed_testable PRIVATE
        ${SED_CORE_ACTIVE_SOURCES}
        "${SED_GEN_DIR}/version.c"
    )
    target_link_libraries(libsed_testable PUBLIC libsed_gnulib sed_coverage_flags)
    _sed_configure_upstream_target(libsed_testable)
    target_include_directories(libsed_testable BEFORE PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/tests")
    target_compile_definitions(libsed_testable PRIVATE
        SED_TESTABLE_BUILD=1
        main=sed_testable_main
        $<$<BOOL:${SED_TARGET_DOS}>:lint=1>
    )

    function(_sed_apply_strict_c89_flags _test_tgt)
        if(MSVC)
            if(SED_STATIC_CRT)
                set(_sed_crt "MultiThreaded$<$<CONFIG:Debug>:Debug>")
            else()
                set(_sed_crt "MultiThreaded$<$<CONFIG:Debug>:Debug>DLL")
            endif()
            set_target_properties(${_test_tgt} PROPERTIES
                C_STANDARD 90
                C_STANDARD_REQUIRED ON
                C_EXTENSIONS OFF
                MSVC_RUNTIME_LIBRARY "${_sed_crt}"
            )
            target_compile_definitions(${_test_tgt} PRIVATE _CRT_SECURE_NO_WARNINGS)
            target_compile_options(${_test_tgt} PRIVATE /W4 /WX /TC /utf-8)
        elseif(SED_TARGET_DOS)
            target_compile_definitions(${_test_tgt} PRIVATE OPENWATCOM_COMPAT_H=1)
            # Strict ANSI C89 (-za, NOT -za99) with warnings-as-errors (-w4 -wx)
            target_compile_options(${_test_tgt} PRIVATE
                -bt=dos -mf -3r -ot -s -zm -d0 -za -zq -w4 -wx
            )
        else()
            set_target_properties(${_test_tgt} PROPERTIES
                C_STANDARD 90
                C_STANDARD_REQUIRED ON
                C_EXTENSIONS OFF
            )
            target_compile_definitions(${_test_tgt} PRIVATE _POSIX_C_SOURCE=200809L)
            target_compile_options(${_test_tgt} PRIVATE
                -pedantic
                -pedantic-errors
                -Wall
                -Wextra
                -Werror
                -Wdeclaration-after-statement
                -Wstrict-prototypes
                -Wmissing-prototypes
                -Wold-style-definition
            )
        endif()
    endfunction()

    add_library(sed_test_harness STATIC)
    target_sources(sed_test_harness PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/tests/sed_test_harness.c")
    target_include_directories(sed_test_harness BEFORE PUBLIC
        "${CMAKE_CURRENT_SOURCE_DIR}/tests"
        "${SED_GEN_DIR}"
    )
    target_link_libraries(sed_test_harness PUBLIC sed_coverage_flags)
    _sed_apply_strict_c89_flags(sed_test_harness)

    add_library(sed_test_inproc STATIC)
    target_sources(sed_test_inproc PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/tests/sed_test_inproc.c")
    target_include_directories(sed_test_inproc BEFORE PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/tests"
        "${SED_GEN_DIR}"
    )
    target_link_libraries(sed_test_inproc PUBLIC libsed_testable sed_test_harness)
    _sed_apply_strict_c89_flags(sed_test_inproc)

    set(_SED_C89_TEST_EXES
        t_hygien
        t_cli
        t_cmds
        t_reg410
        t_white
    )
    set(_SED_C89_TEST_SRCS
        test_upstream_immutability.c
        test_sed_cli_options.c
        test_sed_addresses_cmds.c
        test_sed_410_regressions.c
        test_sed_whitebox.c
    )

    foreach(_exe_name _src_file IN ZIP_LISTS _SED_C89_TEST_EXES _SED_C89_TEST_SRCS)
        add_executable(${_exe_name})
        target_sources(${_exe_name} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/tests/${_src_file}")
        _sed_apply_strict_c89_flags(${_exe_name})

        if(SED_TARGET_DOS)
            target_link_options(${_exe_name} PRIVATE "option" "eliminate,stack=163840")
        endif()

        if(_exe_name STREQUAL "t_white" OR _exe_name STREQUAL "t_cli")
            target_link_libraries(${_exe_name} PRIVATE sed_test_inproc)
        elseif(SED_TARGET_DOS AND NOT _exe_name STREQUAL "t_hygien")
            target_compile_definitions(${_exe_name} PRIVATE SED_DOS_INPROC=1)
            target_link_libraries(${_exe_name} PRIVATE sed_test_inproc)
        else()
            target_link_libraries(${_exe_name} PRIVATE sed_test_harness)
        endif()

        if(NOT _exe_name STREQUAL "t_white")
            add_dependencies(${_exe_name} sed)
        endif()

        if(SED_TARGET_DOS)
            add_test(NAME ${_exe_name} COMMAND ${_exe_name})
        else()
            add_test(
                NAME ${_exe_name}
                COMMAND ${_exe_name} "$<TARGET_FILE:sed>"
            )
        endif()
    endforeach()

    if(SED_TARGET_DOS)
        set_tests_properties(t_hygien PROPERTIES FIXTURES_SETUP dos_sed_fixtures)
        # Direct COMMAND.COM -> SED.EXE E2E verification tests for MS-DOS 1.25 / 2.0 / 4.0 / FreeDOS
        add_test(NAME sed_dos_version COMMAND sed --version)
        set_tests_properties(sed_dos_version PROPERTIES PASS_REGULAR_EXPRESSION "4\\.10")
        add_test(NAME sed_dos_subst COMMAND sed -e s/foo/bar/g SEDIN.TXT)
        set_tests_properties(sed_dos_subst PROPERTIES
            FIXTURES_REQUIRED dos_sed_fixtures
            PASS_REGULAR_EXPRESSION "bar"
        )
        add_test(NAME sed_dos_progfile COMMAND sed -f SEDPRG.SED SEDIN.TXT)
        set_tests_properties(sed_dos_progfile PROPERTIES
            FIXTURES_REQUIRED dos_sed_fixtures
            PASS_REGULAR_EXPRESSION "FROM_PRG"
        )
        add_test(NAME sed_dos_ere_backref COMMAND sed -E -e [[s/^(.?)(.?).?\2\1$/OK/]] SEDIN.TXT)
        set_tests_properties(sed_dos_ere_backref PROPERTIES
            FIXTURES_REQUIRED dos_sed_fixtures
            PASS_REGULAR_EXPRESSION "OK"
        )
        add_test(NAME sed_dos_ranges_cmds COMMAND sed -n -f SEDRNG.SED SEDIN.TXT)
        set_tests_properties(sed_dos_ranges_cmds PROPERTIES
            FIXTURES_REQUIRED dos_sed_fixtures
            PASS_REGULAR_EXPRESSION "AbbA"
        )
        add_test(NAME sed_dos_translit COMMAND sed -e y/abc/XYZ/ SEDIN.TXT)
        set_tests_properties(sed_dos_translit PROPERTIES
            FIXTURES_REQUIRED dos_sed_fixtures
            PASS_REGULAR_EXPRESSION "XYZ"
        )
    else()
        add_test(
            NAME verify_c89_and_docs
            COMMAND "${CMAKE_COMMAND}"
                "-DPROJECT_ROOT=${CMAKE_CURRENT_SOURCE_DIR}"
                "-DSED_GEN_DIR=${SED_GEN_DIR}"
                -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/VerifyC89Strict.cmake"
        )
        if(SED_ENABLE_COVERAGE AND CMAKE_C_COMPILER_ID MATCHES "GNU|Clang")
            add_custom_target(coverage
                COMMAND "${CMAKE_COMMAND}"
                    "-DBUILD_DIR=${CMAKE_CURRENT_BINARY_DIR}"
                    "-DRESET_COUNTERS=ON"
                    -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/VerifyCoverage.cmake"
                COMMAND "${CMAKE_CTEST_COMMAND}" --output-on-failure
                COMMAND "${CMAKE_COMMAND}"
                    "-DPROJECT_ROOT=${CMAKE_CURRENT_SOURCE_DIR}"
                    "-DBUILD_DIR=${CMAKE_CURRENT_BINARY_DIR}"
                    "-DLCOV_OUT=${CMAKE_CURRENT_BINARY_DIR}/lcov.info"
                    "-DCOMPILER_ID=${CMAKE_C_COMPILER_ID}"
                    "-DC_COMPILER=${CMAKE_C_COMPILER}"
                    -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/VerifyCoverage.cmake"
                WORKING_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}"
                DEPENDS sed t_hygien t_cli t_cmds t_reg410 t_white
                COMMENT "Running strict C89 test suites and enforcing 100% coverage gates"
                VERBATIM
            )
        endif()
    endif()
endif()

# -----------------------------------------------------------------------------
# 8. Install & CPack Rules
# -----------------------------------------------------------------------------
install(TARGETS sed RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")

if(SED_TARGET_DOS AND DEFINED ENV{WATCOM})
    foreach(_ext dos32a.exe dos4gw.exe)
        if(EXISTS "$ENV{WATCOM}/binw/${_ext}")
            install(FILES "$ENV{WATCOM}/binw/${_ext}" DESTINATION "${CMAKE_INSTALL_BINDIR}")
        endif()
    endforeach()
endif()

install(FILES
    "${CMAKE_CURRENT_SOURCE_DIR}/LICENSE-APACHE"
    "${CMAKE_CURRENT_SOURCE_DIR}/LICENSE-CC0"
    "${CMAKE_CURRENT_SOURCE_DIR}/LICENSE-MIT"
    DESTINATION "${CMAKE_INSTALL_DATADIR}/licenses/sed-windows"
)

include("${CMAKE_CURRENT_SOURCE_DIR}/CPackConfig.cmake")
include("${CMAKE_CURRENT_SOURCE_DIR}/CPackSourceConfig.cmake")
include(CPack)
