#!/bin/zsh
set -eu
exec "${0:A:h}/compose.swift" "$@"
