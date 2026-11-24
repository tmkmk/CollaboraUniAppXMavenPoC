#!/usr/bin/env ruby
# Embed already-built acceptance frameworks into the isolated uni-app x host.
require 'optparse'
require 'json'
require 'xcodeproj'
Encoding.default_external = Encoding::UTF_8
options = {}
OptionParser.new do |parser|
  parser.banner = 'Usage: integrate-uniappx-frameworks.rb --host DIR --products DIR --engine-framework DIR'
  %w[host products engine-framework].each { |key| parser.on("--#{key} VALUE") { |value| options[key.tr('-', '_').to_sym] = value } }
end.parse!
%i[host products engine_framework].each { |key| abort "Missing #{key}" unless options[key] }
host = File.realpath(options[:host])
products = File.realpath(options[:products])
engine = File.realpath(options[:engine_framework])
abort 'Acceptance host marker missing' unless File.file?(File.join(host, '.collabora-uniappx-acceptance.json'))
marker_path = File.join(host, '.collabora-uniappx-acceptance.json')
marker = JSON.parse(File.read(marker_path))
abort 'Host already integrated or has unexpected status' unless marker['status'] == 'uts-and-extapi-pending'
paths = %w[DCloudUTSExtAPI unimoduleMacCollaboraEditor unimoduleCollaboraAcceptanceOnly].map { |name| File.join(products, "#{name}.framework") } + [engine]
paths.each { |path| abort "Framework missing: #{path}" unless File.directory?(path) && File.file?(File.join(path, File.basename(path, '.framework'))) }
project = Xcodeproj::Project.open(File.join(host, 'UniAppXVaporDemo.xcodeproj'))
target = project.targets.find { |item| item.name == 'UniAppXVaporDemo' }
abort 'Host target missing' unless target
embed = target.copy_files_build_phases.find { |phase| phase.name == 'Embed Frameworks' }
abort 'Embed Frameworks phase missing' unless embed
target.build_configurations.each do |config|
  settings = config.build_settings
  existing = settings['FRAMEWORK_SEARCH_PATHS']
  settings['FRAMEWORK_SEARCH_PATHS'] = Array(existing || '$(inherited)') + [products, File.dirname(engine)]
  settings['IPHONEOS_DEPLOYMENT_TARGET'] = '16.5'
  settings['OTHER_LDFLAGS'] = Array(settings['OTHER_LDFLAGS'] || '$(inherited)') + ['-lc++']
end
project.files.select { |file| file.display_name == 'DCloudUTSExtAPI.xcframework' }.each { |file| file.remove_from_project }
group = project.main_group.new_group('CollaboraAcceptanceFrameworks')
paths.each do |path|
  ref = group.new_file(path)
  target.frameworks_build_phase.add_file_reference(ref, true)
  build_file = embed.add_file_reference(ref, true)
  build_file.settings = {'ATTRIBUTES' => ['CodeSignOnCopy', 'RemoveHeadersOnCopy']}
end
project.save
marker['status'] = 'frameworks-integrated'
File.write(marker_path, JSON.pretty_generate(marker))
puts "Integrated #{paths.length} built frameworks in isolated host; build and sign it before acceptance."
