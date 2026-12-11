APP := Finder Helper
.DEFAULT_GOAL := build

.PHONY: build install uninstall reload status doctor settings test clean

build:
	@scripts/build.sh build

install:
	@scripts/install.sh

uninstall:
	@scripts/uninstall.sh

reload:
	@scripts/finder-helper reload

status:
	@scripts/finder-helper status

doctor:
	@scripts/finder-helper doctor

settings:
	@scripts/finder-helper settings

test:
	@scripts/test.sh

clean:
	rm -rf build
