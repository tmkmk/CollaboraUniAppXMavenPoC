# Add an embedded framework target only to the disposable upstream project.
require 'xcodeproj'
require 'fileutils'

root = File.expand_path('~/collabora-build/src/online-6c172ae')
bridge = File.expand_path('~/collabora-build/sdk-ios/CollaboraEditorBridge')
package_root = File.expand_path('~/collabora-build/sdk-ios')
project = Xcodeproj::Project.open(File.join(root, 'ios/Mobile.xcodeproj'))
original = project.targets.find { |target| target.name == 'Mobile' }
raise 'Upstream Mobile target missing' unless original
name = 'CollaboraEditorSDK'
raise "#{name} already exists; inspect it before regenerating" if project.targets.any? { |target| target.name == name }
target = project.new_target(:framework, name, :ios, '16.5')
excluded = %w[AppDelegate.mm SceneDelegate.mm main.m DocumentBrowserViewController.mm TemplateCollectionViewController.mm TemplateSectionHeaderView.m]
original.source_build_phase.files.each do |build_file|
  reference = build_file.file_ref
  next if excluded.include?(File.basename(reference.path))
  added = target.source_build_phase.add_file_reference(reference, true)
  added.settings = Marshal.load(Marshal.dump(build_file.settings)) if build_file.settings
end
original.frameworks_build_phase.files.each do |build_file|
  target.frameworks_build_phase.add_file_reference(build_file.file_ref, true)
end
target.add_system_framework('UIKit')
group = project.main_group.new_group(name, bridge, '<absolute>')
%w[CENativeEngine.mm CEEditorViewController.mm CollaboraEditorBridge.swift].each do |file|
  target.source_build_phase.add_file_reference(group.new_file(file))
end
umbrella = File.join(bridge, 'CollaboraEditorSDK.h')
File.write(umbrella, "#import <Foundation/Foundation.h>\n#import <CollaboraEditorSDK/CENativeEngine.h>\n")
%w[CENativeEngine.h CollaboraEditorSDK.h].each do |file|
  build_file = target.headers_build_phase.add_file_reference(group.new_file(file))
  build_file.settings = { 'ATTRIBUTES' => ['Public'] }
end
target.build_configurations.each do |configuration|
  source = original.build_configurations.find { |item| item.name == configuration.name }
  settings = Marshal.load(Marshal.dump(source.build_settings))
  %w[CODE_SIGN_ENTITLEMENTS DEVELOPMENT_TEAM PROVISIONING_PROFILE_SPECIFIER INFOPLIST_FILE ASSETCATALOG_COMPILER_APPICON_NAME].each { |key| settings.delete(key) }
  settings.merge!({
    'PRODUCT_NAME' => name, 'PRODUCT_MODULE_NAME' => name,
    'PRODUCT_BUNDLE_IDENTIFIER' => 'io.github.tmkmk.collabora.editor',
    'GENERATE_INFOPLIST_FILE' => 'YES', 'CODE_SIGNING_ALLOWED' => 'NO',
    'DEFINES_MODULE' => 'YES', 'SWIFT_VERSION' => '5.0',
    'SWIFT_INSTALL_OBJC_HEADER' => 'YES', 'CLANG_ENABLE_MODULES' => 'YES',
    'SKIP_INSTALL' => 'NO', 'MACH_O_TYPE' => 'mh_dylib',
    'BUILD_LIBRARY_FOR_DISTRIBUTION' => 'YES',
    'DYLIB_INSTALL_NAME_BASE' => '@rpath',
    'CURRENT_PROJECT_VERSION' => '1', 'MARKETING_VERSION' => '0.1.14',
    'IPHONEOS_DEPLOYMENT_TARGET' => '16.5'
  })
  settings['HEADER_SEARCH_PATHS'] += [bridge, File.join(root, 'ios/Mobile')]
  if configuration.name == 'Debug'
    settings['GCC_PREPROCESSOR_DEFINITIONS'] = Array(settings['GCC_PREPROCESSOR_DEFINITIONS']) + ['DEBUG=1']
    settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = '$(inherited) DEBUG'
  end
  configuration.build_settings = settings
end
package = project.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
package.relative_path = package_root
project.root_object.package_references << package
dependency = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
dependency.package = package
dependency.product_name = 'CollaboraRuntimeManager'
target.package_product_dependencies << dependency
package_link = project.new(Xcodeproj::Project::Object::PBXBuildFile)
package_link.product_ref = dependency
target.frameworks_build_phase.files << package_link
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(target)
scheme.save_as(project.path, name, true)
puts "Created #{name}; signing and business host integration are separate steps."
