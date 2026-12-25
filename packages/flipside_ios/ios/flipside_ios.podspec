Pod::Spec.new do |s|
  s.name             = 'flipside_ios'
  s.version          = '1.0.0'
  s.summary          = 'Flipside native code for iPhone.'
  s.homepage         = 'https://github.com/xeljazwix/Flipside'
  s.license          = { :type => 'MIT' }
  s.author           = 'Flipside'
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '15.0'
  s.swift_version    = '5.0'
  s.frameworks       = 'AVFoundation', 'AVKit', 'MediaPlayer', 'Network', 'Photos', 'WebKit'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
