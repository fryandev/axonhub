cmake_minimum_required(VERSION 3.5.0)
project(axonhub_native)

add_library(axonhub_native SHARED axonhub_native.cpp)
target_link_libraries(axonhub_native PUBLIC libace_napi.z.so)
