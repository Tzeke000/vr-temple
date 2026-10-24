#!/bin/bash
for pid in $(pgrep -x godot); do tr '\0' ' ' < /proc/$pid/cmdline | grep -q "ctl-port=7795" && kill $pid; done; true
