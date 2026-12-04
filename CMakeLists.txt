# Copyright (C) 2013-2026 Christian Fischbach <cf@cflib.de>
#
# This file is part of cflib.
#
# Licensed under the MIT License.

cmake_minimum_required(VERSION 3.28)

project(
    cflib
    VERSION 0.9.1
    LANGUAGES C CXX
)

# search config, configure build options and compiler settings
include("cmake/ProjectConfig.cmake")

# options
option(CFLIB_BUILD_BENCH     "activate build for benchmarks" ${PROJECT_IS_TOP_LEVEL})
option(CFLIB_BUILD_EXAMPLES  "activate build for examples"   ${PROJECT_IS_TOP_LEVEL})
option(CFLIB_ONLY_GENERATORS "only generators are build"     OFF                    )
if(CFLIB_ONLY_GENERATORS)
    set(ENABLE_PSQL          OFF)
    set(ENABLE_SQLITE        OFF)
    set(CFLIB_BUILD_TESTS    OFF)
    set(CFLIB_BUILD_BENCH    OFF)
    set(CFLIB_BUILD_EXAMPLES OFF)
endif()

# cmake modules
include(cmake/DependencyConfig.cmake)
include(cmake/Build.cmake)
include(cmake/Util.cmake)
include(cmake/Vars.cmake)

# the meat
add_subdirectory(cflib)
cf_add_other(cflib_files
    .gitignore
    COPYING
    MODULES
    README.md
    js/*
)

# examples
if(CFLIB_BUILD_EXAMPLES)
    add_subdirectory(examples)
endif()

# install
if(PROJECT_IS_TOP_LEVEL)
    include(cmake/Install.cmake)
endif()
