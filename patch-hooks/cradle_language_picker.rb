# Restore the game's existing language selection screen on direct starts.
# The separate launcher selects a locale before mkxp-z initializes and sets
# CRADLE_LANG_PICKED=1, so it does not show a duplicate picker.
module CradleLanguagePicker
  LANGUAGES = %w[en_us zh_cn].freeze
  FLAG = 'CRADLE_LANG_PICKED'

  def self.current
    File.basename(File.expand_path(Dir.pwd)).downcase
  end

  def self.target(locale)
    return unless LANGUAGES.include?(locale)
    folder = File.expand_path("../#{locale}", Dir.pwd)
    return unless File.file?(File.join(folder, 'Game.exe')) &&
      File.file?(File.join(folder, 'mkxp.json')) && File.file?(File.join(folder, 'Data/Scripts.rvdata2'))
    folder
  end

  def self.skip?
    ENV[FLAG] == '1' || !LANGUAGES.include?(current) || !LANGUAGES.all? { |locale| target(locale) }
  end

  def self.switch(folder)
    locale = File.basename(folder.to_s.gsub(/\\/, '/')).downcase
    dest = target(locale)
    raise 'Selected language is not installed' unless dest
    exe = File.join(dest, 'Game.exe')
    # Use Ruby's platform process API rather than the original Win32
    # CreateProcessW/WaitForSingleObject hook. Do not use a shell command.
    pid = Process.spawn({ FLAG => '1' }, [exe, exe], chdir: dest)
    Process.detach(pid)
    CradleDiagnostic.log("language picker: started #{locale}, pid=#{pid}")
    SceneManager.exit
    true
  rescue StandardError, NotImplementedError => error
    CradleDiagnostic.log("language picker: switch failed: #{error.class}: #{error.message}")
    msgbox("Could not switch language. Please start the Smooth Edition language launcher.\n#{error.message}")
    false
  end

  module NativePickerHook
    def skip?
      CradleLanguagePicker.skip?
    end

    def own_folder
      CradleLanguagePicker.current
    end

    def default_index
      CradleLanguagePicker.current == 'zh_cn' ? 1 : 0
    end

    def run(folder)
      CradleLanguagePicker.switch(folder)
    end
  end

  def self.install
    return unless defined?(LanguageSelect) && defined?(Scene_LanguageSelect)
    return unless LANGUAGES.all? { |locale| target(locale) }
    LanguageSelect.singleton_class.prepend(NativePickerHook)
    CradleDiagnostic.log("language picker: available (#{current}); preselected=#{ENV[FLAG] == '1'}")
  rescue StandardError, NotImplementedError => error
    CradleDiagnostic.log("language picker: skipped: #{error.class}: #{error.message}")
  end
end

CradleLanguagePicker.install
