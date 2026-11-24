#!/usr/bin/env ruby
# Integrate an exported acceptance host into a new, isolated SDK host copy.
require 'fileutils'
require 'json'
require 'optparse'
require 'open3'
require 'rexml/document'
Encoding.default_external = Encoding::UTF_8

options = { framework: [] }
OptionParser.new do |parser|
  parser.banner = 'Classic uni-app only: integrate-business-host.rb --sdk-host DIR --output DIR --resources DIR --app-id ID --framework XCFRAMEWORK [--framework XCFRAMEWORK]'
  %w[sdk-host output resources app-id].each { |key| parser.on("--#{key} VALUE") { |value| options[key.tr('-', '_').to_sym] = value } }
  parser.on('--framework PATH') { |value| options[:framework] << value }
end.parse!
%i[sdk_host output resources app_id].each { |key| abort "Missing --#{key.to_s.tr('_', '-')}" unless options[key] }
abort 'At least one built engine framework is required' if options[:framework].empty?
source = File.realpath(options[:sdk_host])
resources = File.realpath(options[:resources])
output = File.expand_path(options[:output])
abort 'Output already exists' if File.exist?(output)
abort 'Output must not be inside SDK host' if output.start_with?(source + File::SEPARATOR)
app_id = options[:app_id]
abort 'Invalid app id' unless app_id.match?(/\A[A-Za-z0-9_-]+\z/)
app_resources = File.join(resources, app_id)
manifest = File.join(app_resources, 'www', 'manifest.json')
abort 'Missing exported app manifest' unless File.file?(manifest)
export_manifest = JSON.parse(File.read(manifest))
abort 'Exported manifest AppID mismatch' unless export_manifest['id'] == app_id
abort 'uni-app x requires its own native SDK and host; this script supports classic uni-app only' if export_manifest.key?('uni-app-x')
plugins = File.join(resources, 'uni_modules')
%w[mac-collabora-editor collabora-acceptance-only].each do |name|
  swift = File.join(plugins, name, 'utssdk', 'app-ios', 'src', 'index.swift')
  abort "Missing generated UTS Swift: #{name}" unless File.file?(swift)
end
frameworks = options[:framework].map { |path| File.realpath(path) }
frameworks.each do |path|
  abort "Expected built .xcframework or .framework: #{path}" unless File.directory?(path) && path.match?(/\.(xcframework|framework)\z/)
end
abort 'CollaboraEditorSDK framework is required' unless frameworks.any? { |path| File.basename(path).match?(/\ACollaboraEditorSDK\.(xcframework|framework)\z/) }
abort 'SDK host workspace missing' unless File.directory?(File.join(source, 'HBuilder-Hello', 'HBuilder-Hello.xcworkspace'))

FileUtils.mkdir_p(File.dirname(output))
FileUtils.cp_r(source, output, preserve: true)
host = File.join(output, 'HBuilder-Hello')
uts_generator = File.join(host, 'scripts', 'uniapp_uts_plugins.rb')
generator_source = File.read(uts_generator)
needle = "    lines << \"  s.version = '1.0.0'\""
abort 'Unexpected SDK UTS pod generator' unless generator_source.include?(needle)
generator_source = generator_source.sub(needle, needle + "\n    lines << \"  s.homepage = 'https://github.com/tmkmk/CollaboraUniAppXMavenPoC'\"\n    lines << \"  s.authors = { 'Collabora acceptance project' => 'local' }\"")
copy_needle = '      copy_support_files(support_root, pod_path)'
abort 'Unexpected SDK UTS support copy' unless generator_source.include?(copy_needle)
generator_source = generator_source.sub(copy_needle, copy_needle + <<~'RUBY'.lines.map { |line| "      #{line}" }.join.prepend("\n"))
  %w[DCloudUTSConfig.h DCloudUTSConfig.m UTSCPP.h UTSCPP.mm].each do |support_name|
    support_path = File.join(pod_path, support_name)
    next unless File.file?(support_path)
    content = File.read(support_path).gsub(/\bDCloudUTSConfig\b(?!\.)/, "DCloudUTSConfig#{pod_name}")
    content = content.gsub(/\bUTSCPP\b(?!\.)/, "UTSCPP#{pod_name}")
    File.write(support_path, content)
  end
RUBY
File.write(uts_generator, generator_source)
info = File.join(host, 'HBuilder-Hello', 'HBuilder-Hello-Info.plist')
_, stderr, status = Open3.capture3('/usr/bin/python3', '-c', "import plistlib,sys; p=sys.argv[1]; d=plistlib.load(open(p,'rb')); d['UIFileSharingEnabled']=True; plistlib.dump(d,open(p,'wb'),sort_keys=False)", info)
abort "Unable to enable acceptance Documents sharing: #{stderr}" unless status.success?
apps = File.join(host, 'HBuilder-Hello', 'Pandora', 'apps')
# The output is a new disposable copy; clear only its example resources/plugins.
FileUtils.rm_rf(apps)
FileUtils.mkdir_p(apps)
FileUtils.cp_r(app_resources, File.join(apps, app_id), preserve: true)
ut_plugins = File.join(host, 'UTSPlugins')
FileUtils.rm_rf(ut_plugins)
FileUtils.mkdir_p(ut_plugins)
%w[mac-collabora-editor collabora-acceptance-only].each do |name|
  FileUtils.mkdir_p(File.join(ut_plugins, name))
  FileUtils.cp_r(File.join(plugins, name, 'utssdk', 'app-ios'), File.join(ut_plugins, name, 'app-ios'), preserve: true)
end
framework_dir = File.join(ut_plugins, 'mac-collabora-editor', 'app-ios', 'Frameworks')
FileUtils.mkdir_p(framework_dir)
frameworks.each do |path|
  destination = File.join(framework_dir, File.basename(path))
  abort "Duplicate framework: #{destination}" if File.exist?(destination)
  FileUtils.cp_r(path, destination, preserve: true)
end
control = File.join(host, 'HBuilder-Hello', 'control.xml')
xml = REXML::Document.new(File.read(control))
root = xml.root
abort 'Unexpected control.xml' unless root && root.name == 'HBuilder'
root.attributes['debug'] = 'true'
app = REXML::XPath.first(xml, '/HBuilder/apps/app')
abort 'Missing control.xml app' unless app
app.attributes['appid'] = app_id
File.open(control, 'w') { |file| REXML::Formatters::Default.new.write(xml, file) }
File.write(File.join(output, '.collabora-acceptance.json'), JSON.pretty_generate({app_id: app_id, resources: resources, frameworks: frameworks.map { |path| File.basename(path) }}))
puts "Prepared isolated acceptance host: #{output}"
puts 'Run pod install, then build and verify the signed app; preparation is not runtime acceptance.'
