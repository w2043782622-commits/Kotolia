"""Prepare verified, build-only C/C++ inputs. No Dart or Flutter tooling."""
import fcntl
import hashlib
import io
import platform
import zipfile
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import tarfile

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / 'build/deps'
CACHE.mkdir(exist_ok=True, parents=True)
target = sys.argv[1]
lock = (CACHE / '.lock').open('w')
fcntl.flock(lock, fcntl.LOCK_EX)

def sha(path):
    digest = hashlib.sha256()
    with path.open('rb') as source:
        for chunk in iter(lambda: source.read(1 << 20), b''):
            digest.update(chunk)
    return digest.hexdigest()

def fetch(name, url, digest):
    path = CACHE / name
    if not path.exists() or sha(path) != digest:
        partial = path.with_suffix('.partial')
        subprocess.run(['curl','-fsSL','--retry','3','--max-time','300',url,'-o',partial], check=True)
        if sha(partial) != digest:
            raise ValueError('Checksum mismatch: ' + name)
        partial.replace(path)
    return path

def unpack(path, name, prefix=1):
    output = CACHE / name
    if not output.exists():
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            subprocess.run(['tar','-xzf',path,'-C',tmp,'--strip-components',str(prefix)],check=True)
            Path(tmp).rename(output)
    return output

fetch('json.hpp','https://raw.githubusercontent.com/nlohmann/json/v3.12.0/single_include/nlohmann/json.hpp',
      'aaf127c04cb31c406e5b04a63f1ae89369fccde6d8fa7cdda1ed4f32dfc5de63')
fetch('c-api.h','https://raw.githubusercontent.com/k2-fsa/sherpa-onnx/v2.0.3/sherpa-onnx/c-api/c-api.h',
      '1f738de63a206328253ff471edda96b011fa1bd6f2a028f82967a7761abc2edd')
unpack(fetch('llama-b13171.tar.gz','https://codeload.github.com/ggml-org/llama.cpp/tar.gz/refs/tags/b13171',
             '87436fb8d5c089eb4949cb6cc5374108dfb30617b9f57cf4f886295cc4133499'),'llama.cpp-b13171')
if target == 'android-arm64-v8a':
    for name, digest in [
        ('SPIRV-Headers', 'cab0a654c4917e16367483296b44cdb1d614e3120c721beafcd37e3a8580486c'),
        ('Vulkan-Headers', 'd73bc5036b6556b741f6985ff600ca720308c5f2850e4a43ceb498bd3de069e7'),
    ]:
        unpack(fetch(f'{name}-1.4.341.tar.gz',
                     f'https://codeload.github.com/KhronosGroup/{name}/tar.gz/refs/tags/vulkan-sdk-1.4.341.0',
                     digest), f'{name}-vulkan-sdk-1.4.341.0')
    snap = unpack(fetch('snap-b13171.tar.gz',
        'https://github.com/ggml-org/llama.cpp/releases/download/b13171/llama-b13171-bin-android-arm64-snapdragon.tar.gz',
        '6196a7780f2f0b417e900720a1621b05ad2ffc4529c6077a2ebab49b8ec1ef3c'), 'snap-b13171')
    # DSP images are Hexagon ELF files, not ARM libraries for the Android linker.
    dsp = ROOT / 'build/acceleratorAssets/htp-b13171'
    dsp.mkdir(parents=True, exist_ok=True)
    for arch in (73, 75, 79, 81, 85):
        shutil.copyfile(snap / f'lib/libggml-htp-v{arch}.so', dsp / f'libggml-htp-v{arch}.so')
unpack(fetch('bz.tar.gz','https://codeload.github.com/libarchive/bzip2/tar.gz/refs/tags/bzip2-1.0.8',
             'db106b740252669664fd8f3a1c69fe7f689d5cd4b132f82ba82b9afba27627df'),'bz2')
# Only the SQLite amalgamation, no Node code.
unpack(fetch('sql2.tgz','https://registry.npmjs.org/better-sqlite3/-/better-sqlite3-11.9.1.tgz',
             'ccea4a2173d13f30467ea0606851e1f282030198477a77679b849848445412bb'),'sql')
unpack(fetch('sqlite-vec-0.1.9.tar.gz',
             'https://github.com/asg017/sqlite-vec/releases/download/v0.1.9/sqlite-vec-0.1.9-amalgamation.tar.gz',
             '3acd67cb4aff080c7050926fd3cf8227905fe5b7ee3829d8ee5024ab1283cf61'), 'vec-0.1.9', 0)
for ext,digest in [('c','4cbc93d30c28cee2a056d6f52cbce6e66ff9450f1d712ee4f59761b9b4486fad'),
                   ('h','a946e621775fd8251624e77d19f25407c4b6074ab780027e5797b77c7acf79b5')]:
    fetch('sha256.'+ext,'https://raw.githubusercontent.com/B-Con/crypto-algorithms/master/sha256.'+ext,digest)

