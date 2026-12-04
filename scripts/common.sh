#!/usr/bin/env bash

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

workspace_dir() {
  local relative=${1:-}
  case "/$relative/" in
    '//' ) printf '/workspace\n' ;;
    *'/../'*|*'/./'*|*'//'*|*$'\n'*|*$'\r'*)
      echo 'Use a relative workspace path without . or .. segments.' >&2
      return 2 ;;
    *) printf '/workspace/%s\n' "$relative" ;;
  esac
}

loopback_port() {
  local endpoint
  endpoint=$(docker compose port gluetun "$1") || return
  if [[ ! $endpoint =~ ^127\.0\.0\.1:[0-9]+$ ]]; then
    echo "Expected a single loopback binding for container port $1." >&2
    return 1
  fi
  printf '%s\n' "$endpoint"
}
