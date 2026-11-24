#!/usr/bin/env ruby
# Add the official uni-network source only to the isolated x acceptance ExtAPI.
require 'pathname'
require 'xcodeproj'

abort 'Usage: ensure-x-network.rb MODULE_PROJECT OFFICIAL_EXT_API_SRC' unless ARGV.length == 2
project_path = File.realpath(ARGV[0])
source_root = File.realpath(ARGV[1])
abort 'Expected isolated acceptance modules project' unless
  File.basename(project_path) == 'CollaboraAcceptanceModules.xcodeproj' &&
  File.basename(File.dirname(project_path)) == 'uniappx-acceptance-modules-final'
source = File.join(source_root, 'uni-network-index.swift')
abort 'Official uni-network source missing' unless File.file?(source)

project = Xcodeproj::Project.open(project_path)
target = project.targets.find { |item| item.name == 'DCloudUTSExtAPI' }
abort 'DCloudUTSExtAPI target missing' unless target
reference = project.files.find { |item| item.real_path.to_s == source }
reference ||= project.main_group.new_file(source)
unless target.source_build_phase.files_references.include?(reference)
  target.source_build_phase.add_file_reference(reference)
  project.save
  puts 'Added official uni-network to isolated DCloudUTSExtAPI'
else
  puts 'Official uni-network already included'
end
