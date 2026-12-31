# encoding: UTF-8
# SPDX-License-Identifier: GPL-2.0-only
# Local presentation-only per-actor skill favourites. No changes to skills, costs,
# equipment, eligibility, save data, or action selection beyond list presentation.
module CradleSkillFavorites
  KEY = :F6
  PREF_FILE = File.expand_path('../SkillFavorites.txt')
  MAX_BYTES = 131072
  MAX_ENTRIES = 8192
  @favorites = {}
  class << self
    def valid_id?(id)
      id.is_a?(Integer) && id > 0 && id <= 100000
    end

    def skill?(item)
      item.is_a?(RPG::Skill) && valid_id?(item.id)
    end

    def actor_id(actor)
      id = actor && actor.id
      valid_id?(id) ? id : nil
    end

    def parse
      result = {}
      return result unless File.exist?(PREF_FILE)
      raise 'Unsafe favourites file.' unless File.file?(PREF_FILE) && !File.symlink?(PREF_FILE) && File.size(PREF_FILE) <= MAX_BYTES
      count = 0
      File.binread(PREF_FILE).each_line do |line|
        line = line.strip
        next if line.empty? || line.start_with?('#')
        match = /\A(\d{1,6}):(\d{1,6})\z/.match(line)
        raise 'Invalid favourites file.' unless match
        actor, skill = match[1].to_i, match[2].to_i
        raise 'Invalid favourite IDs.' unless valid_id?(actor) && valid_id?(skill)
        count += 1
        raise 'Too many favourite entries.' if count > MAX_ENTRIES
        (result[actor] ||= {})[skill] = true
      end
      result
    end

    def log(error)
      File.open('skill-favorites.log', 'a') { |f| f.puts("#{Time.now} #{error.class}: #{error.message}") }
    rescue StandardError
    end

    def load_preferences
      @favorites = parse
    rescue StandardError => error
      log(error)
      @favorites = {}
    end

    def favorite?(actor, skill)
      id = actor_id(actor)
      group = id && @favorites[id]
      group && skill?(skill) && group.key?(skill.id)
    end

    def has_favorites?(actor)
      group = @favorites[actor_id(actor)]
      group && !group.empty?
    end

    def sorted(actor, entries)
      return entries unless entries.is_a?(Array) && has_favorites?(actor)
      favs, others = entries.partition { |item| favorite?(actor, item) }
      favs.empty? ? entries : favs + others
    end

    def write_preferences(data)
      lines = ['# Cradle Smooth Patch: actor_id:skill_id']
      data.keys.sort.each do |actor|
        data[actor].keys.sort.each { |skill| lines << "#{actor}:#{skill}" }
      end
      raise 'Too many favourite entries.' if lines.size > MAX_ENTRIES + 1
      bytes = lines.join("\n") + "\n"
      raise 'Favourites file too large.' if bytes.bytesize > MAX_BYTES
      # Atomic replacement within the patch directory; no save files involved.
      @write_serial = @write_serial.to_i + 1
      tmp = "#{PREF_FILE}.tmp-#{Process.pid}-#{Time.now.to_i}-#{@write_serial}"
      created = false
      begin
        File.open(tmp, File::WRONLY | File::CREAT | File::EXCL | File::BINARY) { |f| created = true; f.write(bytes) }
        raise 'Favourites write verification failed.' unless File.binread(tmp) == bytes
        File.rename(tmp, PREF_FILE)
      ensure
        File.delete(tmp) if created && tmp && File.file?(tmp)
      end
    end

    def toggle(actor, skill)
      id = actor_id(actor)
      return false unless id && skill?(skill)
      # Refresh only on the explicit F6 action, not every frame; merge the latest
      # on-disk selections if another edition was used since startup.
      fresh = parse
      group = (fresh[id] ||= {})
      if group.key?(skill.id)
        group.delete(skill.id)
        fresh.delete(id) if group.empty?
      else
        group[skill.id] = true
      end
      write_preferences(fresh)
      @favorites = fresh
      true
    rescue StandardError => error
      log(error)
      false
    end

    # One tiny immutable bitmap, reused by every starred row. No per-icon
    # drawing allocations and no modifications to native skill names or icons.
    def badge
      return @badge if @badge && !@badge.disposed?
      @badge = Bitmap.new(9, 9)
      @badge.fill_rect(0, 0, 9, 9, Color.new(26, 22, 18, 215))
      gold = Color.new(255, 205, 85)
      rows = ['0001000','0011100','1111111','0111110','0011100','0110110','0100010']
      rows.each_with_index do |row, y|
        start = nil
        (0..row.size).each do |x|
          if x < row.size && row.getbyte(x) == 49
            start ||= x
          elsif start
            @badge.fill_rect(1 + start, 1 + y, x - start, 1, gold)
            start = nil
          end
        end
      end
      @badge
    end

    def draw_badge(window, x, y)
      bitmap = window.contents
      return unless bitmap && !bitmap.disposed?
      icon = badge
      bitmap.blt(x + 15, y + 15, icon, icon.rect)
    end
    def install
      load_preferences
      Window_SkillList.prepend(ListHook)
      Window_BattleSkill.prepend(BattleHook) if defined?(Window_BattleSkill)
      Window_SkillSlots.prepend(SlotsHook) if defined?(Window_SkillSlots)
    end
  end

  module ListHook
    def make_item_list
      result = super
      # This executes after the game's native filters, sort order and cooldown
      # presentation. It reorders only the exact objects already in @data.
      @data = CradleSkillFavorites.sorted(@actor, @data)
      result
    end

    def draw_item_name(item, x, y, enabled = true, width = 172)
      result = super
      CradleSkillFavorites.draw_badge(self, x, y) if CradleSkillFavorites.favorite?(@actor, item)
      result
    end

    def process_handling
      if active && visible && open? && Input.trigger?(CradleSkillFavorites::KEY) && CradleSkillFavorites.skill?(item)
        chosen = item.id
        if CradleSkillFavorites.toggle(@actor, item)
          refresh
          # Re-select the very same skill after stable partitioning, never a
          # different ability that happened to move to the previous index.
          new_index = @data.index { |s| CradleSkillFavorites.skill?(s) && s.id == chosen }
          select(new_index) if new_index
          Sound.play_cursor
        else
          Sound.play_buzzer
        end
        return
      end
      super
    end
  end

  module BattleHook
    def select_last
      result = super
      if @data && !@data.empty? && CradleSkillFavorites.favorite?(@actor, @data[0]) && !CradleSkillFavorites.favorite?(@actor, item)
        # Open at the favourite section unless the previously used skill is
        # already a favourite. Favourites therefore remain immediately usable.
        select(0)
      end
      result
    end
  end

  module SlotsHook
    # The attuned-slot UI displays a badge and allows toggling without sorting
    # actual equipped slots (their order and IDs are gameplay data).
    def draw_item_name(index, skill_id, enabled = true)
      result = super
      skill = $data_skills[skill_id]
      if CradleSkillFavorites.favorite?(@actor, skill)
        rect = item_rect(index)
        CradleSkillFavorites.draw_badge(self, rect.x, rect.y)
      end
      result
    end

    def process_handling
      if active && visible && open? && @actor && index >= 0 && Input.trigger?(CradleSkillFavorites::KEY)
        id = @actor.equip_skills[index]
        skill = id && id > 0 ? $data_skills[id] : nil
        if CradleSkillFavorites.skill?(skill)
          if CradleSkillFavorites.toggle(@actor, skill)
            redraw_item(index)
            Sound.play_cursor
          else
            Sound.play_buzzer
          end
          return
        end
      end
      super
    end
  end
end
CradleSkillFavorites.install
