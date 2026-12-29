# Optional local performance fixes, kept outside the original script archive.
module CradlePerformance
  MODE_PATH = File.expand_path('cradle-performance-mode.txt', Dir.pwd)
  MODE = (File.read(MODE_PATH).strip rescue 'baseline')
  def self.log(message)
    CradleDiagnostic.log("performance: #{message}")
  end
  def self.install
    log("mode=#{MODE}")
    if %w[steps both].include?(MODE) && defined?(Game_Party)
      unless Game_Party.method_defined?(:steps=)
        Game_Party.class_eval { attr_writer :steps }
      end
      # Validate with an isolated object, never the current party/save.
      probe = Game_Party.allocate
      probe.steps = 60
      raise 'step writer validation failed' unless probe.steps == 60
      log('step writer validated on isolated object')
    end
    if %w[sprites both].include?(MODE) && defined?(Theo::AntiLag) && Theo::AntiLag.const_defined?(:Optimize_Sprite, false)
      # Only visual off-screen updates. Do not change event simulation or collision.
      Theo::AntiLag.send(:remove_const, :Optimize_Sprite)
      Theo::AntiLag.const_set(:Optimize_Sprite, true)
      log("sprite culling enabled=#{Theo::AntiLag::Optimize_Sprite}")
    end
  rescue StandardError => error
    log("installation failed: #{error.class}: #{error.message}")
    raise
  end
end
CradlePerformance.install
