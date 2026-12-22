#!/usr/bin/env bash
# fresh-eda-suite bundles: builds one tool into a relocatable bundle. Runs inside the
# manylinux_2_28 image (AlmaLinux 8, glibc 2.28, gcc-toolset), so the result runs on Ubuntu
# 20.04 (glibc 2.31) and newer.
#
# Usage: bundles/build.sh TOOL SRCDIR OUTDIR NAME [PGO]
#   TOOL    iverilog | verilator | yosys | magic | netgen | klayout | formal, or with FES_PART=1
#           a member of the formal bundle: yosys | bitwuzla | boolector | yices | z3 | sv2v
#   SRCDIR  the prepared source (bundles/prepare.py); for formal the directory holding sby/ and
#           eqy/
#   OUTDIR  where NAME.tar.xz and NAME.tar.xz.sha256 go (FES_PART=1: part-TOOL.tar)
#   NAME    the bundle name, also its top directory
#   PGO     1 to build Icarus with pgo/build_pgo.sh
# Environment for formal: FES_PARTS (the folder of the part-*.tar), FES_VERSIONS (tool=describe,
# comma-separated), FES_SBY_VERSION, FES_EQY_VERSION.
set -euo pipefail

here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
# shellcheck source=bundles/lib.sh
source "$here/lib.sh"

tool=$1
src=$(cd -- "$2" && pwd -P)
outdir=$3
name=$4
pgo=${5:-0}
prefix="/opt/fes/$name"
jobs=$(nproc)
python=/opt/python/cp312-cp312/bin/python3
export PATH="/opt/python/cp312-cp312/bin:$PATH"
# The source is mounted from the runner with another owner; let the tools' git queries work.
# (ubuntu:20.04, for sv2v, has no git until build_sv2v installs it.)
git config --global --add safe.directory '*' 2>/dev/null || true

dnf_install() {
  dnf install -y -q "$@" >/dev/null
}

# bison >= 3.6 (Yosys); the distribution has 3.0.
install_bison() {
  local version=3.8.2
  curl -fsSL "https://ftp.gnu.org/gnu/bison/bison-$version.tar.xz" | tar -C /tmp -xJ
  (cd "/tmp/bison-$version" && ./configure -q --prefix=/usr/local >/dev/null &&
    make -s -j"$jobs" >/dev/null && make -s install >/dev/null)
}

