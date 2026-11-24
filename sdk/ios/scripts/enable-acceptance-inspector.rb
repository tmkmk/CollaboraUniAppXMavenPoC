#!/usr/bin/env ruby
require 'fileutils'
require 'xcodeproj'
Encoding.default_external = Encoding::UTF_8
abort 'Usage: enable-acceptance-inspector.rb HOST_DIR SOURCE_FILE' unless ARGV.length == 2
host = File.realpath(ARGV[0])
source = File.realpath(ARGV[1])
abort 'Acceptance marker missing' unless File.file?(File.join(host, '.collabora-acceptance.json'))
project_dir = File.join(host, 'HBuilder-Hello')
project = Xcodeproj::Project.open(File.join(project_dir, 'HBuilder-Hello.xcodeproj'))
target = project.targets.find { |item| item.name == 'HBuilder' }
abort 'HBuilder target missing' unless target
abort 'Inspector source already present' if project.files.any? { |item| item.path == 'AcceptanceWebInspector.m' }
dest = File.join(project_dir, 'HBuilder-Hello', 'AcceptanceWebInspector.m')
FileUtils.cp(source, dest)
group = project.main_group.find_subpath('AcceptanceDebug', true)
ref = group.new_file(dest)
target.source_build_phase.add_file_reference(ref, true)
target.build_configurations.select { |config| config.name == 'Debug' }.each do |config|
  old = config.build_settings['GCC_PREPROCESSOR_DEFINITIONS']
  config.build_settings['GCC_PREPROCESSOR_DEFINITIONS'] = Array(old || '$(inherited)') + ['DEBUG=1']
end
project.save
puts 'Enabled host-owned WebView inspection for Debug acceptance only.'
