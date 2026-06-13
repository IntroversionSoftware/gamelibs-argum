#  Copyright 2022 Eugene Gershnik
#
#  Use of this source code is governed by a BSD-style
#  license that can be found in the LICENSE file or at
#  https://github.com/gershnik/argum/blob/master/LICENSE
#

include(FetchContent)

FetchContent_Declare(doctest
    URL  https://raw.githubusercontent.com/doctest/doctest/v2.5.2/doctest/doctest.h
    DOWNLOAD_NO_EXTRACT TRUE
    SOURCE_DIR downloaded/doctest
)

FetchContent_MakeAvailable(doctest)


function(configure_test name)

    if (NOT DEFINED CMAKE_CXX_STANDARD)
        set_property(TARGET ${name} PROPERTY CXX_STANDARD 20)
        set_property(TARGET ${name} PROPERTY CXX_STANDARD_REQUIRED ON)
    endif()
    set_property(TARGET ${name} PROPERTY CXX_VISIBILITY_PRESET hidden)
    set_property(TARGET ${name} PROPERTY VISIBILITY_INLINES_HIDDEN ON)
    set_property(TARGET ${name} PROPERTY POSITION_INDEPENDENT_CODE ON)

    target_link_libraries(${name}
        PRIVATE
            argum

            $<$<PLATFORM_ID:Android>:log>
    )

    target_compile_options(${name} 
        PRIVATE
            $<$<CXX_COMPILER_ID:AppleClang>:-Wall -Wextra -Wpedantic 
                -Wno-gnu-zero-variadic-macro-arguments #Clang bug - this is not an issue in C++20
            > 
            $<$<CXX_COMPILER_ID:AppleClang>:-fprofile-instr-generate -fcoverage-mapping>
            
            $<$<CXX_COMPILER_ID:GNU>:-Wall -Wextra -Wpedantic
                -Wno-unknown-pragmas  #the whole point of pragmas it to be potentially unknown!
            >
            $<$<CXX_COMPILER_ID:MSVC>:/utf-8
                /wd5285 #cannot declare a specialization for 'std::tuple' (in doctest)
            >
    )

    if ("${CMAKE_CXX_COMPILER_FRONTEND_VARIANT}" STREQUAL "MSVC")
        target_compile_options(${name}
        PRIVATE
            $<$<CXX_COMPILER_ID:Clang>:/W4;/WX>
        )
    else()
        target_compile_options(${name}
        PRIVATE
            $<$<CXX_COMPILER_ID:Clang>:-Wall;-Wextra;-pedantic>
        )
    endif()

    target_link_options(${name}
    PRIVATE
        $<$<CXX_COMPILER_ID:AppleClang>:-fprofile-instr-generate -fcoverage-mapping>
)


    target_include_directories(${name} 
    PRIVATE
        ${CMAKE_CURRENT_BINARY_DIR}/downloaded
    )

    target_sources(${name} 
        PRIVATE
            test/test.cpp
            test/test-common.h
            test/test-expected.cpp
            test/test-formatting.cpp
            test/test-validators.cpp
            test/test-partitioner.cpp
            test/test-command-line.cpp
            test/test-tokenizer.cpp
            test/parser-common.h
            test/test-parser-options.cpp
            test/test-parser-positionals.cpp
            test/test-parser-options-positionals.cpp
            test/test-parser-help.cpp
            test/test-parser-adaptive.cpp
            test/test-parser-validation.cpp
            test/test-type-parsers.cpp
            test/test-color.cpp

            test/response.txt
            test/response1.txt
    )
    
endfunction(configure_test name)



add_executable(test_normal)
configure_test(test_normal)

target_compile_options(test_normal
    PRIVATE
        $<$<CXX_COMPILER_ID:MSVC>:/EHsc>
)

add_executable(test_expected EXCLUDE_FROM_ALL)
configure_test(test_expected)

target_compile_definitions(test_expected 
    PRIVATE 
        ARGUM_USE_EXPECTED 
)

target_compile_options(test_expected
    PRIVATE
        $<$<CXX_COMPILER_ID:MSVC>:/EHsc>
)

add_executable(test_nothrow EXCLUDE_FROM_ALL)
configure_test(test_nothrow)

target_compile_definitions(test_nothrow 
    PRIVATE 
        $<$<NOT:$<CXX_COMPILER_ID:AppleClang,Clang,GNU,MSVC>>:ARGUM_NO_THROW>
)

target_compile_options(test_nothrow
    PRIVATE
        $<$<CXX_COMPILER_ID:AppleClang>:-fno-exceptions -fno-rtti>
        $<$<CXX_COMPILER_ID:GNU>:-fno-exceptions -fno-rtti>
        $<$<CXX_COMPILER_ID:MSVC>:/GR- -D_HAS_EXCEPTIONS=0>
)

