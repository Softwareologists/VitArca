cmake_minimum_required(VERSION 3.18)
project(phr_llm_android LANGUAGES C CXX)

if(ANDROID_ABI STREQUAL "armeabi-v7a")
  set(PHR_LLM_STUB ON CACHE BOOL "" FORCE)
else()
  set(PHR_LLM_DYNAMIC_BACKENDS ON CACHE BOOL "" FORCE)
endif()

get_filename_component(PHR_LLM_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../native/llm" ABSOLUTE)
add_subdirectory("${PHR_LLM_DIR}" "${CMAKE_CURRENT_BINARY_DIR}/phr_llm")

add_library(phr_llm_jni SHARED phr_llm_jni.cpp)
target_link_libraries(phr_llm_jni PRIVATE phr_llm)
target_compile_options(phr_llm_jni PRIVATE -fno-exceptions -fno-rtti)
target_link_options(phr_llm_jni PRIVATE -Wl,--gc-sections -Wl,--exclude-libs,ALL)
