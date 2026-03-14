#!/usr/bin/env sh

set -xe

g++ -std=c++20 -Wall -Wextra -Wpedantic       \
    $(pkg-config --cflags --libs sdl3)        \
    $(pkg-config --cflags --libs sdl3-image)  \
    -o siv siv.cc
