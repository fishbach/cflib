# Copyright (C) 2013-2026 Christian Fischbach <cf@cflib.de>
#
# This file is part of cflib.
#
# Licensed under the MIT License.

# library
function(cf_lib lib)
    cmake_parse_arguments(ARG "ENABLE_EXCEPTIONS;ENABLE_SER" "PCH" "PUBLIC;PRIVATE;DIRS;RESOURCES;OTHER_FILES;DAO;REMOTE_APIS" ${ARGN})
    if(ARG_REMOTE_APIS)
        set(ARG_ENABLE_SER TRUE)
    endif()

    # remember target
    if(lib MATCHES "^cflib_")
        set_property(GLOBAL APPEND PROPERTY CFLIB_LIB_TARGETS ${lib})
    endif()

    # sources, libs and general config
    cf_find_sources(sources . ${ARG_DIRS} OTHER_FILES ${ARG_OTHER_FILES})
    if(CFLIB_ONLY_GENERATORS)
        add_library(${lib} EXCLUDE_FROM_ALL ${sources})
    else()
        add_library(${lib} ${sources})
    endif()
    cf_configure_target(${lib} ${ARG_ENABLE_EXCEPTIONS} "${ARG_PCH}" ${ARG_ENABLE_SER} FALSE ${ARG_RESOURCES})
    target_include_directories(${lib} PUBLIC "$<BUILD_INTERFACE:${PROJECT_SOURCE_DIR}>")
    target_link_libraries(${lib} PUBLIC ${ARG_PUBLIC} PRIVATE ${ARG_PRIVATE})

    # ARG_DAO and ARG_REMOTE_APIS
    string(REGEX REPLACE "lib$" "" api_name ${lib})
    cf_handle_args_dao_remote_apis(${lib} ${api_name})
endfunction()

