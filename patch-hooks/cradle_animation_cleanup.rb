# Local, lifecycle-only performance patch for the two animation reference tables.
# Keep the original disposal logic and remove only already-disposed, zero-count keys.
module CradleAnimationCleanup
  @disabled = {}

  class ProbeBitmap
    def initialize(disposed)
      @disposed = disposed
    end
    def disposed?
      @disposed
    end
  end

  def self.prune(table, first, second)
    [first, second].each do |bitmap|
      next unless bitmap && table[bitmap] == 0 && bitmap.disposed?
      table.delete(bitmap)
    end
  end

  def self.cleanup(owner, first, second)
    return unless first || second
    return if @disabled[owner]
    prune(owner.class_variable_get(:@@_reference_count), first, second)
  rescue StandardError => error
    # Only a failure in this optional cleanup is handled; the original method's
    # exceptions still propagate normally. Disable the patch for this class if needed.
    @disabled[owner] = true
    CradleDiagnostic.log("animation cleanup disabled for #{owner}: #{error.class}: #{error.message}")
  end

  module BaseHook
    def dispose_animation(*args, &block)
      first = @ani_bitmap1
      second = @ani_bitmap2
      result = super(*args, &block)
      CradleAnimationCleanup.cleanup(Sprite_Base, first, second)
      result
    end
  end

  module PictureHook
    def dispose_animation(*args, &block)
      first = @ani_bitmap1
      second = @ani_bitmap2
      result = super(*args, &block)
      CradleAnimationCleanup.cleanup(Sprite_Picture, first, second)
      result
    end
  end

  def self.self_test
    finished = ProbeBitmap.new(true)
    shared = ProbeBitmap.new(false)
    zero_but_live = ProbeBitmap.new(false)
    unrelated = ProbeBitmap.new(true)
    table = { finished => 0, shared => 2, zero_but_live => 0, unrelated => 0 }
    prune(table, finished, shared)
    prune(table, zero_but_live, nil)
    prune(table, finished, finished)
    raise 'disposed zero-count key retained' if table.key?(finished)
    raise 'live/shared/unrelated key was changed' unless table == { shared => 2, zero_but_live => 0, unrelated => 0 }
    CradleDiagnostic.log('animation cleanup self-test passed (only disposed zero-count entries removed)')
  end

  def self.install(owner, hook)
    return if owner.ancestors.include?(hook)
    unless owner.class_variable_defined?(:@@_reference_count) && owner.class_variable_get(:@@_reference_count).is_a?(Hash)
      CradleDiagnostic.log("animation cleanup skipped: #{owner} reference table unavailable")
      return
    end
    if owner.private_method_defined?(:dispose_animation)
      hook.send(:private, :dispose_animation)
    elsif owner.protected_method_defined?(:dispose_animation)
      hook.send(:protected, :dispose_animation)
    elsif !owner.public_method_defined?(:dispose_animation)
      CradleDiagnostic.log("animation cleanup skipped: #{owner} disposal method unavailable")
      return
    end
    owner.prepend(hook)
    CradleDiagnostic.log("animation cleanup installed for #{owner}")
  end
end

begin
  CradleAnimationCleanup.self_test
  CradleAnimationCleanup.install(Sprite_Base, CradleAnimationCleanup::BaseHook) if defined?(Sprite_Base)
  CradleAnimationCleanup.install(Sprite_Picture, CradleAnimationCleanup::PictureHook) if defined?(Sprite_Picture)
rescue StandardError => error
  CradleDiagnostic.log("animation cleanup startup error: #{error.class}: #{error.message}")
end
