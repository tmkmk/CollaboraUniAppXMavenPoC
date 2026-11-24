#!/usr/bin/env ruby
# Add the official uni-app x runtime dependency to an isolated acceptance host.
require 'optparse'
require 'xcodeproj'

options = {}
OptionParser.new do |parser|
  parser.on('--host DIR') { |value| options[:host] = value }
  parser.on('--sdk-libs DIR') { |value| options[:sdk_libs] = value }
end.parse!
abort 'Missing --host or --sdk-libs' unless options[:host] && options[:sdk_libs]

host = File.realpath(options[:host])
libs = File.realpath(options[:sdk_libs])
abort 'Acceptance host marker missing' unless File.file?(File.join(host, '.collabora-uniappx-acceptance.json'))
source = File.join(libs, 'KSCrash.xcframework')
binary = File.join(source, 'ios-arm64', 'KSCrash.framework', 'KSCrash')
abort 'Official device framework missing' unless File.file?(binary)

project = Xcodeproj::Project.open(File.join(host, 'UniAppXVaporDemo.xcodeproj'))
target = project.targets.find { |item| item.name == 'UniAppXVaporDemo' }
abort 'Host target missing' unless target
embed = target.copy_files_build_phases.find { |phase| phase.name == 'Embed Frameworks' }
abort 'Embed Frameworks phase missing' unless embed

reference = project.files.find { |file| file.path == source }
unless reference
  group = project.main_group.find_subpath('CollaboraAcceptanceFrameworks', false) ||
          project.main_group.new_group('CollaboraAcceptanceFrameworks')
  reference = group.new_file(source)
end
target.frameworks_build_phase.add_file_reference(reference, true) unless
  target.frameworks_build_phase.files_references.include?(reference)
unless embed.files_references.include?(reference)
  build_file = embed.add_file_reference(reference, true)
  build_file.settings = { 'ATTRIBUTES' => ['CodeSignOnCopy', 'RemoveHeadersOnCopy'] }
end
project.save
puts 'Embedded official KSCrash.xcframework in isolated uni-app x host.'
