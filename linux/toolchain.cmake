# Toolchain file to use system GCC instead of the snap's clang.
# The snap's clang/ld can't link against the host's glibc (RELR relocations).
set(CMAKE_C_COMPILER /usr/bin/gcc)
set(CMAKE_CXX_COMPILER /usr/bin/g++)
set(CMAKE_LINKER /usr/bin/ld)
