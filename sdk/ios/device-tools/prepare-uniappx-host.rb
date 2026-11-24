#!/usr/bin/env ruby
# Prepare only an isolated uni-app x Vapor host; no IPA is produced here.
require 'fileutils'
require 'json'
require 'optparse'
require 'xcodeproj'
Encoding.default_external = Encoding::UTF_8

options = {}
OptionParser.new do |parser|
  parser.banner = 'Usage: prepare-uniappx-host.rb --sdk-root DIR --resources DIR --app-id ID --output-name NAME'
  %w[sdk-root resources app-id output-name].each { |key| parser.on("--#{key} VALUE") { |value| options[key.tr('-', '_').to_sym] = value } }
end.parse!
%i[sdk_root resources app_id output_name].each { |key| abort "Missing #{key}" unless options[key] }
root = File.realpath(options[:sdk_root])
resources = File.realpath(options[:resources])
app_id = options[:app_id]
name = options[:output_name]
abort 'Invalid app id or output name' unless app_id.match?(/\A[A-Za-z0-9_-]+\z/) && name.match?(/\A[A-Za-z0-9_-]+\z/)
source = File.join(root, 'UniAppXVaporDemo')
output = File.join(root, name)
abort 'Output already exists' if File.exist?(output)
manifest = File.join(resources, app_id, 'www', 'manifest.json')
abort 'Missing exported manifest' unless File.file?(manifest)
data = JSON.parse(File.read(manifest))
abort 'Expected matching uni-app x export' unless data['id'] == app_id && data.key?('uni-app-x')
abort 'SDK runtime missing' unless File.directory?(File.join(root, 'SDK', 'libs', 'DCloudUniappRuntime.xcframework'))
FileUtils.cp_r(source, output, preserve: true)
app_root = File.join(output, 'UniAppXVaporDemo')
apps = File.join(app_root, 'uni-app-x', 'apps')
FileUtils.rm_rf(apps)
FileUtils.mkdir_p(apps)
FileUtils.cp_r(File.join(resources, app_id), File.join(apps, app_id), preserve: true)
info_path = File.join(app_root, 'Info.plist')
info = Xcodeproj::Plist.read_from_path(info_path)
info['uniapp-x']['appid'] = app_id
info['uniapp-x']['uniRuntimeVersion'] = '5.34.2026102909'
info['uniapp-x']['ipatype'] = 2
info['uniapp-x'].delete('unionid')
info['UIFileSharingEnabled'] = true
Xcodeproj::Plist.write_to_path(info, info_path)
project = Xcodeproj::Project.open(File.join(output, 'UniAppXVaporDemo.xcodeproj'))
target = project.targets.find { |item| item.name == 'UniAppXVaporDemo' }
abort 'Target missing' unless target
# Remove the vendor example plugin; the acceptance UTS plugins are built separately.
project.files.select { |file| file.path == 'unimoduleTesIosNotification.framework' }.each { |file| file.remove_from_project }
target.build_configurations.each do |config|
  settings = config.build_settings
  settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'iso.app.UNIC1D9BB6'
  settings['DEVELOPMENT_TEAM'] = '8WR2458DLP'
  settings['CODE_SIGN_STYLE'] = 'Manual'
  settings['CODE_SIGN_IDENTITY'] = 'Apple Development'
  settings['PROVISIONING_PROFILE_SPECIFIER'] = 'Xiang'
end
project.save
File.write(File.join(output, '.collabora-uniappx-acceptance.json'), JSON.pretty_generate({app_id: app_id, resources: resources, runtime: '5.34.2026102909', status: 'uts-and-extapi-pending'}))
puts "Prepared isolated uni-app x host: #{output}"
puts 'TemporarySampleFramework is an example; build the matching ExtAPI and both acceptance UTS frameworks before packaging.'
