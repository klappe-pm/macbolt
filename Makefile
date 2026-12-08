.PHONY: build test install uninstall icon snapshots clean

build:
	./scripts/build.sh

test:
	./tests/run.sh

install:
	./scripts/install.sh

uninstall:
	./scripts/uninstall.sh

icon:
	swift scripts/make-icon.swift

snapshots: build
	build/MacBolt.app/Contents/MacOS/MacBolt --snapshots site/assets/screens

clean:
	rm -rf build
