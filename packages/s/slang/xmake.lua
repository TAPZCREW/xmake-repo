package("slang")
    set_homepage("https://github.com/shader-slang/slang")
    set_description("Making it easier to work with shaders")
    set_license("MIT")

    add_urls("https://github.com/shader-slang/slang.git")

    add_versions("v2026.16","bc8a0673b3831305ebb78bd3f4bb185714442771")
    add_versions("v2026.14.1","3f3f71bbe639d93a886310a39dcfbeb26882aef5")
    add_versions("v2026.13.1","648d55cad173eaf8989f75cc6a1c7b38685e5200")
    add_versions("v2026.13","6c8016cbb1d7b3a78a194200fd215a2e33e1be71")
    add_versions("v2025.11.0", "ee51fe592747fc66bd0b5757207583198068b5bd")
    add_versions("v2025.6.3", "b9300bae08a77df6ef2efe2b62de14a13b10b9a4")
    add_versions("v2024.1.18", "efdbb954c57b89362e390f955d45f90e59d66878")
    add_versions("v2024.1.17", "62b7219e715bd4c0f984bcd98c9767fb6422c78f")

    add_configs("embed_stdlib_source", { description = "Embed stdlib source in the binary", default = true, type = "boolean" })
    add_configs("embed_stdlib", { description = "Build slang with an embedded version of the stdlib", default = false, type = "boolean" })
    add_configs("full_ir_validation", { description = "Enable full IR validation (SLOW!)", default = false, type = "boolean" })
    add_configs("gfx", { description = "Enable gfx targets", default = false, type = "boolean" })
    add_configs("slangd", { description = "Enable language server target", default = false, type = "boolean" })
    add_configs("slangc", { description = "Enable standalone compiler target", default = true, type = "boolean" })
    add_configs("slangrt", { description = "Enable runtime target", default = false, type = "boolean" })
    add_configs("slang_glslang", { description = "Enable glslang dependency and slang-glslang wrapper target", default = false, type = "boolean" })
    add_configs("slang_llvm_flavor", { description = "How to get or build slang-llvm (available options: FETCH_BINARY, USE_SYSTEM_LLVM, DISABLE)", default = "DISABLE", type = "string" })

    add_deps("cmake")
    add_deps("miniz")

    on_load(function (package)
        -- propagate the ISO wide-stdio define that the CMake build is patched with
        -- (see on_install) to the on_test snippet and to downstream targets, so the
        -- xmake-compiled objects match the =1 directive baked into the slang libs
        -- and lld-link's /failifmismatch does not reject the mix; only the libc++
        -- runtimes link against the prebuilt that carries the directive
        if package:is_plat("windows") and package:has_runtime("c++_static", "c++_shared") then
            package:add("defines", "_CRT_STDIO_ISO_WIDE_SPECIFIERS=1")
        end
        if package:config("shared") then
            -- the slang-glslang and slang-glsl-module modules in lib/ are loaded at runtime, not linked
            package:add("links", "slang-compiler", "slang")
        else
            package:add("defines", "SLANG_STATIC")
            package:add("links", "slang-compiler", "compiler-core", "core", "cmark-gfm", "lz4")
            if package:is_plat("windows") then
                package:add("syslinks", "ole32", "advapi32", "shell32")
            elseif package:is_plat("linux") then
                package:add("syslinks", "pthread", "dl")
            end
        end
    end)

    on_install("windows|x64", "macosx", "linux|x86_64", function (package)
        local configs = {"-DSLANG_ENABLE_TESTS=OFF", "-DSLANG_ENABLE_EXAMPLES=OFF", "-DSLANG_USE_SYSTEM_MINIZ=ON"}
        table.insert(configs, "-DCMAKE_BUILD_TYPE=" .. (package:is_debug() and "Debug" or "Release"))
        table.insert(configs, "-DSLANG_LIB_TYPE=" .. (package:config("shared") and "SHARED" or "STATIC"))
        table.insert(configs, "-DSLANG_EMBED_STDLIB_SOURCE=" .. (package:config("embed_stdlib_source") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_EMBED_STDLIB=" .. (package:config("embed_stdlib") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_ENABLE_FULL_IR_VALIDATION=" .. (package:config("full_ir_validation") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_ENABLE_ASAN=" .. (package:config("asan") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_ENABLE_GFX=" .. (package:config("gfx") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_ENABLE_SLANG_RHI=" .. (package:config("gfx") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_ENABLE_SLANGD=" .. (package:config("slangd") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_ENABLE_SLANGC=" .. (package:config("slangc") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_ENABLE_SLANGRT=" .. (package:config("slangrt") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_ENABLE_SLANG_GLSLANG=" .. (package:config("slang_glslang") and "ON" or "OFF"))
        table.insert(configs, "-DSLANG_SLANG_LLVM_FLAVOR=" .. package:config("slang_llvm_flavor"))

        -- slang >= 2026.11 builds DXC from source on macOS by default; the vendored
        -- DXC tree misdetects the host arch on Apple Silicon and produces x86_64-only
        -- build tools, which cannot exec on macOS 27+ (shader-slang/slang#13077).
        -- pin the host arch so the DXC sub-build receives it
        if package:is_plat("macosx") and package:is_arch("arm64") then
            table.insert(configs, "-DCMAKE_OSX_ARCHITECTURES=arm64")
        end

        -- xmake's libc++ runtimes compile objects against the static CRT, but CMake
        -- defaults a simulated-MSVC compiler (clang) to the dynamic CRT
        -- (MultiThreadedDLL), injecting -D_DLL/--dependent-lib=msvcrt; the resulting
        -- __imp_* CRT symbols are then unresolved under the -nostdlib link. pin the
        -- matching static CRT so slang's objects and the consumer agree
        if package:is_plat("windows") and package:has_runtime("c++_static", "c++_shared") then
            table.insert(configs, "-DCMAKE_MSVC_RUNTIME_LIBRARY=" .. (package:is_debug() and "MultiThreadedDebug" or "MultiThreaded"))

            -- the prebuilt LLVM libc++ shipped with the Windows toolchain is compiled with
            -- _CRT_STDIO_ISO_WIDE_SPECIFIERS=1; lld-link's /failifmismatch rejects linking it
            -- against slang objects built without the define, so force it for every target
            io.replace("CMakeLists.txt",
                [[set(PROJECT_VERSION "${SLANG_VERSION_FULL}")]],[[set(PROJECT_VERSION "${SLANG_VERSION_FULL}")
if(WIN32)
    add_compile_definitions(_CRT_STDIO_ISO_WIDE_SPECIFIERS=1)
endif()]], {plain = true})
        end

        -- main.cpp calls the _Crt* debug-CRT helpers under #ifdef _MSC_VER but never
        -- includes <crtdbg.h>; the MSVC STL pulls that header in transitively while
        -- libc++ does not, so the identifiers are undeclared in libc++ Windows builds
        io.replace("source/slangc/main.cpp",
            [[#include "slang/slang-internal.h"

using namespace Slang;]],[[#include "slang/slang-internal.h"

#ifdef _MSC_VER
#include <crtdbg.h>
#endif

using namespace Slang;]], {plain = true})

        io.replace("CMakeLists.txt", [[find_package(Threads REQUIRED)]], [[find_package(Threads REQUIRED)
find_package(miniz CONFIG REQUIRED)
add_library(miniz ALIAS miniz::miniz)
get_target_property(MINIZ_INCLUDE_DIRS miniz::miniz INTERFACE_INCLUDE_DIRECTORIES)
include_directories(MINIZ_INCLUDE_DIRS)]], {plain = true})

        -- newer libc++ and MSVC STL 202604+ reject DXC's
        -- std::is_nothrow_constructible specializations in
        -- include/llvm/ADT/StringRef.h with a hard error, which breaks the DXC
        -- source build slang runs on macOS (DirectXShaderCompiler#8306). the
        -- macOS CI toolchain is Homebrew LLVM (compiler id "Clang", not
        -- "AppleClang"), so FetchDXC.cmake's AppleClang-only
        -- -Wno-invalid-specialization suppression never kicks in; patch the
        -- header instead. disable the specializations exactly like upstream
        -- DXC does (microsoft/DirectXShaderCompiler@bacbfaa), keeping them for
        -- the standard libraries that still need them. anchor on a single line
        -- so the match is line-ending independent, and assert the replacement
        -- landed: io.replace is a silent no-op on a miss, which would ship a
        -- broken macOS build
        local _, dxc_stringref_guard_count = io.replace("cmake/FetchDXC.cmake",
            [[    set(_dxc_build_dir "${dxc_source_BINARY_DIR}")]],
            [[    set(_dxc_build_dir "${dxc_source_BINARY_DIR}")

    # newer libc++ and MSVC STL 202604+ reject the
    # std::is_nothrow_constructible specializations in
    # include/llvm/ADT/StringRef.h with a hard error
    # (DirectXShaderCompiler#8306); disable them like upstream DXC does,
    # keeping them for the standard libraries that still need them
    file(READ "${_dxc_src_dir}/include/llvm/ADT/StringRef.h" _dxc_stringref_content)
    string(REPLACE "// misclassifies the the construction as nothrow.\nnamespace std {"
                   "// misclassifies the the construction as nothrow.\n#if !defined(_LIBCPP_VERSION) && !(defined(_MSVC_STL_UPDATE) && _MSVC_STL_UPDATE >= 202604L)\nnamespace std {"
                   _dxc_stringref_content "${_dxc_stringref_content}")
    string(REPLACE "}\n// HLSL Change Ends"
                   "}\n#endif\n// HLSL Change Ends"
                   _dxc_stringref_content "${_dxc_stringref_content}")
    file(WRITE "${_dxc_src_dir}/include/llvm/ADT/StringRef.h" "${_dxc_stringref_content}")]], {plain = true})
        assert(dxc_stringref_guard_count == 1, "failed to patch cmake/FetchDXC.cmake with the DXC StringRef.h STL guard")

        -- several DXC sources use std::nothrow without including <new>
        -- (Unicode.cpp, DxilRootSignatureSerializer.cpp, LegacyPassManager.cpp,
        -- HLSLOptions.cpp); newer libc++ no longer pulls <new> in transitively,
        -- so the macOS DXC source build fails with "no member named 'nothrow' in
        -- namespace 'std'" (upstream DXC@9a2ee990 fixes only Unicode.cpp, and the
        -- pinned DXC rev predates it). force-include <new> for the whole DXC
        -- sub-build instead of patching each file, so any remaining straggler is
        -- covered too. single-line anchor keeps the match line-ending independent.
        local _, dxc_new_include_count = io.replace("cmake/FetchDXC.cmake",
            [[    # A SHA256 hash keeps the stamp content short regardless of argument length.]],
            [[    # force-include <new> so DXC sources that use std::nothrow without
    # including it (Unicode.cpp and friends) build against newer libc++,
    # which no longer provides <new> transitively (DXC@9a2ee990).
    list(APPEND _dxc_configure_args "-DCMAKE_CXX_FLAGS=-include new")

    # A SHA256 hash keeps the stamp content short regardless of argument length.]], {plain = true})
        assert(dxc_new_include_count == 1, "failed to patch cmake/FetchDXC.cmake with the DXC <new> force-include")

        local builddir = "build"
        local cmake = import("package.tools.cmake")
        if not package:config("slangc") then
            -- the glsl module is always installed, but only built as a dependency of slangc
            cmake.build(package, configs, {builddir = builddir, target = "slang-glsl-module"})
        end
        cmake.install(package, configs, {builddir = builddir})
        if not package:config("shared") then
            -- slang's static install leaves out its internal and bundled archives
            local libdir = path.join(builddir, package:is_debug() and "Debug" or "Release", "lib")
            local archives = {
                [libdir] = {"compiler-core", "core"},
                [path.join(builddir, "external", "cmark", "src")] = {"cmark-gfm"},
                [path.join(builddir, "external", "lz4", "build", "cmake")] = {"lz4"},
            }
            for dir, names in pairs(archives) do
                for _, name in ipairs(names) do
                    os.cp(path.join(dir, package:is_plat("windows") and (name .. ".lib") or ("lib" .. name .. ".a")), package:installdir("lib"))
                end
            end
        end
        package:addenv("PATH", "bin")
    end)

    on_test(function (package)
        assert(package:check_cxxsnippets({ test = [[
            #include <slang-com-ptr.h>
            #include <slang.h>

            void test() {
                Slang::ComPtr<slang::IGlobalSession> global_session;
                slang::createGlobalSession(global_session.writeRef());
            }
        ]] }, {configs = {languages = "c++17"}}))
    end)
