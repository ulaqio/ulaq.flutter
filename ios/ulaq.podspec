Pod::Spec.new do |s|
  s.name             = 'ulaq'
  s.version          = '1.1.0'
  s.summary          = 'Official Ulaq Flutter SDK plugin.'
  s.description      = <<-DESC
Flutter MethodChannel bridge for Ulaq device registration, userId fan-out, and
HMAC-signed notification delivery/open receipts. Supports Flutter Swift Package
Manager natively (`ios/ulaq/Package.swift`) and retains this podspec for legacy
CocoaPods projects without requiring CocoaPods Trunk.
                       DESC
  s.homepage         = 'https://ulaq.io'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = { 'Ulaq' => 'dev@ulaq.io' }
  s.source           = { :path => '.' }
  s.platform         = :ios, '15.0'
  s.swift_version    = '5.9'

  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386'
  }

  s.dependency 'Flutter'

  s.source_files = 'ulaq/Sources/ulaq/**/*.{swift,h,m}', 'Vendor/UlaqCore/**/*.{swift,h,m}'
  s.resource_bundles = {
    'ulaq_privacy' => ['Vendor/UlaqCore/PrivacyInfo.xcprivacy']
  }
end
