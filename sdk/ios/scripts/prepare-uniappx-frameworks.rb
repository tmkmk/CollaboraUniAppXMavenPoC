#!/usr/bin/env ruby
# Prepare iOS device framework targets for a uni-app x acceptance host.
require 'fileutils'
require 'json'
require 'optparse'
require 'xcodeproj'
Encoding.default_external = Encoding::UTF_8
options = {}
OptionParser.new do |parser|
  parser.banner = 'Usage: prepare-uniappx-frameworks.rb --sdk-root DIR --resources DIR --output DIR --engine-framework PATH'
  %w[sdk-root resources output engine-framework].each { |key| parser.on("--#{key} VALUE") { |value| options[key.tr('-', '_').to_sym] = value } }
end.parse!
%i[sdk_root resources output engine_framework].each { |key| abort "Missing #{key}" unless options[key] }
sdk = File.realpath(options[:sdk_root])
resources = File.realpath(options[:resources])
output = File.expand_path(options[:output])
engine = File.expand_path(options[:engine_framework])
abort 'Output already exists' if File.exist?(output)
libs = File.join(sdk, 'SDK', 'libs')
src = File.join(sdk, 'SDK', 'ExtApiSrc')
%w[DCloudUniappRuntime.xcframework DCloudUTSFoundation.xcframework KSCrash.xcframework storage.xcframework].each do |name|
  abort "Missing SDK library: #{name}" unless File.directory?(File.join(libs, name))
end
plugins = {
  'unimoduleMacCollaboraEditor' => 'mac-collabora-editor',
  'unimoduleCollaboraAcceptanceOnly' => 'collabora-acceptance-only'
}
plugins.each_value do |name|
  abort "Missing UTS Swift for #{name}" unless File.file?(File.join(resources, 'uni_modules', name, 'utssdk', 'app-ios', 'src', 'index.swift'))
end
FileUtils.mkdir_p(output)
project = Xcodeproj::Project.new(File.join(output, 'CollaboraAcceptanceModules.xcodeproj'))
group = project.main_group.new_group('AcceptanceSources')

def add_external(project, group, target, path, link: false, resource: false)
  ref = group.new_file(path)
  if link
    target.frameworks_build_phase.add_file_reference(ref, true)
  elsif resource
    target.resources_build_phase.add_file_reference(ref, true)
  elsif !path.end_with?('.h')
    target.source_build_phase.add_file_reference(ref, true)
  end
end

def make_target(project, name, framework_paths)
  target = project.new_target(:framework, name, :ios, '16.5')
  target.build_configurations.each do |config|
    settings = config.build_settings
    settings['PRODUCT_BUNDLE_IDENTIFIER'] = "io.collabora.acceptance.#{name}"
    settings['PRODUCT_MODULE_NAME'] = name
    settings['SWIFT_VERSION'] = '5.0'
    settings['DEFINES_MODULE'] = 'YES'
    settings['GENERATE_INFOPLIST_FILE'] = 'YES'
    settings['BUILD_LIBRARY_FOR_DISTRIBUTION'] = 'YES'
    settings['ENABLE_MODULE_VERIFIER'] = 'NO'
    settings['CODE_SIGNING_ALLOWED'] = 'NO'
    settings['OTHER_LDFLAGS'] = '$(inherited) -ObjC'
    settings['FRAMEWORK_SEARCH_PATHS'] = ['$(inherited)', *framework_paths]
  end
  target
end

ext = make_target(project, 'DCloudUTSExtAPI', [libs])
basics = %w[uni-getAppAuthorizeSetting-index.swift uni-getAppBaseInfo-index.swift uni-getDeviceInfo-index.swift uni-getSystemInfo-index.swift uni-getSystemSetting-index.swift uni-openAppAuthorizeSetting-index.swift uni-rpx2px-index.swift uni-storage-index.swift uni-theme-index.swift uni-getElementById-DCUniGetElementById.swift uni-getElementById-index.swift uni-crash-index.swift uni-crash-UniCrashManager.swift uni-privacy-index.swift uni-dialogPage-index.swift uni-dialogPage-native.swift uni-event-index.swift uni-event-native.swift uni-exit-index.swift uni-actionSheet-index.swift uni-modal-index.swift uni-form-index.swift uni-form-UniInputView.swift uni-form-UniTextareaView.swift uni-network-index.swift]
basics += Dir.children(src).select { |name| name.start_with?('uni-prompt-') && name.end_with?('.swift') }
basics += %w[UTSOC.h UTSOC.mm]
basics.uniq.each do |name|
  path = File.join(src, name)
  abort "Required ExtAPI source missing: #{name}" unless File.file?(path)
  add_external(project, group, ext, path)
end
%w[DCloudUniappRuntime.xcframework DCloudUTSFoundation.xcframework KSCrash.xcframework storage.xcframework].each do |name|
  add_external(project, group, ext, File.join(libs, name), link: true)
end
ext_config = File.join(output, 'ext-uts-config.json')
File.write(ext_config, JSON.generate({'components' => [{'delegateClass' => 'UniInputElementRegister'}, {'delegateClass' => 'UniTextareaElementRegister'}], 'hooksClasses' => ['UTSSDKModulesDCloudUniCrashCrashManagerHookProxy']}))
# Each framework needs its own file named uts-config.json in its bundle.
ext_config_dir = File.join(output, 'ext-config')
FileUtils.mkdir_p(ext_config_dir)
FileUtils.mv(ext_config, File.join(ext_config_dir, 'uts-config.json'))
add_external(project, group, ext, File.join(ext_config_dir, 'uts-config.json'), resource: true)
plugins.each do |target_name, plugin_name|
  target = make_target(project, target_name, [libs, '$(BUILT_PRODUCTS_DIR)', File.dirname(engine)])
  target.add_dependency(ext)
  target.frameworks_build_phase.add_file_reference(ext.product_reference, true)
  %w[DCloudUniappRuntime.xcframework DCloudUTSFoundation.xcframework].each do |name|
    add_external(project, group, target, File.join(libs, name), link: true)
  end
  add_external(project, group, target, engine, link: true) if plugin_name == 'mac-collabora-editor'
  source_dir = File.join(resources, 'uni_modules', plugin_name, 'utssdk', 'app-ios', 'src')
  Dir.glob(File.join(source_dir, '**', '*.{swift,m,mm,c,cc,cpp}')).sort.each { |path| add_external(project, group, target, path) }
  # Give the registration class a unique ObjC name so each framework's +load runs independently.
  generated = File.join(output, target_name)
  FileUtils.mkdir_p(generated)
  %w[UTSOC.h UTSOC.mm].each do |name|
    content = File.read(File.join(src, name)).gsub('UTSOCDCloudUTSExtAPI', "UTSOC#{target_name}").gsub('DCloudUTSConfig', "DCloudUTSConfig#{target_name}")
    File.write(File.join(generated, name), content)
    add_external(project, group, target, File.join(generated, name))
  end
  File.write(File.join(generated, 'uts-config.json'), '{}')
  add_external(project, group, target, File.join(generated, 'uts-config.json'), resource: true)
end
project.save
puts "Prepared x framework project: #{project.path}"
puts 'Requires real engine framework, build validation, and host embedding; no binary was produced.'
