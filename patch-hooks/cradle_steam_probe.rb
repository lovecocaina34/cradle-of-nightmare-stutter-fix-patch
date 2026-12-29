# Read-only Steam check; never awards, clears, or modifies achievements.
CradleDiagnostic.log("postload reached: game scripts loaded")
begin
  if defined?(SteamUserStatsLite)
    steam = SteamUserStatsLite.instance
    CradleDiagnostic.log("Steam script initialized=#{steam.initted?}")
    if steam.initted?
      CradleDiagnostic.log("Steam license recognized=#{steam.is_subscribed.inspect}")
      CradleDiagnostic.log("Steam achievement count=#{steam.get_num_achievements.inspect}")
    end
  else
    CradleDiagnostic.log("Steam class unavailable")
  end
rescue StandardError => e
  CradleDiagnostic.log("Steam probe exception #{e.class}: #{e.message}")
end
# Record the underlying bitmap exception rather than suppressing it.
class Bitmap
  alias cradle_probe_original_skip_init pre_skip_init
  def pre_skip_init(*args)
    cradle_probe_original_skip_init(*args)
  rescue StandardError => e
    CradleDiagnostic.log("bitmap failure args=#{args.inspect} #{e.class}: #{e.message} stack=#{e.backtrace.first(10).join(' | ')}")
    raise
  end
end
