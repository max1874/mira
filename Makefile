APP := build/Mira.app

.PHONY: app release install

app:
	swift build -c release -Xswiftc -gnone
	rm -rf $(APP)
	mkdir -p $(APP)/Contents/MacOS
	cp .build/release/Mira $(APP)/Contents/MacOS/
	ditto Contents $(APP)/Contents
	xcrun actool design/AppIcon.icon --compile $(CURDIR)/$(APP)/Contents/Resources --platform macosx \
		--minimum-deployment-target 14.0 --app-icon AppIcon --output-partial-info-plist /dev/null >/dev/null
	codesign --force --sign - $(APP)

# Developer ID signing, notarization and the DMG live in the account-level tool
# (github.com/max1874/apple-developer, `asc`), which builds from `make app`.
release:
	asc notarize mira

install:
	scripts/install-release.sh
