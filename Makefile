SHELL := /bin/bash
PYTHON ?= python3
BIN := .venv/bin
.DEFAULT_GOAL := help

.PHONY: help setup env lint fmt test gcp-setup gcp-verify gcp-teardown load validate-all

help:  ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | \
	 awk 'BEGIN {FS=":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

env:  ## Create .env from the template if it does not exist
	@test -f .env && echo ".env already exists" || (cp .env.example .env && echo "created .env - now edit GCP_PROJECT_ID")

setup: env  ## Create .venv and install everything into it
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

validate-all: lint test  ## Everything that must pass before a commit
	@echo "all checks passed"
