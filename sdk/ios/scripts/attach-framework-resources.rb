require 'xcodeproj'
root = File.expand_path('~/collabora-build')
project = Xcodeproj::Project.open(File.join(root, 'src/online-6c172ae/ios/Mobile.xcodeproj'))
target = project.targets.find { |item| item.name == 'CollaboraEditorSDK' }
abort 'Framework target missing' unless target
# A standalone framework must link UIKit explicitly; the app target supplied it implicitly.
unless target.frameworks_build_phase.files.any? { |item| item.file_ref && File.basename(item.file_ref.path) == 'UIKit.framework' }
  target.add_system_framework('UIKit')
end
paths = [File.join(root, 'artifacts/CollaboraResources.bundle'), File.join(root, 'sdk-ios/CollaboraBuildConfig.json')]
paths.each do |path|
  abort "Required resource missing: #{path}" unless File.exist?(path)
  next if target.resources_build_phase.files.any? { |item| item.file_ref.real_path.to_s == path }
  reference = project.main_group.new_file(path, '<absolute>')
  target.resources_build_phase.add_file_reference(reference, true)
end
project.save
puts 'Attached immutable resources and public verification configuration.'
