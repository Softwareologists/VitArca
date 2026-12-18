Pod::Spec.new do |s|
  s.name = 'VitArcaLlm'
  s.version = '0.1.0'
  s.summary = 'On-device LLM runtime for VitArca built from the vendored llama.cpp sources.'
  s.homepage = 'https://github.com/ggml-org/llama.cpp'
  s.license = { :type => 'MIT' }
  s.author = { 'VitArca' => 'noreply@softwareologists.tech' }
  s.source = { :path => '.' }
  s.platform = :ios, '15.5'
  s.ios.deployment_target = '15.5'
  s.libraries = 'c++'

  s.source_files = 'src/vitarca_llm_pod.c', 'include/vitarca_llm.h'
  s.public_header_files = 'include/vitarca_llm.h'

  # CocoaPods only accepts sources inside the pod root and the llama.cpp submodule lives outside it,
  # so CMake (native/llm/CMakeLists.txt, CPU backend only) builds the static libraries instead.
  s.script_phase = {
    :name => 'Build llama.cpp with CMake',
    :execution_position => :before_compile,
    :always_out_of_date => '1',
    :output_files => ['$(DERIVED_FILE_DIR)/vitarca_llm-$(PLATFORM_NAME)/libvitarca_llm_all.a'],
    :script => <<-'SCRIPT',
set -e
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
CMAKE="$(command -v cmake || xcrun -f cmake || true)"
if [ -z "$CMAKE" ]; then
  echo "error: cmake is required to build the VitArcaLlm pod (brew install cmake)" >&2
  exit 1
fi
OUT="$DERIVED_FILE_DIR/vitarca_llm-$PLATFORM_NAME"
mkdir -p "$OUT"
ARCH_LIST="$(echo "$ARCHS" | tr ' ' ';')"
"$CMAKE" -S "$PODS_TARGET_SRCROOT" -B "$OUT/build" -G "Unix Makefiles" \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT="$SDKROOT" \
  -DCMAKE_OSX_ARCHITECTURES="$ARCH_LIST" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET=15.5 \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
  -DCMAKE_POSITION_INDEPENDENT_CODE=ON \
  -DGGML_METAL=OFF -DGGML_ACCELERATE=OFF -DGGML_BLAS=OFF -DGGML_OPENMP=OFF
"$CMAKE" --build "$OUT/build" --target vitarca_llm --parallel "$(sysctl -n hw.ncpu)"
LIBS="$(find "$OUT/build" -name '*.a' | sort)"
xcrun libtool -static -o "$OUT/libvitarca_llm_all.a" $LIBS
SCRIPT
  }

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'OTHER_LDFLAGS' => '$(inherited) -force_load "$(DERIVED_FILE_DIR)/vitarca_llm-$(PLATFORM_NAME)/libvitarca_llm_all.a" -lc++',
  }
end
