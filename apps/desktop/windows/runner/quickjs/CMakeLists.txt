cmake_minimum_required(VERSION 3.14)
project(irisonic_qjs LANGUAGES C)

set(QUICKJS_NG_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../third_party/quickjs-ng")

add_library(irisonic_qjs SHARED
  "${CMAKE_CURRENT_SOURCE_DIR}/ir_qjs.c"
  "${CMAKE_CURRENT_SOURCE_DIR}/ir_qjs.h"
  "${QUICKJS_NG_DIR}/cutils.c"
  "${QUICKJS_NG_DIR}/dtoa.c"
  "${QUICKJS_NG_DIR}/libregexp.c"
  "${QUICKJS_NG_DIR}/libunicode.c"
  "${QUICKJS_NG_DIR}/quickjs.c"
)

set_target_properties(irisonic_qjs PROPERTIES
  C_STANDARD 11
  C_STANDARD_REQUIRED ON
  C_EXTENSIONS ON
  OUTPUT_NAME "irisonic_qjs"
)

target_include_directories(irisonic_qjs PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}"
  "${QUICKJS_NG_DIR}"
)

target_compile_definitions(irisonic_qjs PRIVATE
  IR_QJS_EXPORTS=1
  _GNU_SOURCE
  WIN32_LEAN_AND_MEAN
  _WIN32_WINNT=0x0601
)

if(MSVC)
  target_compile_options(irisonic_qjs PRIVATE
    /experimental:c11atomics
    /W3
    /wd4018
    /wd4061
    /wd4100
    /wd4200
    /wd4242
    /wd4244
    /wd4245
    /wd4267
    /wd4388
    /wd4389
    /wd4456
    /wd4457
    /wd4710
    /wd4711
    /wd4820
    /wd4996
    /wd5045
  )
endif()
