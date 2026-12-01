# Makefile for quick-k8s GitHub Action

.PHONY: lint lint-action fix-lint test help clean tool-precheck bats-precheck check-links

# Default target
help:
	@echo "Available targets:"
	@echo "  lint          - Run shellcheck, shfmt and Python linting"
	@echo "  lint-action   - Run actionlint on .github/workflows (if installed)"
	@echo "  fix-lint      - Auto-format shell scripts (shfmt -w) and fix Python lint"
	@echo "  test          - Run Docker-free BATS tests for shell helpers"
	@echo "  tool-precheck - Check for shellcheck, shfmt and a Python linter"
	@echo "  bats-precheck - Check for BATS"
	@echo "  check-links   - Check Markdown relative and external links"
	@echo "  clean         - Remove temporary files"
	@echo "  help          - Show this help message"

# Check for required lint tools
tool-precheck:
	@failed=0; \
	if command -v shellcheck >/dev/null 2>&1; then \
		echo "✅ shellcheck found"; \
	else \
		echo "❌ shellcheck is not installed (brew install shellcheck / apt-get install shellcheck)"; \
		failed=1; \
	fi; \
	if command -v shfmt >/dev/null 2>&1; then \
		echo "✅ shfmt found"; \
	else \
		echo "❌ shfmt is not installed (brew install shfmt / go install mvdan.cc/sh/v3/cmd/shfmt@latest)"; \
		failed=1; \
	fi; \
	if command -v ruff >/dev/null 2>&1 || command -v flake8 >/dev/null 2>&1; then \
		echo "✅ Python linter found"; \
	else \
		echo "❌ neither ruff nor flake8 is installed (pipx install ruff / pip install flake8)"; \
		failed=1; \
	fi; \
	[ $$failed -eq 0 ]

# Check for required test runner
bats-precheck:
	@echo "🔍 Checking for BATS installation..."
	@if ! command -v bats >/dev/null 2>&1; then \
		echo "❌ BATS is not installed!"; \
		echo ""; \
		echo "📦 To install BATS:"; \
		echo "  • macOS:  brew install bats"; \
		echo "  • Ubuntu: sudo apt-get install bats"; \
		echo "  • Or visit: https://bats-core.readthedocs.io/"; \
		echo ""; \
		exit 1; \
	fi
	@echo "✅ BATS found"

# Run fast tests for sourceable shell helpers
test: bats-precheck
	@bats tests/*.bats

# Check relative and external links in Markdown files
check-links:
	@bash scripts/check-doc-links.sh

# Lint shell scripts (shellcheck + shfmt) and Python
lint: tool-precheck
	@echo "🔍 Running shellcheck on shell scripts..."
	@failed=0; \
	for script in $$(find scripts/ -name "*.sh" -type f); do \
		if shellcheck -x --source-path=scripts "$$script"; then \
			echo "✅ $$script passed"; \
		else \
			echo "❌ $$script failed"; \
			failed=$$((failed + 1)); \
		fi; \
	done; \
	if [ $$failed -eq 0 ]; then \
		echo "✅ shellcheck passed"; \
	else \
		echo "⚠️  $$failed script(s) failed shellcheck - see output above"; \
	fi; \
	echo ""; \
	echo "🔍 Running shfmt (2-space indent, case indent)..."; \
	if shfmt -d -i 2 -ci $$(find scripts/ -name "*.sh" -type f); then \
		echo "✅ shfmt passed"; \
	else \
		echo "❌ shfmt found formatting differences - run 'make fix-lint'"; \
		failed=$$((failed + 1)); \
	fi; \
	echo ""; \
	echo "🔍 Running Python lint on scripts/..."; \
	if command -v ruff >/dev/null 2>&1; then \
		py_lint="ruff check"; \
	else \
		py_lint="flake8"; \
	fi; \
	if $$py_lint $$(find scripts/ -name "*.py" -type f); then \
		echo "✅ Python lint passed"; \
	else \
		echo "❌ Python lint failed"; \
		failed=$$((failed + 1)); \
	fi; \
	echo ""; \
	if [ $$failed -eq 0 ]; then \
		echo "🎉 All lint checks passed!"; \
	else \
		echo "⚠️  $$failed lint check(s) failed - see output above"; \
		exit 1; \
	fi

# Auto-fix formatting: shfmt for shell, ruff --fix for Python
fix-lint:
	@echo "🛠️  Formatting shell scripts with shfmt..."
	@shfmt -w -i 2 -ci $$(find scripts/ -name "*.sh" -type f)
	@if command -v ruff >/dev/null 2>&1; then \
		echo "🛠️  Fixing Python with ruff..."; \
		ruff check --fix $$(find scripts/ -name "*.py" -type f) || true; \
	fi
	@echo "✅ Formatting complete"

# Run actionlint on the workflows if it is installed (skips gracefully otherwise)
lint-action:
	@if command -v actionlint >/dev/null 2>&1; then \
		echo "🔍 Running actionlint on .github/workflows..."; \
		actionlint; \
	else \
		echo "⏭️  actionlint not installed - skipping (see https://github.com/rhysd/actionlint)"; \
	fi

# Clean up temporary files
clean:
	@echo "🧹 Cleaning up temporary files..."
	@rm -f kind-config.yaml || true
	@rm -f oc.tar.gz kind || true
	@echo "✅ Cleanup completed"