# Rewrites absolute prefix paths in the bundle's shell scripts to the bundle's own location.
relocate_scripts() {
  local root=$1
  local file
  for file in "$root"/bin/*; do
    if [ ! -f "$file" ] || fes_is_elf "$file" || ! grep -q "$prefix" "$file"; then
      continue
    fi
    case $(head -n 1 "$file") in
      '#!'*sh*)
        sed -i "s#$prefix#\${FES_ROOT}#g" "$file"
        sed -i '1a FES_ROOT=$(cd "$(dirname "$(readlink -f "$0")")/.." \&\& pwd -P); export FES_ROOT' \
          "$file"
        echo "relocated: bin/$(basename "$file")"
        ;;
    esac
  done
}

# Copies Tcl's (and Tk's) script libraries into the bundle; the wrappers point at them.
bundle_tcl() {
  local root=$1
  mkdir -p "$root/share"
  cp -r /usr/share/tcl8.6 "$root/share/"
  if [ -d /usr/share/tk8.6 ]; then cp -r /usr/share/tk8.6 "$root/share/"; fi
}

build_iverilog() {
  dnf_install gperf flex bison readline-devel zlib-devel bzip2-devel autoconf
  cd "$src"
  if [ "$pgo" = 1 ]; then
    PYTHON=$python JOBS=$jobs "$here/../pgo/build_pgo.sh" "$src" "$prefix"
  else
    sh autoconf.sh
    ./configure --prefix="$prefix" CFLAGS="-std=gnu17 -O2" CXXFLAGS="-O2"
    make -j"$jobs"
  fi
  make install
  # vvp loads its VPI modules from the compiled-in path unless told otherwise.
  mkdir -p "$prefix/libexec/fes"
  mv "$prefix/bin/vvp" "$prefix/libexec/fes/vvp"
  fes_wrapper "$prefix" vvp libexec/fes/vvp \
    'IVERILOG_VPI_MODULE_PATH="$root/lib/ivl${IVERILOG_VPI_MODULE_PATH:+:$IVERILOG_VPI_MODULE_PATH}"'
}

build_verilator() {
  dnf_install perl perl-Getopt-Long flex bison help2man autoconf
  cd "$src"
  autoconf
  # A shallow clone has no tags; the version comes from the lock (FES_DESCRIBE).
  export VERILATOR_SRC_VERSION="${FES_DESCRIBE:-unknown}"
  ./configure --prefix="$prefix"
  make -j"$jobs"
  make install
}

# CPython as a shared library in the bundle's own lib/: Yosys embeds it for `yosys -y` (the
# synthesis steps of LibreLane run their scripts that way). 3.13, the minor version of the
# LibreLane image, so its pure-Python packages (click) can join through PYTHONPATH. The
# interpreter's commands stay out of bin/, which goes on PATH; only lib/python3.13 and
# lib/libpython3.13.so remain.
install_python_shared() {
  local version=3.13.18
  local work
  work=$(mktemp -d)
  dnf_install bzip2-devel xz-devel sqlite-devel libuuid-devel openssl-devel
  curl -fsSL "https://www.python.org/ftp/python/$version/Python-$version.tar.xz" |
    tar -C "$work" -xJ
  (cd "$work/Python-$version" &&
    ./configure -q --prefix="$prefix" --enable-shared --without-ensurepip >/dev/null &&
    make -s -j"$jobs" >/dev/null && make -s install >/dev/null)
  rm -rf "$prefix"/lib/python3.13/test "$prefix"/lib/python3.13/idlelib \
    "$prefix"/lib/python3.13/tkinter "$prefix"/lib/python3.13/turtledemo
  # Until the bundle's run paths are set, the build finds libpython here.
  export LD_LIBRARY_PATH="$prefix/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
}

# After the build: the interpreter's commands and build files leave the bundle.
strip_python_shared() {
  rm -f "$prefix"/bin/python3* "$prefix"/bin/pydoc3* "$prefix"/bin/idle3* "$prefix"/bin/2to3*
  rm -rf "$prefix"/lib/pkgconfig "$prefix"/share/man
}

build_yosys() {
  dnf_install flex readline-devel libffi-devel tcl-devel zlib-devel
  install_bison
  pip install -q --upgrade cmake ninja
  install_python_shared
  local work
  work=$(mktemp -d)
  # The generator of the Python bindings runs in its own environment (FindPyosysEnv).
  /opt/python/cp313-cp313/bin/python3 -m venv "$work/pyosys-env"
  "$work/pyosys-env/bin/pip" install -q pybind11==3.1.0 cxxheaderparser==2.2.0
  export VIRTUAL_ENV="$work/pyosys-env"
  cd "$src"
  cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DYOSYS_USE_BUNDLED_LIBS=ON -DYOSYS_ENABLE_UNIT_TESTS=OFF \
    -DYOSYS_SKIP_ABC_SUBMODULE_CHECK=ON -DYOSYS_WITH_PYTHON=ON \
    -DPython3_EXECUTABLE="$prefix/bin/python3.13" -DPython3_ROOT_DIR="$prefix" \
    -DYOSYS_CHECKOUT_INFO="${FES_DESCRIBE:-unknown}"
  cmake --build build -j"$jobs"
  cmake --install build
  strip_python_shared
  # read_slang is built in; an empty plugin lets scripts written for the plugin builds
  # (`yosys -m slang`, `plugin -i slang`) run unchanged, as in the formal bundle.
  mkdir -p "$prefix/share/yosys/plugins"
  echo 'int fes_slang_builtin;' | gcc -shared -fPIC -x c - -o "$prefix/share/yosys/plugins/slang.so"
  "$prefix/bin/yosys" -q -m slang -p 'help read_slang'
  echo 'from pyosys import libyosys as ys; import sys; print("pyosys", sys.version.split()[0])' \
    >"$work/pyosys_check.py"
  "$prefix/bin/yosys" -y "$work/pyosys_check.py"
  # Python tools get a portable interpreter line.
  local file
  for file in "$prefix"/bin/*; do
    if head -n 1 "$file" | grep -q '^#!.*python'; then
      sed -i '1s|^#!.*|#!/usr/bin/env python3|' "$file"
    fi
  done
}

build_magic() {
  dnf_install tcl-devel tk-devel libX11-devel tcsh m4 ncurses-devel
  cd "$src"
  ./configure --prefix="$prefix" --with-tcl=/usr/lib64 --with-tk=/usr/lib64 \
    --without-opengl --without-cairo --disable-werror CFLAGS="-O2 -std=gnu89 -Wno-implicit-function-declaration"
  make -j"$jobs"
  make install
  bundle_tcl "$prefix"
  relocate_scripts "$prefix"
  # Magic reads CAD_ROOT and Tcl/Tk their script libraries from the environment.
  sed -i '2a export CAD_ROOT="${CAD_ROOT:-$FES_ROOT/lib}" TCL_LIBRARY="$FES_ROOT/share/tcl8.6" TK_LIBRARY="$FES_ROOT/share/tk8.6"' \
    "$prefix/bin/magic"
}

build_netgen() {
  dnf_install tcl-devel tk-devel libX11-devel m4
  cd "$src"
  ./configure --prefix="$prefix" --with-tcl=/usr/lib64 --with-tk=/usr/lib64 \
    CFLAGS="-O2 -std=gnu89 -Wno-implicit-function-declaration"
  make -j"$jobs"
  make install
  bundle_tcl "$prefix"
  relocate_scripts "$prefix"
  sed -i '2a export TCL_LIBRARY="$FES_ROOT/share/tcl8.6" TK_LIBRARY="$FES_ROOT/share/tk8.6"' \
    "$prefix/bin/netgen"
}

build_klayout() {
  dnf_install qt5-qtbase-devel qt5-qtsvg-devel qt5-qttools-devel qt5-qtxmlpatterns-devel \
    ruby ruby-devel python3.12-devel libpng-devel libcurl-devel expat-devel zlib-devel
  cd "$src"
  # Batch use (DRC, LVS, scripts) needs no Qt binding for scripts and no multimedia.
  ./build.sh -qmake /usr/bin/qmake-qt5 -ruby /usr/bin/ruby -python /usr/bin/python3.12 \
    -prefix "$prefix/lib" -option "-j$jobs" -libpng -libcurl -libexpat -nolibgit2 \
    -without-qtbinding -without-qt-multimedia
  mkdir -p "$prefix/bin" "$prefix/share"
  # The interpreters' own libraries, so DRC (Ruby) and Python scripts work on any host: every
  # directory of Ruby's load path (rubygems included) goes to lib/rubylib/<n>, and RUBYLIB
  # lists them in the same order.
  # Python: this build's platlibdir is lib64, so the home needs lib64/python3.12; KLayout
  # replaces PYTHONHOME with its own guess unless KLAYOUT_PYTHONHOME is set.
  mkdir -p "$prefix/lib64"
  cp -r /usr/lib64/python3.12 "$prefix/lib64/python3.12"
  local dir index=0 rubylib=""
  while read -r dir; do
    [ -d "$dir" ] || continue
    mkdir -p "$prefix/lib/rubylib"
    cp -r "$dir" "$prefix/lib/rubylib/$index"
    rubylib="$rubylib${rubylib:+:}\$root/lib/rubylib/$index"
    echo "ruby load path: $dir -> lib/rubylib/$index"
    index=$((index + 1))
  done < <(ruby -e 'puts $LOAD_PATH')
  fes_wrapper "$prefix" klayout lib/klayout "RUBYLIB=\"$rubylib\"" \
    'KLAYOUT_PYTHONHOME="$root"' 'QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-offscreen}"'
  mkdir -p "$prefix/lib/qt5/plugins"
  cp -r /usr/lib64/qt5/plugins/platforms "$prefix/lib/qt5/plugins/"
  echo '[Paths]
Plugins = qt5/plugins' >"$prefix/lib/qt.conf"
  # The UI plugins link against the database plugins.
  export FES_RPATH_EXTRA="lib/db_plugins"
}

# --- The formal bundle: built in parts (one job each), then joined by build_formal. ---

# GMP and MPFR newer than the distribution's (Bitwuzla needs GMP >= 6.3, MPFR >= 4.2.1), static
# and position-independent, into /usr/local; their pkg-config files go on PKG_CONFIG_PATH.
install_gmp_mpfr() {
  local gmp=6.3.0 mpfr=4.2.2
  local build=/usr/local/src
  dnf_install m4
  mkdir -p "$build"
  curl -fsSL "https://ftp.gnu.org/gnu/gmp/gmp-$gmp.tar.xz" | tar -C "$build" -xJ
  (cd "$build/gmp-$gmp" && ./configure -q --prefix=/usr/local --enable-cxx --enable-static \
    --disable-shared --with-pic >/dev/null && make -s -j"$jobs" >/dev/null &&
    make -s install >/dev/null)
  curl -fsSL "https://ftp.gnu.org/gnu/mpfr/mpfr-$mpfr.tar.xz" | tar -C "$build" -xJ
  (cd "$build/mpfr-$mpfr" && ./configure -q --prefix=/usr/local --with-gmp=/usr/local \
    --enable-static --disable-shared --with-pic >/dev/null && make -s -j"$jobs" >/dev/null &&
    make -s install >/dev/null)
  export PKG_CONFIG_PATH="/usr/local/lib/pkgconfig${PKG_CONFIG_PATH:+:$PKG_CONFIG_PATH}"
}

build_bitwuzla() {
  install_gmp_mpfr
  pip install -q --upgrade meson ninja
  cd "$src"
  # Static library, so the binary needs nothing beyond the C and C++ run-time; CaDiCaL and
  # SymFPU come from the tree's Meson wraps.
  ./configure.py release --static --prefix "$prefix"
  meson configure build -Dlibdir=lib
  meson compile -C build -j "$jobs"
  meson install -C build
  bitwuzla_version="$("$prefix/bin/bitwuzla" --version)"
  echo "bitwuzla --version: $bitwuzla_version"
}

build_boolector() {
  # Its configure links the programs statically by default (needs glibc's static libraries).
  dnf_install gmp-devel glibc-static
  pip install -q --upgrade cmake
  cd "$src"
  # The tree and its setup scripts ask for CMake 3.3; CMake 4 refuses below 3.5 unless told.
  export CMAKE_POLICY_VERSION_MINIMUM=3.5
  ./contrib/setup-lingeling.sh
  ./contrib/setup-btor2tools.sh
  ./configure.sh --prefix "$prefix" --only-lingeling
  make -C build -j"$jobs"
  make -C build install
  # SymbiYosys replays a btormc counterexample with btorsim (btor2tools), built by the setup
  # script above but not installed by Boolector.
  local btorsim
  btorsim=$(find deps -type f -name btorsim -perm -u+x | head -n 1)
  test -n "$btorsim"
  install -m 755 "$btorsim" "$prefix/bin/btorsim"
}

build_yices() {
  dnf_install gperf gmp-devel autoconf
  cd "$src"
  autoconf
  ./configure --prefix="$prefix"
  make -j"$jobs"
  make install
}

build_z3() {
  pip install -q --upgrade cmake ninja
  cd "$src"
  cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix" \
    -DCMAKE_INSTALL_LIBDIR=lib -DZ3_BUILD_LIBZ3_SHARED=OFF -DZ3_BUILD_TEST_EXECUTABLES=OFF \
    -DZ3_BUILD_PYTHON_BINDINGS=OFF -DZ3_BUILD_DOCUMENTATION=OFF
  cmake --build build -j"$jobs"
  cmake --install build
}

# sv2v (Haskell) builds with Stack in an ubuntu:20.04 container, linked statically, not in
# manylinux: Stack's GHC binary distributions fit Debian-like systems.
build_sv2v() {
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -q >/dev/null
  apt-get install -y -q curl git make gcc g++ libgmp-dev zlib1g-dev libtinfo-dev xz-utils \
    netbase >/dev/null
  curl -fsSL https://get.haskellstack.org/ | sh >/dev/null
  cd "$src"
  # The tree's `make`, with the source mounted from the runner under another owner, linked
  # statically: built dynamically here it needs GLIBC_2.29 (libm), newer than the bundle's 2.28.
  # With GHC's default gold linker the static libm fails ("relocation refers to local symbol
  # ... in a discarded section", .note.stapsdt); the BFD linker takes it.
  stack install --install-ghc --allow-different-user --local-bin-path bin \
    --ghc-options='-optl-static -optl-pthread -optl-fuse-ld=bfd'
  if ldd bin/sv2v >/dev/null 2>&1; then
    echo "sv2v: not a static binary" >&2
    ldd bin/sv2v >&2
    return 1
  fi
  mkdir -p "$prefix/bin"
  install -m 755 bin/sv2v "$prefix/bin/sv2v"
}

# Joins the parts (part-*.tar, each the install tree of one member under $prefix) in $FES_PARTS,
# adds SymbiYosys and EQY (EQY's plugins built against the joined Yosys) and Click for both,
# and writes share/fes-formal/VERSIONS.
build_formal() {
  local part
  for part in "$FES_PARTS"/part-*.tar; do
    tar -C / -xf "$part"
    echo "joined: $(basename "$part")"
  done
  # The Yosys part carries its own Python (install_python_shared); the join bundles the
  # libraries of its modules, so it needs them as the Yosys build had them.
  dnf_install make gcc-c++ readline-devel libffi-devel tcl-devel zlib-devel \
    bzip2-devel xz-devel sqlite-devel libuuid-devel openssl-devel
  make -C "$src/sby" install PREFIX="$prefix" YOSYS_RELEASE_VERSION="SBY ${FES_SBY_VERSION:-}"
  make -C "$src/eqy" install PREFIX="$prefix" YOSYS_CONFIG="$prefix/bin/yosys-config" \
    YOSYS_RELEASE_VERSION="EQY ${FES_EQY_VERSION:-}"
  cp "$src/sby/COPYING" "$prefix/LICENSE.sby" 2>/dev/null || cp "$src/sby/LICENSE" "$prefix/LICENSE.sby"
  cp "$src/eqy/COPYING" "$prefix/LICENSE.eqy" 2>/dev/null || cp "$src/eqy/LICENSE" "$prefix/LICENSE.eqy"
  # SymbiYosys and EQY import click; both put share/yosys/python3 on their module path. Click
  # 8.1 still runs on Python 3.7 and newer.
  "$python" -m pip install -q --no-compile --target "$prefix/share/yosys/python3" 'click==8.1.8'
  # EQY imports click before it adds share/yosys/python3 to its path; a wrapper sets PYTHONPATH.
  mv "$prefix/bin/eqy" "$prefix/bin/eqy.py"
  fes_wrapper "$prefix" eqy bin/eqy.py \
    'PYTHONPATH="$root/share/yosys/python3${PYTHONPATH:+:$PYTHONPATH}"'
  # Yosys 0.72 has the slang front end built in and no slang.so; scripts written for the plugin
  # builds (`yosys -m slang`, `plugin -i slang`) stop on the missing file. An empty plugin of
  # that name lets them run unchanged; read_slang stays the built-in command.
  mkdir -p /usr/local/src
  echo '// Empty: read_slang is built into this Yosys.' >/usr/local/src/slang_compat.cc
  (cd /usr/local/src && "$prefix/bin/yosys-config" --build "$prefix/share/yosys/plugins/slang.so" \
    slang_compat.cc)
  mkdir -p "$prefix/share/fes-formal"
  echo "${FES_VERSIONS:-}" | tr ',' '\n' >"$prefix/share/fes-formal/VERSIONS"
  cat "$prefix/share/fes-formal/VERSIONS"
  # Members installed shared libraries into lib/ without a RUNPATH; give every ELF file one, so
  # that ldd (fes_bundle_libs) resolves them inside the bundle.
  local file rel
  while IFS= read -r -d '' file; do
    fes_is_elf "$file" || continue
    rel=$(realpath --relative-to="$(dirname "$file")" "$prefix/lib")
    patchelf --set-rpath "\$ORIGIN/$rel" "$file" 2>/dev/null || true
  done < <(find "$prefix" -type f -print0)
  local program
  for program in "$prefix"/bin/*; do
    if head -n 1 "$program" | grep -q '^#!.*python'; then
      sed -i '1s|^#!.*|#!/usr/bin/env python3|' "$program"
    fi
  done
}

rm -rf "$prefix"
mkdir -p "$prefix"
"build_$tool"
# FES_PART=1: one member of a bundle of several tools; keep its raw install tree as
# OUTDIR/part-TOOL.tar for build_formal, without bundling libraries.
if [ "${FES_PART:-0}" = 1 ]; then
  for licence in LICENSE LICENSE.txt LICENSE.md COPYING; do
    if [ -f "$src/$licence" ]; then
      cp "$src/$licence" "$prefix/LICENSE.$tool"
      break
    fi
  done
  mkdir -p "$outdir"
  tar -C / -cf "$outdir/part-$tool.tar" "${prefix#/}"
  ls -l "$outdir"
  exit 0
fi
cp "$here/../LICENSE" "$prefix/LICENSE.fresh-eda-suite"
fes_bundle_libs "$prefix"
echo "max GLIBC needed: $(fes_max_glibc "$prefix")"
rm -rf "/tmp/fes-pack/$name"
mkdir -p /tmp/fes-pack
cp -a "$prefix" "/tmp/fes-pack/$name"
fes_pack "/tmp/fes-pack/$name" "$outdir"
