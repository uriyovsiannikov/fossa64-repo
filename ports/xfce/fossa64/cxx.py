"""Build the target C++ runtime without the host's glibc-specific unwinder."""
import shlex

from sdk import cc, machine, musl


def libunwind(pkg):
    # LLVM's ELF backend uses dl_iterate_phdr from the Fossa64 loader.
    src = pkg.src / 'src'
    flags = ['-I../include', '-O2', '-fPIC', '-fvisibility=hidden', '-fno-exceptions',
             '-D_GNU_SOURCE', '-D_LIBUNWIND_IS_NATIVE_ONLY', '-DNDEBUG', *pkg.sdk.includes]
    pkg.run([cc, *flags, '-c', 'UnwindLevel1.c', 'UnwindLevel1-gcc-ext.c',
             'UnwindRegistersRestore.S', 'UnwindRegistersSave.S'], src)
    pkg.run([cc, *flags, '-nostdinc++', '-std=gnu++17', '-fno-rtti', '-c', 'libunwind.cpp'], src)
    library = pkg.sdk.lib / 'libunwind.so.1'
    pkg.run([cc, '-shared', '-Wl,-soname,libunwind.so.1,-z,defs,--eh-frame-hdr',
             '-o', library, *sorted(src.glob('*.o'))])
    (pkg.sdk.lib / 'libunwind.so').symlink_to(library.name)


def libstdcxx(pkg):
    # GCC's top-level configure normally selects this header before running
    # libstdc++'s gthreads probe. We only need the runtime from the GCC tree.
    (pkg.src / 'libgcc/gthr-default.h').symlink_to('gthr-posix.h')
    obj = pkg.src / 'obj'
    obj.mkdir()
    target = 'x86_64-linux-musl'
    include = '/usr/include/c++/14'
    pkg.env.update(CC=cc, CXX=cc, CPP=f'{cc} -E', CXXCPP=f'{cc} -E', CPPFLAGS='',
                   CXXFLAGS='-O2 -fPIC -nostdinc++', LDFLAGS=f'-L{musl}/lib')
    pkg.run(['../libstdc++-v3/configure', f'--build={machine}', f'--host={target}',
             f'--target={target}', '--prefix=/usr', '--libdir=/usr/lib', '--disable-multilib',
             '--enable-threads=posix', '--disable-libstdcxx-pch', '--disable-werror',
             '--enable-shared', '--disable-static', '--disable-nls', '--disable-symvers',
             '--disable-libstdcxx-backtrace', f'--with-gxx-include-dir={include}'], obj)
    # libtool links this library with -nostdlib. Provide the compiler builtins
    # and require all symbols to resolve at link time.
    # GCC resets MAKEFLAGS on recursive builds. Scope these to the shared
    # library in the generated subdirectory makefile.
    with (obj / 'src/Makefile').open('a') as makefile:
        print(f'libstdc++.la: LIBS += -L{pkg.sdk.lib} -lunwind -lgcc -Wl,--eh-frame-hdr,-z,defs',
              file=makefile)
    pkg.make(cwd=obj, target='install-strip')
    headers = str(pkg.sdk.root) + include
    compiler = shlex.join([cc, '-nostdinc++', f'-I{headers}', f'-I{headers}/{target}'])
    pkg.sdk.cpp.write_text(f"""#!/bin/sh
for arg do
    case "$arg" in
        -c|-E|-S|-M|-MM) exec {compiler} "$@" ;;
    esac
done
exec {compiler} "$@" -lstdc++ -Wl,--no-as-needed,--eh-frame-hdr -lunwind
""")
    pkg.sdk.cpp.chmod(0o755)
