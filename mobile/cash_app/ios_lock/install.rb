#!/usr/bin/env ruby
# Adds the device lock to the iOS project that `flutter create` makes. Running it twice changes nothing.
# Every identifier comes from the app's own, so a new app identifier needs no change here.
require 'fileutils'
require 'xcodeproj'

MONITOR = 'LockMonitor'
TARGET_VERSION = '16.0' # Asking a family for permission needs iOS 16.

here = __dir__
ios = File.expand_path('../ios', here)
project = Xcodeproj::Project.open("#{ios}/Runner.xcodeproj")
exit if project.targets.any? { |t| t.name == MONITOR }

app = project.targets.find { |t| t.name == 'Runner' }
tests = project.targets.find { |t| t.name == 'RunnerTests' }
app_id = app.build_configurations.first.build_settings['PRODUCT_BUNDLE_IDENTIFIER']

FileUtils.mkdir_p("#{ios}/Lock")
%w[app monitor tests Lock.entitlements].each { |name| FileUtils.cp_r("#{here}/#{name}", "#{ios}/Lock") }
group = project.main_group.new_group('Lock', 'Lock')
add = lambda do |target, folder|
  Dir["#{ios}/Lock/#{folder}/*.swift"].sort.map do |path|
    file = group.new_file("#{folder}/#{File.basename(path)}")
    target.source_build_phase.add_file_reference(file)
    [File.basename(path), file]
  end.to_h
end

(project.build_configurations + app.build_configurations + tests.build_configurations).each do |config|
  if config.build_settings.key?('IPHONEOS_DEPLOYMENT_TARGET') || project.build_configurations.include?(config)
    config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = TARGET_VERSION
  end
end

app_files = add.call(app, 'app')
add.call(tests, 'tests')

monitor = project.new_target(:app_extension, MONITOR, :ios, TARGET_VERSION, nil, :swift)
add.call(monitor, 'monitor')
monitor.source_build_phase.add_file_reference(app_files.fetch('Lock.swift'))
generated = project.files.find { |f| f.path == 'Flutter/Generated.xcconfig' } or abort 'Generated.xcconfig is missing'
project.build_configurations.each do |config|
  target = monitor.build_configurations.find { |c| c.name == config.name } ||
           monitor.add_build_configuration(config.name, config.type)
  # The version numbers come from Flutter, because both parts must have the same ones.
  target.base_configuration_reference = generated
  target.build_settings.merge!(
    'APPLICATION_EXTENSION_API_ONLY' => 'YES',
    'CASH_APP_ID' => app_id,
    'CODE_SIGN_ENTITLEMENTS' => 'Lock/Lock.entitlements',
    'CODE_SIGN_STYLE' => 'Automatic',
    'GENERATE_INFOPLIST_FILE' => 'NO',
    'INFOPLIST_FILE' => 'Lock/monitor/Info.plist',
    'IPHONEOS_DEPLOYMENT_TARGET' => TARGET_VERSION,
    'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks'],
    'PRODUCT_BUNDLE_IDENTIFIER' => "#{app_id}.monitor",
    'PRODUCT_NAME' => '$(TARGET_NAME)',
    'SKIP_INSTALL' => 'YES',
    'SWIFT_VERSION' => '5.0',
    'TARGETED_DEVICE_FAMILY' => '1,2'
  )
end
app.build_configurations.each do |config|
  config.build_settings.merge!('CASH_APP_ID' => app_id, 'CODE_SIGN_ENTITLEMENTS' => 'Lock/Lock.entitlements')
end

app.add_dependency(monitor)
embed = app.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
embed.add_file_reference(monitor.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
# After Flutter's last script, Xcode finds a cycle between the two.
thin = app.build_phases.index { |phase| phase.display_name == 'Thin Binary' } or abort 'Thin Binary is missing'
app.build_phases.move(embed, thin)
project.save

delegate = "#{ios}/Runner/AppDelegate.swift"
text = File.read(delegate)
anchor = "GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)\n"
abort "Expected one registration in #{delegate}" unless text.scan(anchor).size == 1
File.write(delegate, text.sub(anchor) do
  "#{anchor}    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: \"LockChannel\") {\n" \
  "      LockChannel.register(with: registrar)\n    }\n"
end)