if ("${CMAKE_CXX_COMPILER_FRONTEND_VARIANT}" STREQUAL "MSVC")
    target_compile_options(test_nothrow
    PRIVATE
        $<$<CXX_COMPILER_ID:Clang>:/GR- -D_HAS_EXCEPTIONS=0>
    )
else()
    target_compile_options(test_nothrow
    PRIVATE
        $<$<CXX_COMPILER_ID:Clang>:-fno-exceptions -fno-rtti>
    )
endif()

add_custom_target(tests
    DEPENDS test_normal test_expected test_nothrow
    ${TEST_COMMAND}
)

if (${CMAKE_SYSTEM_NAME} STREQUAL Android)
    set(ANDROID_TEST_DIR /data/local/tmp/sys_string_test)
    set(ANDROID_SDK_DIR ${CMAKE_ANDROID_NDK}/../..)
    set(ADB ${ANDROID_SDK_DIR}/platform-tools/adb)

    if("${CMAKE_SIZEOF_VOID_P}" STREQUAL "4")
        set(ANDROID_LD_LIBRARY_PATH /apex/com.android.art/lib:/apex/com.android.runtime/lib)
    else()
        set(ANDROID_LD_LIBRARY_PATH /apex/com.android.art/lib64:/apex/com.android.runtime/lib64)
    endif()
endif()

set(TEST_SRCIPT 
"
cmake_path(GET EXECUTABLE FILENAME exefilename)

macro(run)
    execute_process(COMMAND \${ARGV} COMMAND_ERROR_IS_FATAL ANY)
endmacro()
")

if (${CMAKE_SYSTEM_NAME} STREQUAL Android)
    set(ANDROID_ARTIFACTS 

        ${CMAKE_CURRENT_LIST_DIR}/response.txt
        ${CMAKE_CURRENT_LIST_DIR}/response1.txt
        ${CMAKE_CURRENT_LIST_DIR}/response-recursive.txt
        ${CMAKE_CURRENT_LIST_DIR}/response-recursive1.txt
    )

    string(APPEND TEST_SRCIPT "
run(${ADB} shell mkdir -p ${ANDROID_TEST_DIR}/data)
run(${ADB} push \${EXECUTABLE} ${ANDROID_TEST_DIR})
")

    foreach(artifact ${ANDROID_ARTIFACTS})
        string(APPEND TEST_SRCIPT "run(${ADB} push ${artifact} ${ANDROID_TEST_DIR}/data)\n")
    endforeach()
    
    string(APPEND TEST_SRCIPT "run(${ADB} shell \"cd ${ANDROID_TEST_DIR} && LD_LIBRARY_PATH=${ANDROID_LD_LIBRARY_PATH} ./\${exefilename} -ni -fc\")\n")
elseif(CMAKE_CXX_COMPILER_ID STREQUAL "AppleClang")
    string(APPEND TEST_SRCIPT "
run(${CMAKE_COMMAND} -E env LLVM_PROFILE_FILE=${CMAKE_CURRENT_BINARY_DIR}/coverage/\${exefilename}.profraw \${EXECUTABLE} -ni -fc)
run(xcrun llvm-profdata merge -sparse ${CMAKE_CURRENT_BINARY_DIR}/coverage/\${exefilename}.profraw -o ${CMAKE_CURRENT_BINARY_DIR}/coverage/\${exefilename}.profdata)
run(xcrun llvm-cov show -format=html 
            -Xdemangler=c++filt -Xdemangler -n
            -show-regions=1
            -show-instantiations=0
            #-show-branches=count
            #-show-instantiation-summary=1
            -ignore-filename-regex=test/.\\*
            -output-dir=${CMAKE_CURRENT_BINARY_DIR}/coverage/output/\${exefilename}
            -instr-profile=${CMAKE_CURRENT_BINARY_DIR}/coverage/\${exefilename}.profdata 
            \${EXECUTABLE})
")
else()
    string(APPEND TEST_SRCIPT "
run(\${EXECUTABLE} -ni -fc)
")
endif()

file(WRITE ${CMAKE_CURRENT_BINARY_DIR}/run-test.cmake ${TEST_SRCIPT})

foreach(suffix normal expected nothrow)

    add_test(
        NAME "test-${suffix}"
        COMMAND ${CMAKE_COMMAND} 
            -DEXECUTABLE=$<TARGET_FILE:test_${suffix}>
            -P ${CMAKE_CURRENT_BINARY_DIR}/run-test.cmake
    )

    if (TARGET amalgamate)
        add_dependencies(test_${suffix} amalgamate)
    endif()
    
endforeach()



