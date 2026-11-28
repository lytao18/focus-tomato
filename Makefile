PROJECT := FocusTomato.xcodeproj
SCHEME := FocusTomato

.PHONY: help generate test build-macos build-ios clean

help:
	@echo "make generate      重新生成 FocusTomato.xcodeproj（需要 xcodegen）"
	@echo "make test          运行 FocusCore 单元测试"
	@echo "make build-macos   构建 macOS Debug"
	@echo "make build-ios     编译 iOS（不签名）"
	@echo "make clean         清理 xcodebuild 与 SwiftPM 缓存"

generate:
	xcodegen generate

test:
	cd FocusCore && swift test

build-macos:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) \
		-configuration Debug -destination 'platform=macOS' build

build-ios:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) \
		-configuration Debug -destination 'generic/platform=iOS' \
		CODE_SIGNING_ALLOWED=NO build

clean:
	xcodebuild -project $(PROJECT) -scheme $(SCHEME) clean || true
	cd FocusCore && swift package clean || true
