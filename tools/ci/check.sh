#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

export PYTHONPATH="$REPO_ROOT${PYTHONPATH:+:$PYTHONPATH}"

echo "==> Running guard unit tests"
python3 -m unittest discover -s tools/guards -p 'test_*.py' -v

echo "==> Running release packager unit tests"
python3 -m unittest discover -s tools/release -p 'test_*.py' -v

echo "==> Running static architecture & UI contract guards"
python3 -m tools.guards.check_ui_tokens
python3 -m tools.guards.check_shared_primitives
python3 -m tools.guards.check_progress_and_search
python3 -m tools.guards.check_explore
python3 -m tools.guards.check_subject_stats
python3 -m tools.guards.check_reader_suite
python3 -m tools.guards.check_community_suite
python3 -m tools.guards.check_profile_suite
python3 -m tools.guards.check_career_story
python3 -m tools.guards.check_messages_and_sidebar_suite
python3 -m tools.guards.check_settings_suite
python3 -m tools.guards.check_composer_and_typography
python3 -m tools.guards.check_data_and_concurrency
python3 -m tools.guards.check_widgets
python3 -m tools.guards.check_netroute
python3 -m tools.guards.check_transitions
python3 -m tools.guards.check_auth_suite
python3 -m tools.guards.check_product_intro
python3 tools/guards/check_app_update.py

echo "==> All guards passed"
