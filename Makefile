PREFIX  ?= $(HOME)/.local
BINDIR  ?= $(PREFIX)/bin
UNITDIR ?= $(HOME)/.config/systemd/user
SCRIPT  := nemo-icon-layouts
UNIT    := systemd/nemo-icon-layouts-watch.service

.PHONY: all install uninstall lint test check version help

all: help

help:
	@echo "make install    install to $(BINDIR)/$(SCRIPT) and $(UNITDIR)"
	@echo "make uninstall  remove both"
	@echo "make lint       run shellcheck"
	@echo "make test       run bats tests"
	@echo "make check      lint + test"
	@echo "make version    print the version in the script"

install:
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(UNITDIR)
	install -m 755 $(SCRIPT) $(DESTDIR)$(BINDIR)/$(SCRIPT)
	install -m 644 $(UNIT) $(DESTDIR)$(UNITDIR)/$(notdir $(UNIT))
	@echo "Installed: $(DESTDIR)$(BINDIR)/$(SCRIPT)"
	@echo "Installed: $(DESTDIR)$(UNITDIR)/$(notdir $(UNIT))"
	@echo "Nothing is enabled. To run the watcher at login:"
	@echo "  systemctl --user daemon-reload && systemctl --user enable --now nemo-icon-layouts-watch"

uninstall:
	rm -f $(DESTDIR)$(BINDIR)/$(SCRIPT) $(DESTDIR)$(UNITDIR)/$(notdir $(UNIT))
	@echo "Removed. Profiles in $(HOME)/.local/state/nemo-icon-layouts are left in place."
	@echo "Disable the unit first if you enabled it: systemctl --user disable --now nemo-icon-layouts-watch"

lint:
	@command -v shellcheck >/dev/null || { echo "shellcheck not installed: sudo apt install shellcheck"; exit 1; }
	shellcheck -x $(SCRIPT)
	@echo "lint OK"

test:
	@command -v bats >/dev/null || { echo "bats not installed: sudo apt install bats"; exit 1; }
	bats tests/

check: lint test

version:
	@grep -m1 '^VERSION=' $(SCRIPT) | cut -d'"' -f2
