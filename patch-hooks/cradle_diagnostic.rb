# Native engine diagnostic; no changes to game data.
module CradleDiagnostic
  PATH = File.expand_path("mkxp-test.log", Dir.pwd)
  def self.log(msg)
    File.open(PATH, "a") { |f| f.puts("[#{Time.now}] #{msg}") }
  rescue StandardError
  end
end
CradleDiagnostic.log("preload Ruby=#{RUBY_VERSION} platform=#{RUBY_PLATFORM} cwd=#{Dir.pwd}")
CradleDiagnostic.log("Steam App ID=#{ENV['SteamAppId']} dll=#{File.file?('steam_api.dll')}")
at_exit do
  error = $!
  CradleDiagnostic.log("exit #{error.class}: #{error.message}") if error
  CradleDiagnostic.log(error.backtrace.first(8).join(" | ")) if error && error.backtrace
end
