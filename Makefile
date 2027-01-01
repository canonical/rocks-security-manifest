PREFIX ?= /usr/
BINDIR = $(PREFIX)/bin
SCRIPT = gen_manifest

# rockcraft puts the files which other parts staged first in PATH, and a rock can have its own apt-get
export PATH := /usr/sbin:/usr/bin:/sbin:/bin

# Install target
install:
	apt-get install -y zstd jq
	@cp $(SCRIPT) $(BINDIR)/$(SCRIPT)
	@chmod +x $(BINDIR)/$(SCRIPT)