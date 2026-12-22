SHELL := /bin/bash
PYTHON ?= python3
BIN := .venv/bin
DBT := set -a; source .env; set +a; cd dbt && ../$(BIN)/dbt
.DEFAULT_GOAL := help

.PHONY: help setup env lint fmt test gcp-setup gcp-verify gcp-teardown load transform freshness parse validate-all

help:  ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | \
	 awk 'BEGIN {FS=":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

env:  ## Create .env from the template if it does not exist
	@test -f .env && echo ".env already exists" || (cp .env.example .env && echo "created .env - now edit GCP_PROJECT_ID")

setup: env  ## Create .venv and install everything into it
	@$(PYTHON) -c 'import sys; sys.exit(not (3, 10) <= sys.version_info[:2] <= (3, 13))' || \
	 (echo "dbt needs Python 3.10 to 3.13. Try: make setup PYTHON=python3.12" && exit 1)
	$(PYTHON) -m venv .venv
	$(BIN)/pip install --quiet -e ".[dev]"

lint:  ## ruff
	$(BIN)/ruff check .

fmt:  ## ruff format
	$(BIN)/ruff format .

test:  ## pytest (no network, no credentials needed)
	$(BIN)/pytest

gcp-setup:  ## Create BigQuery datasets, service account and grants
	./scripts/setup_gcp.sh

gcp-verify:  ## Milestone 1 acceptance test (read-only, free)
	./scripts/verify_setup.sh

gcp-teardown:  ## Delete the datasets and service account
	./scripts/teardown_gcp.sh

load:  ## Load the public tables into the raw dataset
	$(BIN)/python -m python.extract.thelook_loader

transform:  ## Build and test the dbt models
	$(DBT) build --profiles-dir .

freshness:  ## Warn if the raw data is more than 36 hours old
	$(DBT) source freshness --profiles-dir .

parse:  ## Check that the dbt project is valid (no credentials needed)
	$(DBT) parse --profiles-dir .

validate-all: lint test parse  ## Everything that must pass before a commit
	@echo "all checks passed"
