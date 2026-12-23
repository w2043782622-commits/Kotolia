# Sourced by build.sh. The platform clients own the server profiles and I/O lifecycle.
(
    cd "$root/remote"
    export CGO_ENABLED=1 CC="$cc"
    case "$target" in
        android-*)
            export GOOS=android
            case "$abi" in
                arm64-v8a) export GOARCH=arm64 ;;
                armeabi-v7a) export GOARCH=arm GOARM=7 ;;
                x86_64) export GOARCH=amd64 ;;
            esac
            export CGO_LDFLAGS="-Wl,-z,max-page-size=16384 -Wl,-soname,libkotolia_remote.so"
            mkdir -p "$root/build/jniLibs/$abi"
            go build -buildvcs=false -mod=readonly -trimpath -ldflags="-s -w" -buildmode=c-shared -o "$out/libkotolia_remote.so" .
            cp "$out/libkotolia_remote.so" "$root/build/jniLibs/$abi/"
            ;;
        ios-*)
            export GOOS=ios GOARCH=arm64
            if [[ "$arch" == x86_64 ]]; then export GOARCH=amd64; fi
            export CGO_CFLAGS="-target $triple -isysroot $sysroot"
            export CGO_LDFLAGS="$CGO_CFLAGS"
            go build -buildvcs=false -mod=readonly -trimpath -buildmode=c-archive -o "$out/libkotolia_remote.a" .
            ;;
    esac
)
