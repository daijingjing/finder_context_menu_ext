.DEFAULT_GOAL := build

.PHONY: build build-swiftc install install-swiftc uninstall reload status doctor settings test icon clean

# 默认用 Xcode 构建（自动寻找 Xcode，不需要 sudo xcode-select）
build:
	@scripts/build.sh build

# 没有 Xcode 时用 Command Line Tools 里的 swiftc 手工拼 bundle，产物完全一样
build-swiftc:
	@scripts/build-swiftc.sh build

install:
	@scripts/install.sh

install-swiftc:
	@BUILD_SCRIPT=scripts/build-swiftc.sh scripts/install.sh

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

# 重新生成 App 图标（CoreGraphics 画十个尺寸 → iconutil 打包成 icns）
icon:
	@swift scripts/make-icon.swift

clean:
	rm -rf build
