#!/bin/bash
here=$(cd "$(dirname "$0")" && pwd) || exit 1
cd "$HOME" || exit 1
exec "$here/../MacOS/cronos-cli" setup
