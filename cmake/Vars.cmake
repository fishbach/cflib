# Copyright (C) 2013-2026 Christian Fischbach <cf@cflib.de>
#
# This file is part of cflib.
#
# Licensed under the MIT License.

# set global vars where to find cflib ressources
file(REAL_PATH "${CMAKE_CURRENT_LIST_DIR}/.." CFLIB_DATA_DIR )
file(REAL_PATH "${CMAKE_CURRENT_LIST_DIR}"    CFLIB_CMAKE_DIR)
set(CFLIB_DATA_DIR  "${CFLIB_DATA_DIR}"  CACHE INTERNAL "" FORCE)
set(CFLIB_CMAKE_DIR "${CFLIB_CMAKE_DIR}" CACHE INTERNAL "" FORCE)

# search config, configure build options and compiler settings
macro(cf_project_config)
    include("${CFLIB_CMAKE_DIR}/ProjectConfig.cmake")
endmacro()
