#!/bin/sh
set -eu
cd "$(dirname "$0")"
rm -rf out
mkdir -p out
java -m jdk.compiler/com.sun.tools.javac.Main --release 25 -encoding UTF-8 -XDstringConcat=inline -d out src/winterhome/admin/*.java
printf 'Premain-Class: winterhome.admin.Agent\nMain-Class: winterhome.admin.Agent\n\n' > out/manifest
java -m jdk.jartool/sun.tools.jar.Main --create --file WinterHomeAdminAgent.jar --manifest out/manifest -C out winterhome admin.lua
