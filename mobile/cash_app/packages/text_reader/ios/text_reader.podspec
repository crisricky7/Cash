Pod::Spec.new do |s|
  s.name             = 'text_reader'
  s.version          = '1.0.0'
  s.summary          = 'Reads the text in a photo with Vision.'
  s.homepage         = 'https://github.com/crisricky7/Cash'
  s.license          = { :type => 'MIT' }
  s.author           = 'crisricky7'
  s.source           = { :path => '.' }
  s.source_files     = 'text_reader/Sources/text_reader/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.0'
end
