PREFIX  ?= $(HOME)/.local
BINDIR  ?= $(PREFIX)/bin
UNITDIR ?= $(HOME)/.config/systemd/user
AUTOSTARTDIR ?= $(HOME)/.config/autostart
SCRIPT  := nemo-icon-layouts
UNIT    := systemd/nemo-icon-layouts-watch.service
DESKTOP := autostart/nemo-icon-layouts-watch.desktop

.PHONY: all install uninstall lint test check version help

all: help

help:
	@echo "make install    install to $(BINDIR)/$(SCRIPT), $(UNITDIR) and $(AUTOSTARTDIR)"
	@echo "make uninstall  remove all three"
	@echo "make lint       run shellcheck"
	@echo "make test       run bats tests"
	@echo "make check      lint + test"
	@echo "make version    print the version in the script"

install:
	install -d $(DESTDIR)$(BINDIR) $(DESTDIR)$(UNITDIR) $(DESTDIR)$(AUTOSTARTDIR)
	install -m 755 $(SCRIPT) $(DESTDIR)$(BINDIR)/$(SCRIPT)
	install -m 644 $(UNIT) $(DESTDIR)$(UNITDIR)/$(notdir $(UNIT))
	install -m 644 $(DESKTOP) $(DESTDIR)$(AUTOSTARTDIR)/$(notdir $(DESKTOP))
	@echo "Installed: $(DESTDIR)$(BINDIR)/$(SCRIPT)"
	@echo "Installed: $(DESTDIR)$(UNITDIR)/$(notdir $(UNIT))"
	@echo "Installed: $(DESTDIR)$(AUTOSTARTDIR)/$(notdir $(DESKTOP))"
	@echo "The autostart entry starts the watcher at your next login. For this session:"
	@echo "  systemctl --user daemon-reload && systemctl --user start nemo-icon-layouts-watch"
	@echo "If an older install left the unit enabled, drop the inert symlink once:"
	@echo "  systemctl --user disable nemo-icon-layouts-watch"

uninstall:
	rm -f $(DESTDIR)$(BINDIR)/$(SCRIPT) $(DESTDIR)$(UNITDIR)/$(notdir $(UNIT)) \
		$(DESTDIR)$(AUTOSTARTDIR)/$(notdir $(DESKTOP))
	@echo "Removed. Profiles in $(HOME)/.local/state/nemo-icon-layouts are left in place."
	@echo "Stop a running watcher first: systemctl --user disable --now nemo-icon-layouts-watch"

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
