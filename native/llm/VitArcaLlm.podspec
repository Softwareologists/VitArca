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

  # llama_src is a symlink to ../../third_party/llama.cpp: CocoaPods only accepts source files under the pod root.
  llama = 'llama_src'
  ggml = "#{llama}/ggml/src"
  cpu = "#{ggml}/ggml-cpu"

  s.source_files = [
    'src/vitarca_llm.cpp',
    'include/vitarca_llm.h',
    "#{llama}/src/*.cpp",
    "#{llama}/src/models/*.cpp",
    "#{llama}/common/json-schema-to-grammar.cpp",
    "#{ggml}/ggml.c",
    "#{ggml}/ggml.cpp",
    "#{ggml}/ggml-alloc.c",
    "#{ggml}/ggml-backend.cpp",
    "#{ggml}/ggml-backend-meta.cpp",
    "#{ggml}/ggml-backend-dl.cpp",
    "#{ggml}/ggml-backend-reg.cpp",
    "#{ggml}/ggml-opt.cpp",
    "#{ggml}/ggml-threading.cpp",
    "#{ggml}/ggml-quants.c",
    "#{ggml}/gguf.cpp",
    "#{cpu}/ggml-cpu.c",
    "#{cpu}/ggml-cpu.cpp",
    "#{cpu}/repack.cpp",
    "#{cpu}/hbm.cpp",
    "#{cpu}/quants.c",
    "#{cpu}/traits.cpp",
    "#{cpu}/binary-ops.cpp",
    "#{cpu}/unary-ops.cpp",
    "#{cpu}/vec.cpp",
    "#{cpu}/ops.cpp",
    "#{cpu}/amx/*.cpp",
    "#{cpu}/arch/arm/quants.c",
    "#{cpu}/arch/arm/repack.cpp",
  ]
  s.public_header_files = 'include/vitarca_llm.h'

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY' => 'libc++',
    'GCC_C_LANGUAGE_STANDARD' => 'gnu11',
    'GCC_OPTIMIZATION_LEVEL' => '3',
    'GCC_WARN_INHIBIT_ALL_WARNINGS' => 'YES',
    'HEADER_SEARCH_PATHS' => [
      '$(inherited)',
      '"${PODS_TARGET_SRCROOT}/include"',
      "\"${PODS_TARGET_SRCROOT}/#{llama}/include\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama}/src\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama}/common\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama}/vendor\"",
      "\"${PODS_TARGET_SRCROOT}/#{llama}/ggml/include\"",
      "\"${PODS_TARGET_SRCROOT}/#{ggml}\"",
      "\"${PODS_TARGET_SRCROOT}/#{cpu}\"",
    ].join(' '),
    'GCC_PREPROCESSOR_DEFINITIONS' => [
      '$(inherited)',
      'GGML_USE_CPU=1',
      'GGML_USE_CPU_REPACK=1',
      'GGML_SCHED_MAX_COPIES=4',
      '_XOPEN_SOURCE=600',
      '_DARWIN_C_SOURCE=1',
      'GGML_VERSION=\"0.16.0\"',
      'GGML_COMMIT=\"unknown\"',
    ].join(' '),
  }
end
