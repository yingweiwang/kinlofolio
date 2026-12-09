require 'xcodeproj'
workspace, kinlofolio = ARGV
host = Xcodeproj::Project.open(File.join(workspace, 'Tinodios.xcodeproj'))
source = Xcodeproj::Project.open(File.join(kinlofolio, 'apps/ios/Kinlofolio.xcodeproj'))
target = host.targets.find { |item| item.name == 'Tinodios' }
files = source.targets.find { |item| item.name == 'Kinlofolio' }.source_build_phase.files_references
files.each do |reference|
  path = reference.real_path.to_s
  next if ['KinlofolioApp.swift', 'MessageBubbleDecorator.swift'].include?(File.basename(path))
  target.source_build_phase.add_file_reference(host.main_group.new_file(path))
end
%w[KinlofolioHost.swift EmbeddedTinodeView.swift].each do |file|
  reference = host.main_group.new_file(File.join(workspace, 'Tinodios', file))
  target.source_build_phase.add_file_reference(reference)
end
package = host.new(Xcodeproj::Project::Object::XCLocalSwiftPackageReference)
package.relative_path = Pathname.new(kinlofolio).relative_path_from(Pathname.new(workspace)).to_s
host.root_object.package_references << package
%w[KinlofolioLibrary KinlofolioCatalog].each do |name|
  product = host.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  product.package = package
  product.product_name = name
  target.package_product_dependencies << product
  link = host.new(Xcodeproj::Project::Object::PBXBuildFile)
  link.product_ref = product
  target.frameworks_build_phase.files << link
end
target.build_configurations.each do |config|
  config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'ca.kinlofolio.native-chats-preview'
end
host.save
