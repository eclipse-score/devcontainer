#!/usr/bin/env bash

# *******************************************************************************
# Copyright (c) 2026 Contributors to the Eclipse Foundation
#
# See the NOTICE file(s) distributed with this work for additional
# information regarding copyright ownership.
#
# This program and the accompanying materials are made available under the
# terms of the Apache License Version 2.0 which is available at
# https://www.apache.org/licenses/LICENSE-2.0
#
# SPDX-License-Identifier: Apache-2.0
# *******************************************************************************

set -euxo pipefail

# Usage: test_consumer.sh --repo <url> [--revision <revision>] [--build-labels <label>...] [--test-labels <label>...]
# Tests that a consumer repository can be built and tested using the devcontainer.
# Options:
#   --repo         : Git URL of the consumer repository (required)
#   --revision     : Git branch/tag/commit (default: main)
#   --build-labels : Bazel build target patterns (default: //...)
#   --test-labels  : Bazel test target patterns (default: //...)

REPO_URL=""
REVISION="main"
BUILD_LABELS=()
TEST_LABELS=()

while (($# > 0)); do
  case "$1" in
    --repo|--revision)
      option="$1"
      if (($# < 2)) || [[ -z "$2" || "$2" == --* ]]; then
        echo "Error: ${option} requires a value" >&2
        exit 1
      fi
      if [[ "${option}" == --repo ]]; then
        REPO_URL="$2"
      else
        REVISION="$2"
      fi
      shift 2
      ;;
    --build-labels|--test-labels)
      option="$1"
      shift
      if (($# == 0)) || [[ -z "$1" || "$1" == --* ]]; then
        echo "Error: ${option} requires at least one label" >&2
        exit 1
      fi
      while (($# > 0)) && [[ "$1" != --* ]]; do
        if [[ -z "$1" ]]; then
          echo "Error: ${option} does not accept empty labels" >&2
          exit 1
        fi
        if [[ "${option}" == --build-labels ]]; then
          BUILD_LABELS+=("$1")
        else
          TEST_LABELS+=("$1")
        fi
        shift
      done
      ;;
    *)
      echo "Error: unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if [[ -z "${REPO_URL}" ]]; then
  echo "Error: --repo is required" >&2
  exit 1
fi
if ((${#BUILD_LABELS[@]} == 0)); then
  BUILD_LABELS=(//...)
fi
if ((${#TEST_LABELS[@]} == 0)); then
  TEST_LABELS=(//...)
fi

IMAGE="s-core-devcontainer"

export DOCKER_BUILDKIT=1

SCRIPT_PATH=$(readlink -f "$0")
SCRIPT_DIR=$(dirname -- "${SCRIPT_PATH}")
PROJECT_DIR=$(dirname -- "${SCRIPT_DIR}")
ID_LABEL="test-container=${IMAGE}"

. "${SCRIPT_DIR}/functions.sh"
set_dockerfile_name

devcontainer up \
  --id-label "${ID_LABEL}" \
  --workspace-folder "${PROJECT_DIR}/src/${IMAGE}/" \
  --remove-existing-container

# Extract repo name from URL
REPO_NAME=$(basename "${REPO_URL}" .git)
REPO_WORKSPACE="/tmp/${REPO_NAME}"

echo "(*) Cloning repository..."
# --revision not supported by older git versions, so we clone first and then checkout the revision
# devcontainer exec --id-label "${ID_LABEL}" git clone --depth 1 --revision "${REVISION}" "${REPO_URL}" "${REPO_WORKSPACE}"
devcontainer exec --id-label "${ID_LABEL}" git clone "${REPO_URL}" "${REPO_WORKSPACE}"
devcontainer exec --id-label "${ID_LABEL}" git -C "${REPO_WORKSPACE}" checkout "${REVISION}"

# Run build and test with Bazel using docker exec
echo "(*) Running Bazel build in devcontainer..."
devcontainer exec --id-label="${ID_LABEL}" /bin/sh -c \
  "set -e; cd \"\$1\"; shift; exec bazel build \"\$@\"" sh "${REPO_WORKSPACE}" "${BUILD_LABELS[@]}"

echo "(*) Running Bazel test in devcontainer..."
devcontainer exec --id-label="${ID_LABEL}" /bin/sh -c \
  "set -e; cd \"\$1\"; shift; exec bazel test \"\$@\"" sh "${REPO_WORKSPACE}" "${TEST_LABELS[@]}"

echo "(*) Bazel build and test completed successfully for ${REPO_NAME}"
