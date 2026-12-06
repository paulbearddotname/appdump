TOOLS = photodump eventdump reminderdump notedump contactdump

PREFIX ?= /usr/local
BINDIR ?= $(PREFIX)/bin
MANDIR ?= $(PREFIX)/share/man/man1

.PHONY: all install uninstall lint test

all:

install:
	install -d "$(DESTDIR)$(BINDIR)" "$(DESTDIR)$(MANDIR)"
	install -m 755 $(TOOLS) "$(DESTDIR)$(BINDIR)/"
	install -m 644 $(addsuffix .1,$(TOOLS)) "$(DESTDIR)$(MANDIR)/"

uninstall:
	rm -f -- $(addprefix "$(DESTDIR)$(BINDIR)/",$(TOOLS)) $(addprefix "$(DESTDIR)$(MANDIR)/",$(addsuffix .1,$(TOOLS)))

lint:
	./lint

test:
	./test