# application
function(cf_app app)
    cmake_parse_arguments(ARG "ENABLE_EXCEPTIONS;ENABLE_SER;CF_GENERATOR" "PCH" "DIRS;RESOURCES;OTHER_FILES;DAO;REMOTE_APIS" ${ARGN})
    if(ARG_REMOTE_APIS)
        set(ARG_ENABLE_SER TRUE)
    endif()

    # use compiled generators (cross compile)
    if(ARG_CF_GENERATOR)
        set_property(GLOBAL APPEND PROPERTY CFLIB_GENERATOR_TARGETS ${app})
        if(CFLIB_USE_GENERATORS_FROM_PATH)
            find_program(generator_path NAMES ${app} REQUIRED)
            add_executable(${app} IMPORTED GLOBAL)
            set_property(TARGET ${app} PROPERTY IMPORTED_LOCATION "${generator_path}")
            unset(generator_path CACHE)
            return()
        endif()
    endif()

    # sources, libs and general config
    cf_find_sources(sources . ${ARG_DIRS} OTHER_FILES ${ARG_OTHER_FILES})
    if(CFLIB_ONLY_GENERATORS AND NOT ARG_CF_GENERATOR)
        add_executable(${app} EXCLUDE_FROM_ALL ${sources})
    else()
        add_executable(${app} ${sources})
    endif()
    cf_configure_target(${app} ${ARG_ENABLE_EXCEPTIONS} "${ARG_PCH}" ${ARG_ENABLE_SER} FALSE ${ARG_RESOURCES})
    target_include_directories(${app} PRIVATE .)
    if(ARG_CF_GENERATOR)
        set_target_properties(${app} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/generators")
    else()
        set_target_properties(${app} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${PROJECT_SOURCE_DIR}/bin")
    endif()
    target_link_libraries(${app} PRIVATE ${ARG_UNPARSED_ARGUMENTS})

    # ARG_DAO and ARG_REMOTE_APIS
    cf_handle_args_dao_remote_apis(${app} ${app})

    # strip release builds and split debug info
    if(NOT APPLE)
        add_custom_command(TARGET "${app}" POST_BUILD
            COMMAND $<$<CONFIG:Release>:${CMAKE_STRIP}>           ARGS --strip-all $<TARGET_FILE:${app}>
            COMMAND $<$<CONFIG:RelWithDebInfo>:${CMAKE_OBJCOPY}>  ARGS --only-keep-debug $<TARGET_FILE:${app}> $<TARGET_FILE:${app}>.debug
            COMMAND $<$<CONFIG:RelWithDebInfo>:${CMAKE_STRIP}>    ARGS -g $<TARGET_FILE:${app}>
            COMMAND $<$<CONFIG:RelWithDebInfo>:${CMAKE_OBJCOPY}>  ARGS --add-gnu-debuglink=$<TARGET_FILE:${app}>.debug $<TARGET_FILE:${app}>
        )
    endif()
endfunction()

# test
function(cf_test test lib)
    cmake_parse_arguments(ARG "ENABLE_SER;NO_DISCOVER" "PCH" "DIRS;RESOURCES;PROPERTIES" ${ARGN})

    # for tests that only test headers
    if(lib STREQUAL "-")
        unset(lib)
    endif()

    # sources, libs and general config
    cf_find_sources(sources . ${ARG_DIRS})
    add_executable(${test} ${sources})
    cf_configure_target(${test} TRUE "${ARG_PCH}" ${ARG_ENABLE_SER} TRUE ${ARG_RESOURCES})
    target_link_libraries(${test} PRIVATE ${lib} cflib_testmain)

    # register for ctest
    if(ARG_NO_DISCOVER)
        add_test(NAME ${test} COMMAND ${test})
        if(ARG_PROPERTIES)
            set_tests_properties(${test} PROPERTIES ${ARG_PROPERTIES})
        endif()
    else()
        doctest_discover_tests(${test}
            ADD_LABELS 1
            PROPERTIES ${ARG_PROPERTIES}
        )
    endif()
endfunction()

# configure target
function(cf_configure_target target enable_exceptions pch enable_ser is_test)
    # exceptions
    if(NOT enable_exceptions)
        if(MSVC)
            target_compile_options(${target} PRIVATE /EHs- /D_HAS_EXCEPTIONS=0)
        else()
            target_compile_options(${target} PRIVATE -fno-exceptions)
        endif()
    endif()

    # PCH
    if(ENABLE_PCH AND NOT "${target}" STREQUAL "cflib_base")
        if(pch)
            target_precompile_headers(${target} PRIVATE ${pch})
        elseif(is_test)
            target_precompile_headers(${target} REUSE_FROM cflib_testmain)
        else()
            get_target_property(cflib_base_is_imported cflib_base IMPORTED)
            if(NOT cflib_base_is_imported)
                target_precompile_headers(${target} REUSE_FROM cflib_base)
            endif()
        endif()
    endif()

    # autogenerated serialization
    if(enable_ser)
        # get header files
        get_target_property(headers ${target} SOURCES)
        list(FILTER headers INCLUDE REGEX "\.h$")

        # filter by containing of SERIALIZE_CLASS
        set(DAO_HEADERS)
        set(RMI_SERVICE_HEADERS)
        foreach(header ${headers})
            file(STRINGS "${header}" lines REGEX "SERIALIZE_CLASS|^[ \t]*CFPerm[ \t]+")
            if(NOT lines)
                list(REMOVE_ITEM headers "${header}")
                continue()
            endif()

            # change path relative to include dir
            cmake_path(APPEND CMAKE_CURRENT_SOURCE_DIR "${header}" OUTPUT_VARIABLE header_with_path)
            cmake_path(RELATIVE_PATH header_with_path BASE_DIRECTORY "${PROJECT_SOURCE_DIR}")

            # get output filename (dir/header.h -> target_autogen/dir/header_ser.cpp)
            set(rel_dir "${CMAKE_CURRENT_BINARY_DIR}/${target}_autogen")
            get_filename_component(dir "${header}" DIRECTORY)
            if(dir)
                set(rel_dir "${rel_dir}/${dir}")
            endif()
            get_filename_component(source "${header}" NAME_WLE)
            set(source "${rel_dir}/${source}_ser.cpp")

            # add generation step for DAO and service implementation
            add_custom_command(
                OUTPUT "${source}"
                WORKING_DIRECTORY "${PROJECT_SOURCE_DIR}"
                COMMAND ${CMAKE_COMMAND} -E make_directory "${rel_dir}"
                COMMAND cflib_ser serialize "${header_with_path}" "${source}"
                DEPENDS cflib_ser "${header}"
                VERBATIM
            )
            target_sources(${target} PRIVATE "${source}")

            # collect headers for remote API
            file(STRINGS "${header}" lines REGEX "RMIService")
            if(lines)
                list(APPEND RMI_SERVICE_HEADERS "${header_with_path}")
            else()
                list(APPEND DAO_HEADERS "${header_with_path}")
            endif()
        endforeach()

        # save remote API headers to the target
        if(DAO_HEADERS)
            set_target_properties(${target} PROPERTIES DAO_HEADERS "${DAO_HEADERS}")
            set_property(TARGET ${target} APPEND PROPERTY EXPORT_PROPERTIES DAO_HEADERS)
        endif()
        if(RMI_SERVICE_HEADERS)
            set_target_properties(${target} PROPERTIES RMI_SERVICE_HEADERS "${RMI_SERVICE_HEADERS}")
            set_property(TARGET ${target} APPEND PROPERTY EXPORT_PROPERTIES RMI_SERVICE_HEADERS)
        endif()
    endif()

    # resources
    if(ARGN)
        add_library(${target}_resources OBJECT)
        target_link_libraries(${target}_resources PRIVATE cflib_base)
        target_link_libraries(${target} PUBLIC ${target}_resources)
        foreach(resource ${ARGN})
            # get output filename (dir/resource.bin -> target_autogen/dir/resource.bin_rc.cpp)
            set(rel_dir "${CMAKE_CURRENT_BINARY_DIR}/${target}_autogen")
            get_filename_component(dir "${resource}" DIRECTORY)
            if(dir)
                set(rel_dir "${rel_dir}/${dir}")
            endif()
            set(source "${rel_dir}/${resource}_rc.cpp")

            # add generation step
            add_custom_command(
                OUTPUT "${source}"
                WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
                COMMAND ${CMAKE_COMMAND} -E make_directory "${rel_dir}"
                COMMAND cflib_bin2src "${resource}" "${source}"
                DEPENDS cflib_bin2src "${resource}"
                VERBATIM
            )
            target_sources(${target}_resources PUBLIC "${source}")
        endforeach()
    endif()
endfunction()

# API generation
function(cf_handle_args_dao_remote_apis link_target api_name)
    # allow to overwrite API name
    set(found_APINAME FALSE)
    foreach(part IN LISTS ARG_REMOTE_APIS)
        if(part STREQUAL "APINAME")
            set(found_APINAME TRUE)
        elseif(found_APINAME)
            set(api_name ${part})
            break()
        endif()
    endforeach()

    # dao as lib
    if(ARG_DAO)
        cf_find_sources(sources ${ARG_DAO})
        if(CFLIB_ONLY_GENERATORS)
            add_library(${api_name}_dao EXCLUDE_FROM_ALL ${sources})
        else()
            add_library(${api_name}_dao ${sources})
        endif()
        cf_configure_target(${api_name}_dao FALSE "" TRUE FALSE)
        target_include_directories(${api_name}_dao PUBLIC "$<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}>")
        target_link_libraries(${api_name}_dao PUBLIC cflib_dao cflib_serialize)
        target_link_libraries(${link_target} PUBLIC ${api_name}_dao)
    endif()

    # remote APIs
    if(NOT ARG_REMOTE_APIS)
        return()
    endif()

    # parse DEST from parameters
    set(REMOTE_DIR)
    set(REMOTE_APIS)
    set(RMI_SERVICE_TARGETS)
    set(found_APINAME FALSE)
    set(found_DEST    FALSE)
    set(found_FOR     FALSE)
    foreach(part IN LISTS ARG_REMOTE_APIS)
        # APINAME <name>
        if(part STREQUAL "APINAME")
            set(found_APINAME TRUE)
            continue()
        endif()

        # DEST <destination>
        if(part STREQUAL "DEST")
            set(found_FOR FALSE)
            set(found_DEST TRUE)
            if(REMOTE_APIS)
                cf_generate_api()
                set(REMOTE_APIS)
                set(RMI_SERVICE_TARGETS)
            endif()
            continue()
        endif()

        # FOR <target 1> <target 2> ...
        # If not given, current target is used.
        if(part STREQUAL "FOR")
            set(found_FOR TRUE)
            continue()
        endif()

        # TYPES <type 1> <type 2> ...
        # If FOR is used, you must use TYPES to separate from FOR.
        # (see: apiexporter -h)
        if(part STREQUAL "TYPES")
            set(found_FOR FALSE)
            continue()
        endif()

        # values
        if(found_APINAME)
            set(found_APINAME FALSE)
        elseif(found_DEST)
            set(found_DEST FALSE)
            set(REMOTE_DIR "${part}")
        elseif(found_FOR)
            list(APPEND RMI_SERVICE_TARGETS ${part})
        else()
            list(APPEND REMOTE_APIS ${part})
        endif()
    endforeach()
    if(REMOTE_APIS)
        cf_generate_api()
    endif()
endfunction()

function(cf_generate_api)
    if(NOT REMOTE_DIR)
        message(FATAL_ERROR "No destination for REMOTE_APIS specified.")
    endif()

    # If no FOR ... is given, use current target.
    if(NOT RMI_SERVICE_TARGETS)
        set(RMI_SERVICE_TARGETS ${link_target})
    endif()

    # collect all api headers with absolute path
    set(API_HEADERS)
    foreach(target IN LISTS RMI_SERVICE_TARGETS)
        # add RMI_SERVICE_HEADERS to API_HEADERS
        get_target_property(RMI_SERVICE_HEADERS ${target} RMI_SERVICE_HEADERS)
        if(RMI_SERVICE_HEADERS STREQUAL "RMI_SERVICE_HEADERS-NOTFOUND")
            message(FATAL_ERROR "No API headers for target ${target} found.")
        endif()
        cf_get_include_dir(${target} inc_dir)
        foreach(header IN LISTS RMI_SERVICE_HEADERS)
            cmake_path(APPEND inc_dir "${header}" OUTPUT_VARIABLE header)
            file(REAL_PATH "${header}" header)
            list(APPEND API_HEADERS "${header}")
        endforeach()

        # add dependant DAO_HEADERS to API_HEADERS
        cf_get_dependent_targets(${target} DEP_TARGETS)
        foreach(dep_target IN LISTS DEP_TARGETS)
            get_target_property(DAO_HEADERS ${dep_target} DAO_HEADERS)
            if(NOT DAO_HEADERS STREQUAL "DAO_HEADERS-NOTFOUND")
                cf_get_include_dir(${dep_target} inc_dir)
                foreach(header IN LISTS DAO_HEADERS)
                    cmake_path(APPEND inc_dir "${header}" OUTPUT_VARIABLE header)
                    file(REAL_PATH "${header}" header)
                    list(APPEND API_HEADERS "${header}")
                endforeach()
            endif()
        endforeach()
    endforeach()
    list(SORT              API_HEADERS)
    list(REMOVE_DUPLICATES API_HEADERS)

    # set REMOTE_ABS_DIR
    cmake_path(APPEND CMAKE_CURRENT_SOURCE_DIR "${REMOTE_DIR}" OUTPUT_VARIABLE REMOTE_ABS_DIR)

    # version.md will always be generated
    set(output)
    cmake_path(APPEND REMOTE_ABS_DIR version.md OUTPUT_VARIABLE version_full_path)
    list(APPEND output "${version_full_path}")

    if(cpp IN_LIST REMOTE_APIS)
        # new lib <target>_services with alias <target>::services
        if(CFLIB_ONLY_GENERATORS)
            add_library(${api_name}_services EXCLUDE_FROM_ALL)
        else()
            add_library(${api_name}_services)
        endif()
        add_library(${api_name}::services ALIAS ${api_name}_services)
        target_include_directories(${api_name}_services PUBLIC "$<BUILD_INTERFACE:${REMOTE_ABS_DIR}/cpp>")
        target_link_libraries(${api_name}_services PUBLIC cflib_net)
        if(ARG_DAO)
            target_link_libraries(${api_name}_services PUBLIC ${api_name}_dao)
        endif()

        # add cpp output files
        foreach(target ${RMI_SERVICE_TARGETS})
            get_target_property(RMI_SERVICE_HEADERS ${target} RMI_SERVICE_HEADERS)
            foreach(header ${RMI_SERVICE_HEADERS})
                # remove .h
                get_filename_component(dir  "${header}" DIRECTORY)
                get_filename_component(file "${header}" NAME_WLE )
                set(file "${dir}/${file}")

                list(APPEND output
                    "${REMOTE_ABS_DIR}/cpp/remote/${file}.h"
                    "${REMOTE_ABS_DIR}/cpp/remote/${file}.cpp"
                )
                target_sources(${api_name}_services
                    PUBLIC FILE_SET HEADERS
                        BASE_DIRS "${REMOTE_DIR}/cpp"
                        FILES
                            "${REMOTE_DIR}/cpp/remote/${file}.h"
                    PRIVATE
                        "${REMOTE_DIR}/cpp/remote/${file}.cpp"
                )
            endforeach()
        endforeach()
    else()
        # dummy target e.g. for javascript generation
        string(MAKE_C_IDENTIFIER "${api_name}_${REMOTE_DIR}_api" target)
        if(CFLIB_ONLY_GENERATORS)
            add_custom_target(${target} EXCLUDE_FROM_ALL DEPENDS ${output})
        else()
            add_custom_target(${target} ALL DEPENDS ${output})
        endif()
    endif()

    # format type parameters
    set(output_types)
    foreach(type ${REMOTE_APIS})
        list(APPEND output_types -t ${type})
    endforeach()

    # git hash
    cf_git_version(GIT_HASH)
    if(NOT "${GIT_HASH}" STREQUAL "")
        set(GIT_HASH --git ${GIT_HASH})
    endif()

    # command
    add_custom_command(
        OUTPUT ${output}
        COMMAND cflib_apiexporter --dest "${REMOTE_ABS_DIR}" --rdir "${CFLIB_DATA_DIR}" ${GIT_HASH} --name ${api_name} ${output_types} ${API_HEADERS}
        DEPENDS cflib_apiexporter ${API_HEADERS}
        VERBATIM
    )
endfunction()
