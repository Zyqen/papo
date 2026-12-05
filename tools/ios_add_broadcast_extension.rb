# Adiciona ao projeto iOS o alvo "BroadcastExtension" (compartilhar a tela do iPhone).
# Uso: ruby tools/ios_add_broadcast_extension.rb app/ios/Runner.xcodeproj
# Pode ser executado mais de uma vez (não duplica).
require 'xcodeproj'

project_path = ARGV[0] || 'app/ios/Runner.xcodeproj'
project = Xcodeproj::Project.open(project_path)

EXT_NAME = 'BroadcastExtension'.freeze
BUNDLE_ID = 'com.papoapp.papo.BroadcastExtension'.freeze
DEPLOY = '15.0'.freeze

runner = project.targets.find { |t| t.name == 'Runner' } or abort('Alvo Runner não encontrado')

# O app principal também precisa do App Group (para conversar com a extensão).
runner.build_configurations.each do |c|
  c.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
end
runner_group = project.main_group.find_subpath('Runner', false)
unless runner_group.files.any? { |f| f.path == 'Runner.entitlements' }
  runner_group.new_reference('Runner.entitlements')
end

if project.targets.any? { |t| t.name == EXT_NAME }
  puts 'Extensão já existe; nada a fazer.'
  project.save
  exit 0
end

ext = project.new_target(:app_extension, EXT_NAME, :ios, DEPLOY, nil, :swift)

group = project.main_group.find_subpath(EXT_NAME, true)
group.set_source_tree('<group>')
group.set_path(EXT_NAME)
%w[SampleHandler.swift SampleUploader.swift SocketConnection.swift DarwinNotificationCenter.swift Atomic.swift].each do |f|
  ref = group.new_reference(f)
  ext.add_file_references([ref])
end
group.new_reference('Info.plist')
group.new_reference("#{EXT_NAME}.entitlements")

ext.add_system_framework('ReplayKit')

ext.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = BUNDLE_ID
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = "#{EXT_NAME}/Info.plist"
  s['GENERATE_INFOPLIST_FILE'] = 'YES'
  s['INFOPLIST_KEY_CFBundleDisplayName'] = 'Papo - Tela'
  s['CODE_SIGN_ENTITLEMENTS'] = "#{EXT_NAME}/#{EXT_NAME}.entitlements"
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = DEPLOY
  s['SWIFT_VERSION'] = '5.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  s['SKIP_INSTALL'] = 'YES'
  s['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
  s['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
end

# A extensão é embutida no app (Embed App Extensions) e compilada antes dele.
runner.add_dependency(ext)
embed = runner.copy_files_build_phases.find { |p| p.name == 'Embed App Extensions' } ||
        runner.new_copy_files_build_phase('Embed App Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
build_file = embed.add_file_reference(ext.product_reference, true)
build_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# O Flutter roda o "Thin Binary" depois; a fase de embutir tem que vir antes dele.
thin = runner.build_phases.find { |p| p.respond_to?(:name) && p.name == 'Thin Binary' }
if thin
  runner.build_phases.delete(embed)
  runner.build_phases.insert(runner.build_phases.index(thin), embed)
end

project.save
puts "Extensão #{EXT_NAME} adicionada."
