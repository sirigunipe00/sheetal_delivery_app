Pod::Spec.new do |s|
  s.name             = 'offer_buzzer'
  s.version          = '1.0.0'
  s.summary          = 'No-op iOS stub for the offer buzzer plugin.'
  s.description      = 'Android loops the store buzzer. iOS has no native buzzer service.'
  s.homepage         = 'https://easycloud.in'
  s.license          = { :type => 'MIT' }
  s.author           = { 'Easycloud' => 'support@easycloud.in' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform = :ios, '13.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
