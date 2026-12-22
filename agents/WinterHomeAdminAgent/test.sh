#!/bin/sh
set -eu
cd "$(dirname "$0")"
j=WinterHomeAdminAgent.jar
java -m jdk.compiler/com.sun.tools.javac.Main -encoding UTF-8 -cp "$j" -d checks tests/GameServer.java tests/UdpConnection.java tests/Parser.java
java -cp "$j:checks" winterhome.admin.Parser
java -Xverify:all -javaagent:"$j" -cp checks zombie.network.GameServer
if [ "$#" -gt 0 ]; then
 java -javaagent:"$j" -jar "$j" "$1"
 java -Dfile.encoding=UTF-8 tests/Smoke.java "$@"
fi
