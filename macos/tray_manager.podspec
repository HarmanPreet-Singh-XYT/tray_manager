Pod::Spec.new do |s|
  s.name             = 'tray_manager'
  s.version          = '0.9.2'
  s.summary          = 'Mouse monitoring for tray_manager popups.'
  s.description      = <<-DESC
The part of tray_manager that listens for mouse presses on the desktop: the
middle button and modifier keys on the tray icon, and clicks outside a popup.
                       DESC
  s.homepage         = 'https://github.com/leanflutter/tray_manager'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'LeanFlutter' => 'https://github.com/leanflutter' }

  s.source           = { :path => '.' }
  s.source_files     = 'tray_manager/Sources/tray_manager/**/*'

  s.dependency 'FlutterMacOS'

  s.platform = :osx, '10.15'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
  s.swift_version = '5.0'
end
