# Keep local targets sequential even when MAKEFLAGS enables parallelism.
.NOTPARALLEL:

.PHONY: test check format format-check test-web test-core android android-all ios-simulator ios-device ios-project test-android test-ios test-ios-unit harmonyos

test: check test-core

check: format-check test-web
	python3 -B tools/release/test_changelog.py
	python3 native/tests/localization.py

format:
	python3 tools/format.py --write

format-check:
	python3 tools/format.py

test-web:
	npm test

test-core:
	cd native/remote && go test -mod=readonly ./...
	native/scripts/fixtures.sh
	native/scripts/build.sh host
	ctest --test-dir native/build/host/core --output-on-failure
	python3 native/tests/check.py
	python3 native/tests/preview.py
	python3 native/tests/text_tracks.py
	python3 native/tests/translation_actions.py
	python3 native/tests/playback_windows.py
	python3 native/tests/cloud_translation.py
	python3 native/tests/diagnostics.py

android:
	cd android && ./gradlew :app:assembleDebug

android-all:
	cd android && ./gradlew -PkotoliaAbis=arm64-v8a,armeabi-v7a,x86_64 :app:assembleDebug :app:lintDebug

ios-project:
	python3 native/scripts/deps.py ios-device
	cd ios && xcodegen generate

# The simulator needs an app identifier entitlement to access the Keychain.
ios-simulator: IOS_SIGNING = CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-
ios-device: IOS_SIGNING = CODE_SIGNING_ALLOWED=NO
ios-simulator ios-device: ios-project
	native/scripts/build.sh $@
	xcodebuild -project ios/Kotolia.xcodeproj -scheme Kotolia \
		-configuration $(if $(filter ios-simulator,$@),Debug,Release) \
		-destination 'generic/platform=$(if $(filter ios-simulator,$@),iOS Simulator,iOS)' \
		-derivedDataPath native/build/xcode $(IOS_SIGNING) build

test-android:
	native/scripts/fixtures.sh
	native/scripts/build.sh android-arm64-v8a
	native/scripts/test-mobile.sh android

test-ios:
	native/scripts/fixtures.sh
	native/scripts/build.sh ios-simulator
	native/scripts/test-mobile.sh ios

test-ios-unit: ios-project
	native/scripts/build.sh ios-simulator
	python3 native/scripts/ios_unit.py

harmonyos:
	bash native/scripts/build-ohos.sh
