cmake_minimum_required(VERSION 3.18)
project(vitarca_llm_android LANGUAGES C CXX)

if(ANDROID_ABI STREQUAL "armeabi-v7a")
  set(VITARCA_LLM_STUB ON CACHE BOOL "" FORCE)
else()
  set(VITARCA_LLM_DYNAMIC_BACKENDS ON CACHE BOOL "" FORCE)
endif()

get_filename_component(VITARCA_LLM_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../native/llm" ABSOLUTE)
add_subdirectory("${VITARCA_LLM_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/vitarca_llm")

add_library(vitarca_llm_jni SHARED vitarca_llm_jni.cpp)
target_link_libraries(vitarca_llm_jni PRIVATE vitarca_llm)
target_compile_options(vitarca_llm_jni PRIVATE -fno-exceptions -fno-rtti)
target_link_options(vitarca_llm_jni PRIVATE -Wl,--gc-sections -Wl,--exclude-libs,ALL)
