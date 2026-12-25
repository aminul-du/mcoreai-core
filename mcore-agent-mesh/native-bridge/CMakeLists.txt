cmake_minimum_required(VERSION 3.22)
project(executorch_jni LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 17)

find_package(JNI)
add_library(executorch_jni SHARED executorch_jni.cpp)
if(JNI_FOUND)
    target_include_directories(executorch_jni PRIVATE ${JNI_INCLUDE_DIRS})
endif()
