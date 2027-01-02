# Match Slang's pinned releases without requiring git clones during a wheel build.
include(FetchContent)
FetchContent_Declare(fmt
    URL https://codeload.github.com/fmtlib/fmt/tar.gz/refs/tags/12.0.0
    URL_HASH SHA256=aa3e8fbb6a0066c03454434add1f1fc23299e85758ceec0d7d2d974431481e40)
FetchContent_Declare(mimalloc
    URL https://codeload.github.com/microsoft/mimalloc/tar.gz/refs/tags/v2.2.4
    URL_HASH SHA256=754a98de5e2912fddbeaf24830f982b4540992f1bab4a0a8796ee118e0752bda)
# Install only the GRHSIM runtime from the Wolvrix build.
option(GRHSIM_STATIC_LIBSTDCXX "Bundle libstdc++ in portable Linux wheels" ON)
function(install_grhsim)
    # Jammy may resolve condition_variable::wait to GLIBCXX_3.4.30 at link time.
    if(GRHSIM_STATIC_LIBSTDCXX)
        target_link_options(wolvrix-lib PRIVATE -static-libstdc++)
        target_link_options(wolvrix_python PRIVATE -static-libstdc++)
        target_link_options(svvm PRIVATE -static-libstdc++)
    endif()
    get_filename_component(root "${CMAKE_SOURCE_DIR}" DIRECTORY)
    install(TARGETS wolvrix_python wolvrix-lib LIBRARY DESTINATION grhsim/wolvrix COMPONENT grhsim)
    install(DIRECTORY app/pybind/wolvrix DESTINATION grhsim COMPONENT grhsim
            FILES_MATCHING PATTERN "*.py" PATTERN "__pycache__" EXCLUDE)
    install(FILES "${root}/bin/grhsim" DESTINATION grhsim RENAME cli.py COMPONENT grhsim)
    install(FILES "${root}/bin/grhsim-coverage" DESTINATION grhsim RENAME coverage.py COMPONENT grhsim)
    install(FILES "${root}/bin/grhsim_report.py" DESTINATION grhsim COMPONENT grhsim)
    install(TARGETS svvm RUNTIME DESTINATION grhsim/bin COMPONENT grhsim)
    install(FILES "${root}/bin/grhsim_uvm.py" "${root}/bin/grhsim_incr.py" "${root}/bin/grhsim_evolution_cost.py" "${root}/bin/grhsim_evolution.py" "${root}/bin/grhsim_evolution_match.py" "${root}/bin/grhsim_evolution_history.py" "${root}/Makefile" DESTINATION grhsim COMPONENT grhsim)
    install(FILES "${root}/tests/uvm/regex.cpp" DESTINATION grhsim/tests/uvm COMPONENT grhsim)
    install(FILES "${root}/tests/map/four-state/power_adapter.cpp" "${root}/tests/map/four-state/README.md"
            DESTINATION grhsim/tests/map/four-state COMPONENT grhsim)
    install(FILES include/svvm/model.hpp DESTINATION grhsim/wolvrix/include/svvm COMPONENT grhsim)
    install(FILES docs/svvm-partition.md DESTINATION grhsim/wolvrix/docs COMPONENT grhsim)
    install(FILES "${root}/skills/grhsim/SKILL.md" DESTINATION grhsim/skills/grhsim COMPONENT grhsim)
    install(FILES docs/ingest/firrtl-effects.md DESTINATION grhsim/wolvrix/docs/ingest COMPONENT grhsim)
    install(FILES "${root}/README.md" DESTINATION grhsim COMPONENT grhsim)
    install(FILES "${root}/python-wheel/README.md" DESTINATION grhsim/python-wheel COMPONENT grhsim)
    install(DIRECTORY "${root}/docs" "${root}/example" DESTINATION grhsim COMPONENT grhsim
            FILES_MATCHING PATTERN "*.md" PATTERN "*.cpp" PATTERN "*.fir" PATTERN "*.sv")
    install(FILES external/libfst/src/fstapi.h "${root}/include/svdpi.h"
            DESTINATION grhsim/include COMPONENT grhsim)
    install(TARGETS wolvrix-libfst ARCHIVE DESTINATION grhsim/lib COMPONENT grhsim)

    set(licenses grhsim/licenses)
    install(FILES LICENSE DESTINATION ${licenses}/wolvrix COMPONENT grhsim)
    foreach(dep slang libfst)
        install(FILES external/${dep}/LICENSE DESTINATION ${licenses}/${dep} COMPONENT grhsim)
    endforeach()
    foreach(dep fmt mimalloc)
        FetchContent_GetProperties(${dep} SOURCE_DIR src)
        install(FILES "${src}/LICENSE" DESTINATION ${licenses}/${dep} COMPONENT grhsim)
    endforeach()
    if(GRHSIM_STATIC_LIBSTDCXX)
        install(FILES /usr/share/doc/libstdc++-11-dev/copyright DESTINATION ${licenses}/libstdc++ COMPONENT grhsim)
    endif()
    install(DIRECTORY external/slang/LICENSES/ DESTINATION ${licenses}/slang COMPONENT grhsim)
    foreach(codec fastlz lz4)
        file(READ "external/libfst/src/${codec}.c" source LIMIT 4096)
        string(FIND "${source}" "*/" end)
        math(EXPR length "${end} + 2")
        string(SUBSTRING "${source}" 0 ${length} notice)
        file(WRITE "${CMAKE_BINARY_DIR}/${codec}.txt" "${notice}\n")
        install(FILES "${CMAKE_BINARY_DIR}/${codec}.txt" DESTINATION ${licenses}/libfst COMPONENT grhsim)
    endforeach()
endfunction()
cmake_language(DEFER CALL install_grhsim)
