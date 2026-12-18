#[=======================================================================[.rst:
GenerateSedHeaders
------------------

Deterministic CMake build-time header and manifest generator for GNU ``sed``
``4.10`` across Native Windows (MSVC), 32-bit Protected-Mode MS-DOS
(OpenWatcom v2), and POSIX coverage hosts, powered out-of-tree by
``cdd-c-transform`` and ``auto-win-msvc`` with zero upstream mutations and zero
CMake regex or substring source-patching hacks.

Reads upstream ``sed-4.10`` templates (``config_h.in``, ``configure.ac``,
``.tarball-version``, ``lib/*.in.h``, ``lib/eloop-threshold.h``, and
``lib/malloc/*``) without modifying a single byte in ``SED_SOURCE_DIR`` and
emits all instantiated build headers and the SHA-256 immutability manifest into
``OUT_DIR`` (typically ``${CMAKE_CURRENT_BINARY_DIR}/sed_generated``).

Functions
^^^^^^^^^

.. command:: _sed_write_if_different

  Writes ``_content`` to ``_out_path`` only when the destination file is absent
  or differs byte-for-byte, preserving timestamps across incremental builds::

    _sed_write_if_different(<out_path> <content>)

.. command:: sed_extract_upstream_version

  Reads ``.tarball-version`` or ``configure.ac`` from ``SED_DIR`` and stores
  the upstream GNU ``sed`` version string (default ``4.10``) in ``OUT_VAR``::

    sed_extract_upstream_version(<sed_dir> <out_var>)

.. command:: sed_generate_build_files

  Delegates ``config_h.in`` -> ``config.h`` instantiation to
  ``auto_win_msvc_generate_autoconf_header`` and all Gnulib ``.in.h`` / Glibc
  ``.gl.h`` template instantiations (``stdckdint.h``, ``stdcountof.h``,
  ``obstack.h``, ``error.h``, ``uchar.h``, ``unitypes.h``, ``unicase.h``,
  ``unictype.h``, ``uninorm.h``, ``selinux/*.h``, ``malloc/*.gl.h``,
  ``eloop-threshold.h``, and conditional ``alloca.h`` on Windows/DOS) to
  ``auto_win_msvc_instantiate_gnulib_headers``, while emitting ``version.h``,
  ``version.c``, and ``upstream_manifest.h`` (SHA-256 table of every upstream
  ``.c`` and ``.h`` file) inside ``OUT_DIR``::

    sed_generate_build_files(
        SED_DIR <dir>
        OUT_DIR <dir>
        [TARGET_DOS]
        [TARGET_WIN32]
        [HAVE_FWRITING]
        [NO_HOST_GETPROGNAME]
    )
#]=======================================================================]

cmake_minimum_required(VERSION 3.16)

string(ASCII 10 _SED_GH_NL)
string(ASCII 34 _SED_GH_DQ)

# -----------------------------------------------------------------------------
# _sed_write_if_different(<path> <content>)
# -----------------------------------------------------------------------------
function(_sed_write_if_different _out_path _content)
    get_filename_component(_parent "${_out_path}" DIRECTORY)
    if(_parent AND NOT EXISTS "${_parent}")
        file(MAKE_DIRECTORY "${_parent}")
    endif()
    if(EXISTS "${_out_path}")
        file(READ "${_out_path}" _existing)
        if("${_existing}" STREQUAL "${_content}")
            return()
        endif()
    endif()
    file(WRITE "${_out_path}" "${_content}")
endfunction()

# -----------------------------------------------------------------------------
# sed_extract_upstream_version(<sed_dir> <out_var>)
# -----------------------------------------------------------------------------
function(sed_extract_upstream_version _sed_dir _out_var)
    set(_ver "4.10")
    if(EXISTS "${_sed_dir}/.tarball-version")
        file(STRINGS "${_sed_dir}/.tarball-version" _lines LIMIT_COUNT 1)
        if(_lines)
            list(GET _lines 0 _cand)
            string(STRIP "${_cand}" _cand)
            if(_cand MATCHES [[^[0-9]+\.[0-9]+]])
                set(_ver "${_cand}")
            endif()
        endif()
    elseif(EXISTS "${_sed_dir}/configure.ac")
        file(READ "${_sed_dir}/configure.ac" _ac)
        if(_ac MATCHES [=[AC_INIT[(][[]GNU sed[]],[
]*[[]([0-9]+[.][0-9]+([.][0-9]+)?)[]]]=])
            set(_ver "${CMAKE_MATCH_1}")
        endif()
    endif()
    set(${_out_var} "${_ver}" PARENT_SCOPE)
endfunction()

# -----------------------------------------------------------------------------
# sed_generate_build_files(SED_DIR <dir> OUT_DIR <dir> [TARGET_DOS] [TARGET_WIN32] [HAVE_FWRITING] [NO_HOST_GETPROGNAME])
# -----------------------------------------------------------------------------
function(sed_generate_build_files)
    set(_options TARGET_DOS TARGET_WIN32 HAVE_FWRITING NO_HOST_GETPROGNAME)
    set(_oneValueArgs SED_DIR OUT_DIR)
    cmake_parse_arguments(_ARG "${_options}" "${_oneValueArgs}" "" ${ARGN})

    if(NOT _ARG_SED_DIR OR NOT EXISTS "${_ARG_SED_DIR}/sed/sed.h")
        message(FATAL_ERROR "[GenerateSedHeaders] Invalid SED_DIR '${_ARG_SED_DIR}': missing sed/sed.h")
    endif()
    if(NOT _ARG_OUT_DIR)
        message(FATAL_ERROR "[GenerateSedHeaders] OUT_DIR is required")
    endif()
    if(NOT EXISTS "${_ARG_SED_DIR}/config_h.in")
        message(FATAL_ERROR "[GenerateSedHeaders] Missing ${_ARG_SED_DIR}/config_h.in")
    endif()

    if(NOT COMMAND auto_win_msvc_generate_autoconf_header)
        set(_awm_candidates "")
        if(DEFINED auto_win_msvc_SOURCE_DIR AND NOT "${auto_win_msvc_SOURCE_DIR}" STREQUAL "")
            list(APPEND _awm_candidates "${auto_win_msvc_SOURCE_DIR}")
        endif()
        if(DEFINED AUTO_WIN_MSVC_DIR AND NOT "${AUTO_WIN_MSVC_DIR}" STREQUAL "")
            list(APPEND _awm_candidates "${AUTO_WIN_MSVC_DIR}")
        endif()
        list(APPEND _awm_candidates
            "${CMAKE_CURRENT_LIST_DIR}/../auto-win-msvc"
            "${CMAKE_CURRENT_LIST_DIR}/../../auto-win-msvc"
        )
        foreach(_awm_cand IN LISTS _awm_candidates)
            if(EXISTS "${_awm_cand}/cmake/AutoWinMsvcTransform.cmake")
                include("${_awm_cand}/cmake/AutoWinMsvcTransform.cmake")
                break()
            endif()
        endforeach()
    endif()
    if(NOT COMMAND auto_win_msvc_generate_autoconf_header)
        message(FATAL_ERROR "[GenerateSedHeaders] AutoWinMsvcTransform.cmake (auto_win_msvc_generate_autoconf_header) not loaded")
    endif()

    file(MAKE_DIRECTORY "${_ARG_OUT_DIR}")
    file(MAKE_DIRECTORY "${_ARG_OUT_DIR}/selinux")
    file(MAKE_DIRECTORY "${_ARG_OUT_DIR}/malloc")

    sed_extract_upstream_version("${_ARG_SED_DIR}" _sed_ver)

    if(_ARG_TARGET_DOS)
        set(_cdd_profile "watcom")
        set(_small_wchar "1")
    elseif(_ARG_TARGET_WIN32)
        set(_cdd_profile "modern")
        set(_small_wchar "1")
    else()
        set(_cdd_profile "iso-c11")
        set(_small_wchar "0")
    endif()

    # 1. Generate Automake BUILT_SOURCES: version.h and version.c
    #    Generic OS/POSIX/DOS polyfills (mkostemp, rename, popen, pclose,
    #    posix_claim_dos125_mkstemp_fp, posix_fdopen, posix_setmode,
    #    posix_fstat, posix_setlocale, posix_is*, posix_watcom_malloc/calloc/
    #    realloc, S_TYPEIS*) live in ../auto-win-msvc. Only sed's Version
    #    symbol and MS-DOS 1.25 FCB in-process test-harness redirection glue
    #    referenced by tests/sed_test_inproc.c are emitted here.
    _sed_write_if_different(
        "${_ARG_OUT_DIR}/version.h"
        "extern char const *Version;${_SED_GH_NL}"
    )
    set(_ver_c "#include <config.h>
char const *Version = ${_SED_GH_DQ}${_sed_ver}${_SED_GH_DQ};
#if defined(SED_TESTABLE_BUILD) && defined(lint)
#include ${_SED_GH_DQ}sed.h${_SED_GH_DQ}
#undef finish_program
void finish_program(struct vector *program);
void finish_program(struct vector *program) {
  struct vector empty_v;
  empty_v.v = NULL;
  empty_v.v_length = 0;
  empty_v.v_allocated = 0;
  _sed_real_finish_program(program != NULL ? program : &empty_v);
}
#endif
#if defined(__WATCOMC__)
#include <fcntl.h>
#include <io.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#undef fread
#undef fwrite
#undef fflush
#undef fclose
#undef ferror
#undef mkostemp
#undef rename
#undef fdopen
#undef popen
#undef pclose
static unsigned long g_sed_watcom_pre_fds = 0UL;
static char g_sed_w_in_path[32];
static char g_sed_w_out_path[32];
static FILE *g_sed_w_fi = NULL;
static FILE *g_sed_w_fo = NULL;
static FILE *g_sed_w_fe = NULL;
static unsigned char g_sed_dos125_in_buf[4096];
static int g_sed_dos125_in_ready = 0;
static void sed_watcom_fix_dos125_iosys(void) {
  static const unsigned char stub1[22] = {
      0x80U, 0xfcU, 0x2eU, 0x77U, 0x05U, 0x2eU, 0xffU, 0x2eU,
      0x30U, 0x04U, 0xb8U, 0x01U, 0x00U, 0x55U, 0x89U, 0xe5U,
      0x80U, 0x4eU, 0x06U, 0x01U, 0x5dU, 0xcfU};
  static const unsigned char stub2[15] = {
      0x80U, 0x7dU, 0x01U, 0x00U, 0x74U, 0x08U, 0x55U, 0x9cU,
      0x2eU, 0xffU, 0x1eU, 0x30U, 0x04U, 0x5dU, 0xc3U};
  static const unsigned char jmp_p1[5] = {0xe9U, 0xd3U, 0x07U, 0x90U, 0x90U};
  static const unsigned char call_p2[6] = {0xe8U, 0xdaU, 0x05U,
                                           0x90U, 0x90U, 0x90U};
  if (_osmajor < 2U) {
    unsigned char *iosys = (unsigned char *)0x00000700UL;
    if (iosys[0x07fa] != 0xe9U) {
      memcpy(iosys + 0x0fd0, stub1, sizeof(stub1));
      memcpy(iosys + 0x0fe7, stub2, sizeof(stub2));
      memcpy(iosys + 0x07fa, jmp_p1, sizeof(jmp_p1));
      memcpy(iosys + 0x0a0a, call_p2, sizeof(call_p2));
    }
  }
}
void sed_watcom_prep_inproc_stdio(void) {
  if (_osmajor >= 2) {
    (void)setmode(stdin->_handle, O_BINARY);
    (void)setmode(stdout->_handle, O_BINARY);
    (void)setmode(stderr->_handle, O_BINARY);
  }
  stdin->_cnt = 0;
  stdin->_ungotten = 0;
  stdin->_flag &= ~(_EOF | _SFERR | _ISTTY | _UNGET | _BINARY);
  stdin->_flag |= _READ;
  stdout->_cnt = 0;
  stdout->_flag &= ~(_EOF | _SFERR | _ISTTY | _BINARY);
  stdout->_flag |= _WRITE;
  stderr->_cnt = 0;
  stderr->_flag &= ~(_EOF | _SFERR | _ISTTY | _BINARY);
  stderr->_flag |= _WRITE | _IONBF;
}
static int _sed_w_count_file_cmds(const char *const *args) {
  int cnt = 0;
  size_t i;
  if (args == NULL) {
    return 0;
  }
  for (i = 0U; args[i] != NULL; ++i) {
    const char *p = args[i];
    for (; *p != (char)0; ++p) {
      if ((p[0] == 'w' || p[0] == 'W' || p[0] == 'R') && p[1] == ' ') {
        ++cnt;
      }
    }
  }
  return cnt;
}
static int _sed_w_has_inplace(const char *const *args) {
  size_t i;
  if (args == NULL) {
    return 0;
  }
  for (i = 0U; args[i] != NULL; ++i) {
    const char *a = args[i];
    if (a[0] == '-' && (a[1] == 'i' || strncmp(a, ${_SED_GH_DQ}--in-place${_SED_GH_DQ}, 10U) == 0)) {
      return 1;
    }
  }
  return 0;
}
static int _sed_w_has_unbuffered(const char *const *args) {
  size_t i;
  if (args == NULL) {
    return 0;
  }
  for (i = 0U; args[i] != NULL; ++i) {
    const char *a = args[i];
    if (strcmp(a, ${_SED_GH_DQ}-u${_SED_GH_DQ}) == 0 ||
        strcmp(a, ${_SED_GH_DQ}--unbuffered${_SED_GH_DQ}) == 0) {
      return 1;
    }
  }
  return 0;
}
int sed_watcom_inproc_begin(const char *const *args, const char *in_path,
                            const char *out_path, const char *err_path,
                            int saved[4]) {
  int idx;
  int reserve_two_files = (_sed_w_count_file_cmds(args) >= 2);
  int is_inplace = _sed_w_has_inplace(args);
  int is_unbuffered = _sed_w_has_unbuffered(args);
  sed_watcom_fix_dos125_iosys();
  g_sed_dos125_in_ready = 0;
  if (_osmajor >= 2) {
    g_sed_watcom_pre_fds = 0UL;
    for (idx = 5; idx < 29; ++idx) {
      if (lseek(idx, 0L, SEEK_CUR) != -1L) {
        g_sed_watcom_pre_fds |= (1UL << idx);
      }
    }
    g_sed_w_fi = fopen(in_path, ${_SED_GH_DQ}rb${_SED_GH_DQ});
    g_sed_w_fo = fopen(out_path, ${_SED_GH_DQ}wb${_SED_GH_DQ});
    g_sed_w_fe = fopen(err_path, ${_SED_GH_DQ}wb${_SED_GH_DQ});
    if (g_sed_w_fi == NULL || g_sed_w_fo == NULL || g_sed_w_fe == NULL) {
      if (g_sed_w_fi != NULL) {
        fclose(g_sed_w_fi);
        g_sed_w_fi = NULL;
      }
      if (g_sed_w_fo != NULL) {
        fclose(g_sed_w_fo);
        g_sed_w_fo = NULL;
      }
      if (g_sed_w_fe != NULL) {
        fclose(g_sed_w_fe);
        g_sed_w_fe = NULL;
      }
      return -1;
    }
    saved[0] = _dup(0);
    saved[1] = _dup(1);
    saved[2] = _dup(2);
    saved[3] = 0;
    (void)_dup2(_fileno(g_sed_w_fi), 0);
    (void)_dup2(_fileno(g_sed_w_fo), 1);
    (void)_dup2(_fileno(g_sed_w_fe), 2);
    sed_watcom_prep_inproc_stdio();
    return 0;
  }
  {
    int has_input = 0;
    int in_eof = 0;
    size_t in_len = 0U;
    FILE *probe;
    for (idx = 5; idx <= 8; ++idx) {
      (void)_close(idx);
    }
    probe = fopen(in_path, ${_SED_GH_DQ}rb${_SED_GH_DQ});
    if (probe == NULL) {
      return -1;
    }
    in_len = fread(g_sed_dos125_in_buf, 1U, sizeof(g_sed_dos125_in_buf), probe);
    if (feof(probe) != 0 || fgetc(probe) == EOF) {
      in_eof = 1;
    }
    fclose(probe);
    if (in_len > 0U || !in_eof) {
      has_input = 1;
    }
    if (in_eof && !is_unbuffered) {
      if (freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}rb${_SED_GH_DQ}, stdin) == NULL) {
        return -1;
      }
      (void)setvbuf(stdin, (char *)g_sed_dos125_in_buf, _IOFBF,
                    sizeof(g_sed_dos125_in_buf));
      stdin->_flag &= ~(_ISTTY | _EOF | _SFERR | _UNGET);
      stdin->_flag |= _READ | _BINARY;
      stdin->_ptr = g_sed_dos125_in_buf;
      stdin->_cnt = (int)in_len;
      g_sed_dos125_in_ready = 1;
    } else if (has_input) {
      if (freopen(in_path, ${_SED_GH_DQ}rb${_SED_GH_DQ}, stdin) == NULL) {
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}r${_SED_GH_DQ}, stdin);
        return -1;
      }
    } else {
      (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}r${_SED_GH_DQ}, stdin);
    }
    if (has_input && reserve_two_files && args != NULL && args[0] != NULL &&
        strcmp(args[0], ${_SED_GH_DQ}--debug${_SED_GH_DQ}) == 0) {
      FILE *ef = fopen(err_path, ${_SED_GH_DQ}wb${_SED_GH_DQ});
      if (ef == NULL) {
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}r${_SED_GH_DQ}, stdin);
        return -1;
      }
      fclose(ef);
      (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stderr);
      if (freopen(out_path, ${_SED_GH_DQ}wb${_SED_GH_DQ}, stdout) == NULL) {
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}r${_SED_GH_DQ}, stdin);
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stdout);
        return -1;
      }
    } else {
      if (freopen(err_path, ${_SED_GH_DQ}wb${_SED_GH_DQ}, stderr) == NULL) {
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}r${_SED_GH_DQ}, stdin);
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stderr);
        return -1;
      }
      if ((has_input && reserve_two_files) || is_inplace) {
        FILE *of = fopen(out_path, ${_SED_GH_DQ}wb${_SED_GH_DQ});
        if (of == NULL) {
          (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}r${_SED_GH_DQ}, stdin);
          (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stderr);
          return -1;
        }
        fclose(of);
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stdout);
      } else if (freopen(out_path, ${_SED_GH_DQ}wb${_SED_GH_DQ}, stdout) == NULL) {
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}r${_SED_GH_DQ}, stdin);
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stderr);
        (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stdout);
        return -1;
      }
    }
    if (stdin->_flag == 0) {
      stdin->_handle = 0;
      stdin->_flag = _READ;
    }
    if (stdout->_flag == 0) {
      stdout->_handle = 1;
      stdout->_flag = _WRITE;
    }
    if (stderr->_flag == 0) {
      stderr->_handle = 2;
      stderr->_flag = _WRITE;
    }
    stderr->_flag |= _IONBF;
    strncpy(g_sed_w_in_path, in_path, sizeof(g_sed_w_in_path) - 1U);
    g_sed_w_in_path[sizeof(g_sed_w_in_path) - 1U] = (char)0;
    strncpy(g_sed_w_out_path, out_path, sizeof(g_sed_w_out_path) - 1U);
    g_sed_w_out_path[sizeof(g_sed_w_out_path) - 1U] = (char)0;
    saved[0] = 0;
    saved[1] = 1;
    saved[2] = 2;
    saved[3] = 1;
    return 0;
  }
}
void sed_watcom_inproc_end(const int saved[4]) {
  int idx;
  (void)fflush(stdout);
  (void)fflush(stderr);
  if (saved[3] == 0) {
    (void)_dup2(saved[0], 0);
    (void)_dup2(saved[1], 1);
    (void)_dup2(saved[2], 2);
    (void)_close(saved[0]);
    (void)_close(saved[1]);
    (void)_close(saved[2]);
    if (g_sed_w_fi != NULL) {
      fclose(g_sed_w_fi);
      g_sed_w_fi = NULL;
    }
    if (g_sed_w_fo != NULL) {
      fclose(g_sed_w_fo);
      g_sed_w_fo = NULL;
    }
    if (g_sed_w_fe != NULL) {
      fclose(g_sed_w_fe);
      g_sed_w_fe = NULL;
    }
    for (idx = 5; idx < 29; ++idx) {
      if ((g_sed_watcom_pre_fds & (1UL << idx)) == 0UL &&
          lseek(idx, 0L, SEEK_CUR) != -1L) {
        (void)_close(idx);
      }
    }
    return;
  }
  g_sed_dos125_in_ready = 0;
  (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}r${_SED_GH_DQ}, stdin);
  (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stderr);
  (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stdout);
  if (stdin->_flag == 0) {
    stdin->_handle = 0;
    stdin->_flag = _READ;
  }
  if (stdout->_flag == 0) {
    stdout->_handle = 1;
    stdout->_flag = _WRITE;
  }
  if (stderr->_flag == 0) {
    stderr->_handle = 2;
    stderr->_flag = _WRITE;
  }
  stderr->_flag |= _IONBF;
  {
    char sync_buf[64];
    FILE *sync_fp = fopen(g_sed_w_out_path, ${_SED_GH_DQ}rb${_SED_GH_DQ});
    if (sync_fp != NULL) {
      (void)fread(sync_buf, 1U, sizeof(sync_buf), sync_fp);
      fclose(sync_fp);
    }
    if (strncmp(g_sed_w_in_path, ${_SED_GH_DQ}STI${_SED_GH_DQ}, 3) == 0) {
      (void)remove(g_sed_w_in_path);
    }
    sync_fp = fopen(g_sed_w_out_path, ${_SED_GH_DQ}rb${_SED_GH_DQ});
    if (sync_fp != NULL) {
      (void)fread(sync_buf, 1U, sizeof(sync_buf), sync_fp);
      fclose(sync_fp);
    }
  }
}
int sed_watcom_err_begin(const char *err_path, int saved[2]) {
  sed_watcom_fix_dos125_iosys();
  if (_osmajor >= 2) {
    g_sed_w_fe = fopen(err_path, ${_SED_GH_DQ}wb${_SED_GH_DQ});
    if (g_sed_w_fe == NULL) {
      return -1;
    }
    saved[0] = _dup(2);
    saved[1] = 0;
    (void)_dup2(_fileno(g_sed_w_fe), 2);
    stderr->_cnt = 0;
    stderr->_flag &= ~(_EOF | _SFERR | _ISTTY | _BINARY);
    stderr->_flag |= _WRITE | _IONBF;
    return 0;
  }
  if (freopen(err_path, ${_SED_GH_DQ}wb${_SED_GH_DQ}, stderr) == NULL) {
    (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stderr);
    return -1;
  }
  stderr->_flag |= _IONBF;
  saved[0] = 2;
  saved[1] = 1;
  return 0;
}
void sed_watcom_err_end(const int saved[2]) {
  (void)fflush(stderr);
  if (saved[1] == 0) {
    (void)_dup2(saved[0], 2);
    (void)_close(saved[0]);
    if (g_sed_w_fe != NULL) {
      fclose(g_sed_w_fe);
      g_sed_w_fe = NULL;
    }
    return;
  }
  (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stderr);
  stderr->_flag |= _IONBF;
  (void)freopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}w${_SED_GH_DQ}, stdout);
}
FILE *posix_claim_dos125_mkstemp_fp(int fd, const char *mode);
FILE *sed_watcom_claim_mkstemp_fp(int fd, const char *mode) {
  FILE *claimed = posix_claim_dos125_mkstemp_fp(fd, mode);
  if (claimed != NULL) {
    return claimed;
  }
  if (_osmajor < 2U && g_sed_dos125_in_ready != 0 && fd == _fileno(stdin)) {
    FILE *fp = fopen(${_SED_GH_DQ}CON${_SED_GH_DQ}, ${_SED_GH_DQ}rb${_SED_GH_DQ});
    if (fp != NULL) {
      unsigned char *cur_ptr = stdin->_ptr;
      int cur_cnt = stdin->_cnt;
      g_sed_dos125_in_ready = 0;
      stdin->_cnt = 0;
      (void)setvbuf(fp, (char *)g_sed_dos125_in_buf, _IOFBF,
                    sizeof(g_sed_dos125_in_buf));
      fp->_flag &= ~(_ISTTY | _EOF | _SFERR | _UNGET);
      fp->_flag |= _READ;
      if (mode != NULL && strchr(mode, 'b') == NULL) {
        fp->_flag &= ~_BINARY;
      } else {
        fp->_flag |= _BINARY;
      }
      fp->_ptr = cur_ptr;
      fp->_cnt = cur_cnt;
      return fp;
    }
  }
  return NULL;
}
FILE *sed_watcom_popen(const char *cmd, const char *type) {
  sed_watcom_fix_dos125_iosys();
  return popen(cmd, type);
}
int sed_watcom_pclose(FILE *fp) {
  return pclose(fp);
}
int sed_watcom_mkostemp(char *tmpl, int flags) {
  sed_watcom_fix_dos125_iosys();
  return posix_mkostemp(tmpl, flags);
}
int sed_watcom_rename(const char *oldpath, const char *newpath) {
  sed_watcom_fix_dos125_iosys();
  return posix_rename(oldpath, newpath);
}
#endif
")
    _sed_write_if_different("${_ARG_OUT_DIR}/version.c" "${_ver_c}")

    # 2. Emit companion config prologue/epilogue headers and instantiate
    #    config.h from upstream config_h.in via cdd-c-transform
    set(_cfg_pre
"/* Generated prologue for GNU sed ${_sed_ver} config.h. */
#ifndef SED_WINDOWS_CONFIG_PRE_H
#define SED_WINDOWS_CONFIG_PRE_H 1
#define _GL_CONFIG_H_INCLUDED 1
#ifndef _GNU_SOURCE
#define _GNU_SOURCE 1
#endif
#ifndef _CRT_SECURE_NO_WARNINGS
#define _CRT_SECURE_NO_WARNINGS 1
#endif
#ifndef _CRT_NONSTDC_NO_DEPRECATE
#define _CRT_NONSTDC_NO_DEPRECATE 1
#endif
#ifndef LOCALEDIR
#define LOCALEDIR ${_SED_GH_DQ}${_SED_GH_DQ}
#endif
#if defined(__WATCOMC__) || (!defined(__STDC_VERSION__) || __STDC_VERSION__ < 199901L)
#define FLEXIBLE_ARRAY_MEMBER 1
#else
#define FLEXIBLE_ARRAY_MEMBER /**/
#endif
#if defined(_MSC_VER) && !defined(restrict)
#define restrict __restrict
#elif defined(__WATCOMC__) && !defined(restrict)
#define restrict
#endif
#if (defined(_MSC_VER) || defined(__WATCOMC__)) && !defined(_Noreturn)
#if defined(_MSC_VER)
#define _Noreturn __declspec(noreturn)
#else
#define _Noreturn
#endif
#endif
#if defined(__WATCOMC__)
/* Pre-include OpenWatcom <malloc.h> before posix-core.h defines zero-size-safe
 * malloc/calloc/realloc function-like macros so _MALLOC_H_INCLUDED is set. */
#include <malloc.h>
#endif
#endif /* SED_WINDOWS_CONFIG_PRE_H */
")
    _sed_write_if_different("${_ARG_OUT_DIR}/sed_config_pre.h" "${_cfg_pre}")

    set(_cfg_post
"/* Generated epilogue binding ../auto-win-msvc polyfills for GNU sed ${_sed_ver}. */
#ifndef SED_WINDOWS_CONFIG_POST_H
#define SED_WINDOWS_CONFIG_POST_H 1

#if defined(_MSC_VER) || defined(__WATCOMC__)
#include <posix-core.h>
#if !defined(__cplusplus) && !defined(inline)
#define inline __inline
#endif
#endif
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <locale.h>
#include <stddef.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <wchar.h>
#include <stdckdint.h>
#ifndef CDD_STDCKDINT_SHIM_H
#define CDD_STDCKDINT_SHIM_H 1
#define __cdd_ckd_add(r, a, b) ((bool)_GL_INT_ADD_WRAPV((a), (b), (r)))
#define __cdd_ckd_sub(r, a, b) ((bool)_GL_INT_SUBTRACT_WRAPV((a), (b), (r)))
#define __cdd_ckd_mul(r, a, b) ((bool)_GL_INT_MULTIPLY_WRAPV((a), (b), (r)))
#endif

#ifndef O_BINARY
#define O_BINARY 0
#endif
#ifndef O_TEXT
#define O_TEXT 0
#endif

#if (defined(_MSC_VER) || defined(__WATCOMC__)) && !defined(__cplusplus)
#ifndef _Restrict_arr_
#define _Restrict_arr_
#endif
#ifndef max_align_t
typedef union {
  long __sed_align_l;
  double __sed_align_d;
  void *__sed_align_p;
} sed_max_align_t;
#define max_align_t sed_max_align_t
#endif
#endif

#if defined(__WATCOMC__) && !defined(__cplusplus)
#define _SED_SA_1(expr) extern int _sed_static_assert_check[(expr) ? 1 : -1]
#define _SED_SA_2(expr, msg) extern int _sed_static_assert_check[(expr) ? 1 : -1]
#define _SED_SA_PICK(_1, _2, NAME, ...) NAME
#undef static_assert
#define static_assert(...) _SED_SA_PICK(__VA_ARGS__, _SED_SA_2, _SED_SA_1)(__VA_ARGS__)
#undef _Static_assert
#define _Static_assert(expr, msg) _SED_SA_2(expr, msg)
#endif

#if defined(_WIN32) || defined(__WATCOMC__)
int rpl_mbsinit(const mbstate_t *ps);
size_t rpl_mbrtowc(wchar_t *pwc, const char *s, size_t n, mbstate_t *ps);
size_t rpl_wcrtomb(char *s, wchar_t wc, mbstate_t *ps);
wint_t rpl_btowc(int c);
int rpl_wctob(wint_t wc);
#undef mbsinit
#define mbsinit rpl_mbsinit
#undef mbrtowc
#define mbrtowc rpl_mbrtowc
#undef wcrtomb
#define wcrtomb rpl_wcrtomb
#undef btowc
#define btowc rpl_btowc
#undef wctob
#define wctob rpl_wctob
#endif

#ifndef UCHAR_WIDTH
#define UCHAR_WIDTH CHAR_BIT
#endif
#ifndef UINTPTR_WIDTH
#define UINTPTR_WIDTH ((int)(sizeof(uintptr_t) * CHAR_BIT))
#endif
#ifndef SSIZE_MAX
#define SSIZE_MAX PTRDIFF_MAX
#endif
#ifndef __dead2
#define __dead2
#endif

#ifndef _GL_ATTRIBUTE_SPEC_PRINTF_STANDARD
#define _GL_ATTRIBUTE_SPEC_PRINTF_STANDARD __printf__
#endif
#ifndef _GL_ATTRIBUTE_SPEC_PRINTF_SYSTEM
#define _GL_ATTRIBUTE_SPEC_PRINTF_SYSTEM __printf__
#endif
#ifndef _GL_ATTRIBUTE_FORMAT_PRINTF_STANDARD
#define _GL_ATTRIBUTE_FORMAT_PRINTF_STANDARD(fmt, first)
#endif
#ifndef _GL_ATTRIBUTE_FORMAT_PRINTF_SYSTEM
#define _GL_ATTRIBUTE_FORMAT_PRINTF_SYSTEM(fmt, first)
#endif
#ifndef _GL_ARG_NONNULL
#define _GL_ARG_NONNULL(params)
#endif
#ifndef gl_unreachable
#define gl_unreachable() abort()
#endif
#ifndef unreachable
#define unreachable() abort()
#endif
#ifndef _GL_DT_NOTDIR
#define _GL_DT_NOTDIR 0x100
#endif
#ifndef IFTODT
#define IFTODT(mode) (S_ISDIR(mode) ? 4 : 8)
#endif

#if defined(_MSC_VER) || defined(__WATCOMC__)
#define _SED_STATIC_INLINE static __inline
#elif defined(__GNUC__) || defined(__clang__)
#define _SED_STATIC_INLINE static inline __attribute__((__unused__))
#else
#define _SED_STATIC_INLINE static
#endif

#ifndef GNULIB_defined_mbszero
_SED_STATIC_INLINE void mbszero(mbstate_t *ps) {
  memset(ps, 0, sizeof(mbstate_t));
}
#define GNULIB_defined_mbszero 1
#endif

_SED_STATIC_INLINE bool memeq(void const *s1, void const *s2, size_t n) {
  return memcmp(s1, s2, n) == 0;
}

_SED_STATIC_INLINE bool streq(char const *s1, char const *s2) {
  return strcmp(s1, s2) == 0;
}

#ifndef strnul
#define strnul(s) ((s) + strlen(s))
#endif

void *mempcpy(void *dest, const void *src, size_t n);
void *memrchr(const void *s, int c, size_t n);
void *rawmemchr(const void *s, int c);
int strverscmp(const char *s1, const char *s2);
const char *getprogname(void);

#include <setlocale_null.h>

int posix_rename(const char *oldpath, const char *newpath);
int posix_mkostemp(char *tmpl, int flags);
int awm_fwriting(FILE *stream);

#if defined(__WATCOMC__)
#include <io.h>
#include <unistd.h>
#ifndef _osmajor
_WCRTDATA extern unsigned char _WCDATA _osmajor;
#endif
#if defined(_SFERR) && !defined(_IOERR)
#define _IOERR _SFERR
#endif
#define HAVE___FWRITING 1
#define __fwriting(stream) awm_fwriting((stream))
int sed_watcom_rename(const char *oldpath, const char *newpath);
int sed_watcom_mkostemp(char *tmpl, int flags);
FILE *sed_watcom_popen(const char *cmd, const char *type);
int sed_watcom_pclose(FILE *fp);
FILE *sed_watcom_claim_mkstemp_fp(int fd, const char *mode);
_SED_STATIC_INLINE FILE *_sed_watcom_fdopen(int fd, const char *mode) {
  FILE *claimed = sed_watcom_claim_mkstemp_fp(fd, mode);
  if (claimed != NULL) {
    return claimed;
  }
  return posix_fdopen((intptr_t)fd, mode);
}
#undef rename
#define rename(oldpath, newpath) sed_watcom_rename((oldpath), (newpath))
#undef mkostemp
#define mkostemp(tmpl, flags) sed_watcom_mkostemp((tmpl), (flags))
#undef fdopen
#define fdopen(fd, mode) _sed_watcom_fdopen((fd), (mode))
#undef popen
#define popen(cmd, type) sed_watcom_popen((cmd), (type))
#undef pclose
#define pclose(fp) sed_watcom_pclose((fp))
#ifndef SED_TESTABLE_BUILD
extern const char *program_name;
static char _sed_dos_argv0[] = ${_SED_GH_DQ}sed${_SED_GH_DQ};
#define initialize_main(ac, av)                                                \
  do {                                                                         \
    if (_osmajor < 3 || *(av) == NULL || (*(av))[0] == NULL ||                 \
        (unsigned char)(*(av))[0][0] <= 32U ||                                 \
        (unsigned char)(*(av))[0][0] >= 127U) {                                \
      if (*(av) != NULL) {                                                     \
        (*(av))[0] = _sed_dos_argv0;                                           \
      }                                                                        \
      program_name = _sed_dos_argv0;                                           \
    }                                                                          \
  } while (0)
#endif
#elif defined(_WIN32)
#undef rename
#define rename(oldpath, newpath) posix_rename((oldpath), (newpath))
#ifndef mkostemp
#define mkostemp(tmpl, flags) posix_mkostemp((tmpl), (flags))
#endif
#ifndef popen
#define popen _popen
#endif
#ifndef pclose
#define pclose _pclose
#endif
#endif

void *rpl_reallocarray(void *ptr, size_t nmemb, size_t size);
#undef reallocarray
#define reallocarray rpl_reallocarray

#if defined(_WIN32) || defined(__WATCOMC__)
ssize_t rpl_getdelim(char **lineptr, size_t *n, int delimiter, FILE *stream);
int rpl_strverscmp(const char *s1, const char *s2);
#undef getdelim
#define getdelim rpl_getdelim
#undef strverscmp
#define strverscmp rpl_strverscmp
#endif

#ifdef SED_TESTABLE_BUILD
#include <sed_test_hooks.h>
#ifdef lint
#define finish_program _sed_real_finish_program
#ifdef SED_RST_C
static int _sed_obs_live = 0;
#undef obstack_init
#define obstack_init(h) (SED_RST_C(), (_sed_obs_live = 1), obstack_begin((h), 0))
#undef obstack_free
#define obstack_free(h, o)                                                     \
  do {                                                                         \
    if (_sed_obs_live) {                                                       \
      _sed_obs_live = 0;                                                       \
      __obstack_free((h), (o));                                                \
    }                                                                          \
  } while (0)
#endif
#endif
#endif

#endif /* SED_WINDOWS_CONFIG_POST_H */
")
    _sed_write_if_different("${_ARG_OUT_DIR}/sed_config_post.h" "${_cfg_post}")

    set(_ac_defines
        "STDC_HEADERS=1"
        "AVOID_ANY_THREADS=1"
        "GNULIB_NO_VLA=1"
        "GNULIB_XALLOC=1"
        "GNULIB_XALLOC_DIE=1"
        "GNULIB_MKOSTEMP=1"
        "GNULIB_MBRTOC32_REGULAR=1"
        "GNULIB_REALLOCARRAY=1"
        "_REGEX_INCLUDE_LIMITS_H=1"
        "_REGEX_LARGE_OFFSETS=1"
        "SETLOCALE_NULL_ALL_MTSAFE=1"
        "SETLOCALE_NULL_ONE_MTSAFE=1"
        "HAVE_ALLOCA=1"
        "HAVE_ALLOCA_H=1"
        "HAVE_ERRNO_H=1"
        "HAVE_GETCWD=1"
        "HAVE_GETOPT_H=1"
        "HAVE_INTTYPES_H=1"
        "HAVE_ISASCII=1"
        "HAVE_ISATTY=1"
        "HAVE_ISBLANK=1"
        "HAVE_ISWBLANK=1"
        "HAVE_ISWCNTRL=1"
        "HAVE_ISWCTYPE=1"
        "HAVE_LIMITS_H=1"
        "HAVE_LOCALE_H=1"
        "HAVE_MALLOC_POSIX=1"
        "HAVE_MALLOC_PTRDIFF=1"
        "HAVE_REALLOC_POSIX=1"
        "HAVE_FREE_POSIX=1"
        "HAVE_MBRTOWC=1"
        "HAVE_MBSINIT=1"
        "HAVE_MBTOWC=1"
        "HAVE_MKOSTEMP=1"
        "HAVE_POPEN=1"
        "HAVE_SETLOCALE=1"
        "HAVE_STDBOOL_H=1"
        "HAVE_STDDEF_H=1"
        "HAVE_STDINT_H=1"
        "HAVE_STDIO_H=1"
        "HAVE_STDLIB_H=1"
        "HAVE_STRING_H=1"
        "HAVE_STRTOLL=1"
        "HAVE_STRTOUL=1"
        "HAVE_SYS_STAT_H=1"
        "HAVE_SYS_TYPES_H=1"
        "HAVE_TIME_H=1"
        "HAVE_UNISTD_H=1"
        "HAVE_WCHAR_H=1"
        "HAVE_WCRTOMB=1"
        "HAVE_WCTOB=1"
        "HAVE_WCTOMB=1"
        "HAVE_WCTYPE_H=1"
        "HAVE_WINT_T=1"
        "HAVE_DECL_STRDUP=1"
        "HAVE_DECL_STRTOLL=1"
        "HAVE_DECL_STRTOIMAX=1"
        "HAVE_DECL_ISBLANK=1"
        "re_compile_fastmap=rpl_re_compile_fastmap"
        "re_compile_pattern=rpl_re_compile_pattern"
        "re_match=rpl_re_match"
        "re_match_2=rpl_re_match_2"
        "re_search=rpl_re_search"
        "re_search_2=rpl_re_search_2"
        "re_set_registers=rpl_re_set_registers"
        "re_set_syntax=rpl_re_set_syntax"
        "re_syntax_options=rpl_re_syntax_options"
        "regcomp=rpl_regcomp"
        "regerror=rpl_regerror"
        "regexec=rpl_regexec"
        "regfree=rpl_regfree"
    )

    if(NOT _ARG_NO_HOST_GETPROGNAME)
        list(APPEND _ac_defines "HAVE_GETPROGNAME=1")
    else()
        list(APPEND _ac_defines
            "HAVE_DECL_PROGRAM_INVOCATION_NAME=1"
            "HAVE_DECL_PROGRAM_INVOCATION_SHORT_NAME=1"
        )
    endif()

    if(_ARG_HAVE_FWRITING)
        list(APPEND _ac_defines "HAVE_STDIO_EXT_H=1" "HAVE___FWRITING=1")
    endif()

    if(_ARG_TARGET_DOS)
        list(APPEND _ac_defines
            "HAVE_FOPEN_RT=1"
            "RENAME_DEST_EXISTS_BUG=1"
            "HAVE_DECL_STRERROR_R=0"
        )
    elseif(_ARG_TARGET_WIN32)
        list(APPEND _ac_defines
            "HAVE_FOPEN_RT=1"
            "HAVE_CRTDEFS_H=1"
            "HAVE_WINSOCK2_H=1"
            "HAVE_SDKDDKVER_H=1"
            "HAVE_MSVC_INVALID_PARAMETER_HANDLER=1"
            "GNULIB_MSVC_NOTHROW=1"
            "RENAME_DEST_EXISTS_BUG=1"
            "HAVE_DECL_STRERROR_R=0"
        )
    else()
        list(APPEND _ac_defines
            "HAVE_LANGINFO_H=1"
            "HAVE_LANGINFO_CODESET=1"
            "HAVE_NL_LANGINFO=1"
            "HAVE_LSTAT=1"
            "HAVE_READLINK=1"
            "HAVE_SYMLINK=1"
            "HAVE_FCHMOD=1"
            "HAVE_REALPATH=1"
            "HAVE_DECL_GETDELIM=1"
            "HAVE_DECL_STRERROR_R=1"
            "HAVE_STRERROR_R=1"
        )
    endif()

    set(_ac_ver_args "")
    if(EXISTS "${_ARG_SED_DIR}/configure.ac")
        list(APPEND _ac_ver_args EXTRACT_AC_INIT "${_ARG_SED_DIR}/configure.ac")
    endif()
    if(EXISTS "${_ARG_SED_DIR}/.tarball-version")
        list(APPEND _ac_ver_args TARBALL_VERSION "${_ARG_SED_DIR}/.tarball-version")
    else()
        list(APPEND _ac_defines
            "PACKAGE=${_SED_GH_DQ}sed${_SED_GH_DQ}"
            "PACKAGE_NAME=${_SED_GH_DQ}GNU sed${_SED_GH_DQ}"
            "PACKAGE_TARNAME=${_SED_GH_DQ}sed${_SED_GH_DQ}"
            "PACKAGE_VERSION=${_SED_GH_DQ}${_sed_ver}${_SED_GH_DQ}"
            "PACKAGE_STRING=${_SED_GH_DQ}GNU sed ${_sed_ver}${_SED_GH_DQ}"
            "PACKAGE_BUGREPORT=${_SED_GH_DQ}bug-sed@gnu.org${_SED_GH_DQ}"
            "PACKAGE_URL=${_SED_GH_DQ}https://www.gnu.org/software/sed/${_SED_GH_DQ}"
            "VERSION=${_SED_GH_DQ}${_sed_ver}${_SED_GH_DQ}"
        )
    endif()

    auto_win_msvc_generate_autoconf_header(
        TEMPLATE "${_ARG_SED_DIR}/config_h.in"
        OUTPUT "${_ARG_OUT_DIR}/config.h"
        TARGET_PROFILE "${_cdd_profile}"
        CONFIG_GUARD "SED_WINDOWS_CONFIG_H_INCLUDED"
        ${_ac_ver_args}
        PREPEND_INCLUDES "${_SED_GH_DQ}sed_config_pre.h${_SED_GH_DQ}"
        APPEND_INCLUDES "${_SED_GH_DQ}sed_config_post.h${_SED_GH_DQ}"
        DEFINES ${_ac_defines}
    )

    # 3. Instantiate all Gnulib .in.h and Glibc .gl.h templates via cdd-c-transform
    _sed_write_if_different(
        "${_ARG_OUT_DIR}/sed_eloop_lint.h"
        "#ifdef SED_TESTABLE_BUILD${_SED_GH_NL}#undef lint${_SED_GH_NL}#endif${_SED_GH_NL}"
    )
    auto_win_msvc_instantiate_gnulib_headers(
        TEMPLATE "${_ARG_SED_DIR}/lib/eloop-threshold.h"
        OUTPUT "${_ARG_OUT_DIR}/eloop-threshold.h"
        TARGET_PROFILE "${_cdd_profile}"
        APPEND_INCLUDES "${_SED_GH_DQ}sed_eloop_lint.h${_SED_GH_DQ}"
        EXTRA_ARGS "--passes=gnulib"
    )

    set(_gl_plain_ins
        stdckdint.in.h
        stdcountof.in.h
        unitypes.in.h
        unicase.in.h
        unictype.in.h
        uninorm.in.h
    )
    set(_gl_plain_outs
        stdckdint.h
        stdcountof.h
        unitypes.h
        unicase.h
        unictype.h
        uninorm.h
    )
    foreach(_gl_in _gl_out IN ZIP_LISTS _gl_plain_ins _gl_plain_outs)
        auto_win_msvc_instantiate_gnulib_headers(
            TEMPLATE "${_ARG_SED_DIR}/lib/${_gl_in}"
            OUTPUT "${_ARG_OUT_DIR}/${_gl_out}"
            TARGET_PROFILE "${_cdd_profile}"
            GNULIB_DEFAULT_ZERO
            EXTRA_ARGS "--passes=gnulib"
        )
    endforeach()

    auto_win_msvc_instantiate_gnulib_headers(
        TEMPLATE "${_ARG_SED_DIR}/lib/obstack.in.h"
        OUTPUT "${_ARG_OUT_DIR}/obstack.h"
        TARGET_PROFILE "${_cdd_profile}"
        DEFINES "__GL_GNULIB_HEADER=1" "__GL_REPLACE_OBSTACK__=1"
        UNDEFS "__GL_SMALL_PTRDIFF_T__"
        EXTRA_ARGS "--passes=gnulib"
    )

    set(_gl_snip_ins
        error.in.h
        se-selinux.in.h
        se-label.in.h
    )
    set(_gl_snip_outs
        error.h
        selinux/selinux.h
        selinux/label.h
    )
    foreach(_gl_in _gl_out IN ZIP_LISTS _gl_snip_ins _gl_snip_outs)
        auto_win_msvc_instantiate_gnulib_headers(
            TEMPLATE "${_ARG_SED_DIR}/lib/${_gl_in}"
            OUTPUT "${_ARG_OUT_DIR}/${_gl_out}"
            TARGET_PROFILE "${_cdd_profile}"
            SNIPPET_DIR "${_ARG_SED_DIR}/lib"
            GNULIB_DEFAULT_ZERO
            EXTRA_ARGS "--passes=gnulib"
        )
    endforeach()

    _sed_write_if_different(
        "${_ARG_OUT_DIR}/sed_execute_reset.h"
"#if defined(SED_TESTABLE_BUILD) && defined(INITIAL_BUFFER_SIZE)
#undef lint
static bool replaced;
static struct output output_file;
static void release_append_queue(void);
void sed_testable_reset_execute(void);
void sed_testable_reset_execute(void) {
  replaced = false;
  output_file.missing_newline = 0;
  output_file.fp = NULL;
  release_append_queue();
}
#endif
"
    )
    auto_win_msvc_instantiate_gnulib_headers(
        TEMPLATE "${_ARG_SED_DIR}/lib/se-context.in.h"
        OUTPUT "${_ARG_OUT_DIR}/selinux/context.h"
        TARGET_PROFILE "${_cdd_profile}"
        SNIPPET_DIR "${_ARG_SED_DIR}/lib"
        GNULIB_DEFAULT_ZERO
        APPEND_INCLUDES "${_SED_GH_DQ}sed_execute_reset.h${_SED_GH_DQ}"
        EXTRA_ARGS "--passes=gnulib"
    )

    auto_win_msvc_instantiate_gnulib_headers(
        TEMPLATE "${_ARG_SED_DIR}/lib/uchar.in.h"
        OUTPUT "${_ARG_OUT_DIR}/uchar.h"
        TARGET_PROFILE "${_cdd_profile}"
        SNIPPET_DIR "${_ARG_SED_DIR}/lib"
        GNULIB_DEFAULT_ZERO
        SUBSTS
            "SMALL_WCHAR_T=${_small_wchar}"
            "REPLACE_MBRTOC32=1"
            "REPLACE_C32RTOMB=1"
            "GNULIB_BTOWC=1"
            "GNULIB_C32ISPRINT=1"
            "GNULIB_C32ISSPACE=1"
            "GNULIB_C32TOLOWER=1"
            "GNULIB_C32TOUPPER=1"
            "GNULIB_C32RTOMB=1"
            "GNULIB_C32TOB=1"
            "GNULIB_MBRTOC32=1"
            "GNULIB_WCTOB=1"
        EXTRA_ARGS "--passes=gnulib,c_lowering"
    )

    set(_gl_malloc_ins
        malloc/dynarray.h
        malloc/dynarray-skeleton.c
        malloc/scratch_buffer.h
    )
    set(_gl_malloc_outs
        malloc/dynarray.gl.h
        malloc/dynarray-skeleton.gl.h
        malloc/scratch_buffer.gl.h
    )
    foreach(_gl_in _gl_out IN ZIP_LISTS _gl_malloc_ins _gl_malloc_outs)
        auto_win_msvc_instantiate_gnulib_headers(
            TEMPLATE "${_ARG_SED_DIR}/lib/${_gl_in}"
            OUTPUT "${_ARG_OUT_DIR}/${_gl_out}"
            TARGET_PROFILE "${_cdd_profile}"
            GLIBC_TO_GNULIB
            EXTRA_ARGS "--passes=gnulib"
        )
    endforeach()

    if(_ARG_TARGET_DOS OR _ARG_TARGET_WIN32)
        auto_win_msvc_instantiate_gnulib_headers(
            TEMPLATE "${_ARG_SED_DIR}/lib/alloca.in.h"
            OUTPUT "${_ARG_OUT_DIR}/alloca.h"
            TARGET_PROFILE "${_cdd_profile}"
            GNULIB_DEFAULT_ZERO
            EXTRA_ARGS "--passes=gnulib"
        )
    endif()

    # 4. Generate strict C89 SHA-256 manifest of all upstream .c and .h files
    file(GLOB_RECURSE _up_files
        RELATIVE "${_ARG_SED_DIR}"
        "${_ARG_SED_DIR}/basicdefs.h"
        "${_ARG_SED_DIR}/sed/*.c"
        "${_ARG_SED_DIR}/sed/*.h"
        "${_ARG_SED_DIR}/lib/*.c"
        "${_ARG_SED_DIR}/lib/*.h"
    )
    list(SORT _up_files)

    set(_manifest_entries "")
    foreach(_rel IN LISTS _up_files)
        file(SHA256 "${_ARG_SED_DIR}/${_rel}" _sha)
        string(APPEND _manifest_entries
            "  { ${_SED_GH_DQ}${_rel}${_SED_GH_DQ}, ${_SED_GH_DQ}${_sha}${_SED_GH_DQ} },${_SED_GH_NL}"
        )
    endforeach()
    list(LENGTH _up_files _up_count)

    set(_manifest_h
"/**
 * @file upstream_manifest.h
 * @brief Deterministic SHA-256 immutability table for GNU sed ${_sed_ver}.
 */
#ifndef SED_UPSTREAM_MANIFEST_H
#define SED_UPSTREAM_MANIFEST_H

/** @brief Total count of tracked upstream .c and .h files. */
#define SED_UPSTREAM_FILE_COUNT ${_up_count}U

/** @brief Upstream source directory path resolved at configure time. */
#define SED_UPSTREAM_SOURCE_DIR ${_SED_GH_DQ}${_ARG_SED_DIR}${_SED_GH_DQ}

/** @brief Generated build header directory path resolved at configure time. */
#define SED_GENERATED_DIR ${_SED_GH_DQ}${_ARG_OUT_DIR}${_SED_GH_DQ}

/** @brief Entry mapping a relative upstream path to its SHA-256 hex digest. */
struct sed_upstream_sha256_entry {
  const char *rel_path;   /**< Path relative to SED_UPSTREAM_SOURCE_DIR. */
  const char *sha256_hex; /**< Lowercase 64-char SHA-256 digest. */
};

/** @brief Immutable manifest of every upstream .c and .h file. */
static const struct sed_upstream_sha256_entry g_sed_upstream_manifest[] = {
${_manifest_entries}  { (const char *)0, (const char *)0 }
};

#endif /* SED_UPSTREAM_MANIFEST_H */
")
    _sed_write_if_different("${_ARG_OUT_DIR}/upstream_manifest.h" "${_manifest_h}")
endfunction()

if(CMAKE_SCRIPT_MODE_FILE AND "${CMAKE_SCRIPT_MODE_FILE}" STREQUAL "${CMAKE_CURRENT_LIST_FILE}")
    if(DEFINED SED_DIR AND DEFINED OUT_DIR)
        set(_extra "")
        if(TARGET_DOS)
            list(APPEND _extra TARGET_DOS)
        endif()
        if(TARGET_WIN32)
            list(APPEND _extra TARGET_WIN32)
        endif()
        sed_generate_build_files(SED_DIR "${SED_DIR}" OUT_DIR "${OUT_DIR}" ${_extra})
    endif()
endif()
