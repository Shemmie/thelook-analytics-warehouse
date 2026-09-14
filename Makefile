SHELL := /bin/bash
.DEFAULT_GOAL := help

.PHONY: help setup env lint fmt test gcp-setup gcp-verify gcp-teardown validate-all

help:  ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | \
	 awk 'BEGIN {FS=":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

env:  ## Create .env from the template if it does not exist
	@test -f .env && echo ".env already exists" || (cp .env.example .env && echo "created .env - now edit GCP_PROJECT_ID")

setup: env  ## Install the package and dev dependencies
	python3 -m pip install -e ".[dev]"

lint:  ## ruff
	ruff check .

fmt:  ## ruff format
	ruff format .

test:  ## pytest (no network, no credentials needed)
	pytest

gcp-setup:  ## Create BigQuery datasets, service account and grants
	./scripts/setup_gcp.sh

gcp-verify:  ## Milestone 1 acceptance test (read-only, free)
	./scripts/verify_setup.sh

gcp-teardown:  ## Delete the datasets and service account
	./scripts/teardown_gcp.sh

validate-all: lint test  ## Everything that must pass before a commit
	@echo "all checks passed"
