#!/bin/bash
pkill -9 -f flutter_tester 2>/dev/null
pkill -9 -f flutter_tools 2>/dev/null
pkill -9 -f 'dart analyze' 2>/dev/null
pkill -9 -f 'dart run' 2>/dev/null
sleep 1
echo '--- 锁文件 ---'
ls /home/pancake/bookkeeping/app/.dart_tool/ 2>/dev/null | grep -i lock
echo '--- 剩余 flutter/dart 进程 ---'
ps aux | grep -E 'flutter|dart' | grep -v grep | wc -l