# Extract the upstream native runtime only. An existing local cache is optional.
packages = {
    'linux': '20dca4da8089c52a4c527168bc158657817f1d72ce639f0474685cc41869cee8',
    'ios': '436eada1a4ecff5ab8b45f75379177106c4175eb422c96722ac9983a4504b823',
    'macos': '6028041e790cffebbf1ecec72d49359cb8b63d234cd9c04d75923c67615e6211',
    'android_arm64': '061eb67015ac1dbfc04dff9462d5a086fd10575e7c11bf1d3c14b854525b3c27',
    'android_armeabi': 'f3967b39bd4b2091546d6e150f85aec03dd0a3ec5e3c3a8e7957b77964359d0e',
    'android_x86_64': 'c662bf6e5f9b90c8ad688d2aa69fa44f954fa064a49e9cba54a6dd1a510607b1',
}
if target.startswith('android'):
    abi = target[8:]
    key = 'android_' + abi.split('-')[0]
    sub = 'android/src/main/jniLibs/' + abi
elif target.startswith('ios'):
    key, sub = 'ios','ios/sherpa_onnx_ios/SherpaOnnxC.xcframework'
elif target == 'host' and sys.platform == 'linux':
    key, sub = 'linux', 'linux'
else:
    key, sub = 'macos','macos/sherpa_onnx_macos/sherpa-onnx.xcframework/macos-arm64_x86_64'

output = CACHE / key
if not output.exists():
    name = 'sherpa_onnx_' + key + '-2.0.3'
    local = Path(os.getenv('PUB_CACHE', Path.home()/'.pub-cache'))
    cache = local/'hosted/pub.dev'/name
    checksum = local/'hosted-hashes/pub.dev'/(name+'.sha256')
    if not (cache.is_dir() and checksum.exists() and checksum.read_text().strip() == packages[key]):
        archive = fetch(key+'.tgz','https://pub.dev/api/archives/'+name+'.tar.gz',packages[key])
        cache = unpack(archive, key+'-package', 0)
    shutil.copytree(cache/sub, output)
if key.startswith('android'):
    libs = ROOT / 'build/jniLibs' / abi
    libs.mkdir(exist_ok=True,parents=True)
    for lib in ['libonnxruntime.so','libsherpa-onnx-c-api.so']:
        shutil.copy2(output/lib, libs/lib)
if key == 'ios':
    # Only iOS needs the WebKit ManagedMediaSource fallback. Extract the two
    # published artifacts without executing any package scripts.
    hls = fetch("hls.js-1.7.5.tgz", "https://registry.npmjs.org/hls.js/-/hls.js-1.7.5.tgz",
                "abcddc768851c45d70afb3edade9b3e5a2307e2d8380232446b0d51073e1a14e")
    with tarfile.open(hls) as package:
        for member, name in [("dist/hls.light.min.js", "hls.light.min.js"), ("LICENSE", "hls-license.txt")]:
            content = package.extractfile("package/" + member).read()
            destination = CACHE / name
            if not destination.exists() or destination.read_bytes() != content:
                destination.write_bytes(content)
    framework = CACHE/'SherpaOnnxC.xcframework'
    if not framework.exists():
        output.rename(framework)
        output.symlink_to(framework.name)

# Use the pinned C++ headers on all platforms. Android already ships ORT with Sherpa.
ort = fetch('ort-1.22.0.nupkg',
    'https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.22.0/microsoft.ml.onnxruntime.1.22.0.nupkg',
    'd571e63a2329baacb713f441e65ad75284de354db6e1ac435fe4bebbb417986a')
with zipfile.ZipFile(ort) as package:
    dest = CACHE / 'onnxruntime-1.22.0'
    if not dest.exists():
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            for name in package.namelist():
                if name.startswith('build/native/include/') or name in ('LICENSE', 'ThirdPartyNotices.txt'):
                    package.extract(name, tmp)
            Path(tmp).rename(dest)
    framework = CACHE / 'onnxruntime.xcframework'
    if key == 'ios' and not framework.exists():
        archive = package.read('runtimes/ios/native/onnxruntime.xcframework.zip')
        with zipfile.ZipFile(io.BytesIO(archive)) as ios, tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            for name in ios.namelist():
                if name.startswith(('onnxruntime.xcframework/ios-arm64/', 'onnxruntime.xcframework/ios-arm64_x86_64-simulator/')) or name == 'onnxruntime.xcframework/Info.plist':
                    ios.extract(name, tmp)
            (Path(tmp) / framework.name).rename(framework)
    if key == 'macos':
        arch = 'arm64' if platform.machine() == 'arm64' else 'x64'
        lib = dest / arch / 'libonnxruntime.1.22.0.dylib'
        if not lib.exists():
            lib.parent.mkdir(exist_ok=True)
            lib.with_suffix('.partial').write_bytes(package.read('runtimes/osx-' + arch + '/native/libonnxruntime.dylib'))
            lib.with_suffix('.partial').replace(lib)
