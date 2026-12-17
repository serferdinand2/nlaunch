#!/bin/bash
# Builds the helper programs from source: nlaunch, the Steam browser wrapper, the Wine test program
# and the Vulkan shim. Needs Go and Apple's command line tools.
set -e
cd "$(dirname "$0")"
gobuild() { (cd "$1" && GOOS=windows GOARCH="$2" CGO_ENABLED=0 go build -trimpath -ldflags "-s -w $4" -o "$3" .); echo "built tools/$1/$3"; }
gobuild nlaunch 386 nlaunch.exe
gobuild swhwrap amd64 steamwebhelper-wrapper.exe "-H windowsgui"
gobuild smctest 386 smctest.exe
mkdir -p ../kosmickrisp
clang -arch x86_64 -O2 -dynamiclib -install_name @rpath/libMoltenVK.dylib -o ../kosmickrisp/libMoltenVK.dylib vkshim/shim.c
echo "built kosmickrisp/libMoltenVK.dylib"
