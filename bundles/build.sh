#!/usr/bin/env bash
# fresh-eda-suite bundles: builds one tool into a relocatable bundle. Runs inside the
# manylinux_2_28 image (AlmaLinux 8, glibc 2.28, gcc-toolset), so the result runs on Ubuntu
# 20.04 (glibc 2.31) and newer.
#
# Usage: bundles/build.sh TOOL SRCDIR OUTDIR NAME [PGO]
#   TOOL    iverilog | verilator | yosys | magic | netgen | klayout
#   SRCDIR  the prepared source (bundles/prepare.py)
#   OUTDIR  where NAME.tar.xz and NAME.tar.xz.sha256 go
#   NAME    the bundle name, also its top directory
#   PGO     1 to build Icarus with pgo/build_pgo.sh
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
git config --global --add safe.directory '*'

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

rm -rf "$prefix"
mkdir -p "$prefix"
"build_$tool"
cp "$here/../LICENSE" "$prefix/LICENSE.fresh-eda-suite"
fes_bundle_libs "$prefix"
echo "max GLIBC needed: $(fes_max_glibc "$prefix")"
rm -rf "/tmp/fes-pack/$name"
mkdir -p /tmp/fes-pack
cp -a "$prefix" "/tmp/fes-pack/$name"
fes_pack "/tmp/fes-pack/$name" "$outdir"
