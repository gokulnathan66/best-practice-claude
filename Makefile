.PHONY: install uninstall update test

install:
	@bash install.sh

uninstall:
	@rm -rf "$(HOME)/.claude/skills/best-practices"
	@echo "✅  best-practices skill removed"

update:
	@git pull --ff-only
	@bash install.sh
	@echo "✅  Updated and reinstalled"

test:
	@bash tests/test_install.sh
