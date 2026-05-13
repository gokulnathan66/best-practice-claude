.PHONY: install uninstall update test

install:
	@bash install.sh

uninstall:
	@rm -rf "$(HOME)/.claude/skills/best-practices"
	@rm -rf "$(HOME)/.claude/skills/best-practices-v2"
	@echo "✅  best-practices (v1 + v2) skills removed"

update:
	@git pull --ff-only
	@bash install.sh
	@echo "✅  Updated and reinstalled"

test:
	@bash tests/test_install.sh
